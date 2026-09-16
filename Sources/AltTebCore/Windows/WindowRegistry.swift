import AppKit
import ApplicationServices

/// 전환 대상 창 목록의 단일 진실 원천. 항상 MRU(최근 사용순)로 정렬되어 있다.
///
/// 스위처를 열 때 전체 창을 스캔하면 앱 수에 비례해 지연이 생기므로, 백그라운드에서 목록을
/// 상시 유지하고 손접근성 알림으로 증분 갱신한다.
@MainActor
public final class WindowRegistry {
    /// 첫 번째가 현재 창, 두 번째가 직전 창이다.
    public private(set) var windows: [WindowInfo] = []

    public var onChange: (() -> Void)?

    /// 시작 직후 손접근성이 아직 준비되지 않은 앱을 다시 훑기까지 기다리는 시간.
    private static let followUpScanDelay = Duration.seconds(2)

    private let notifications = AXNotificationBridge()
    private var workspaceTokens: [NSObjectProtocol] = []

    /// 여러 갱신을 한 번의 알림으로 묶는 동안 켜진다.
    private var isBatchingChanges = false
    private var hasPendingChange = false

    /// 창을 처음 발견한 순번. "최근 생성순" 정렬의 근거이며, AX는 창 생성 시각을 알려주지 않는다.
    private var discoveryOrder: [WindowInfo.Identity: Int] = [:]
    private var nextDiscoveryNumber = 0

    /// 시작 2초 뒤에 한 번 도는 재확인. `stop()`이 취소한다.
    private var followUpScan: Task<Void, Never>?
    private var recheckTasks: [pid_t: Task<Void, Never>] = [:]

    public init() {}

    public func start() {
        notifications.onEvent = { [weak self] event in
            self?.handle(event)
        }
        subscribeToWorkspace()
        rescanAll()
        scheduleFollowUpScan()
    }

    /// 우리 앱이 막 뜬 직후에는 손접근성 응답이 느려 창을 0개로 답하는 앱이 있다.
    /// 그대로 두면 그 앱은 부속 창이 섞인 대체 소스로 굳어버리므로 잠시 뒤 한 번 더 확인한다.
    private func scheduleFollowUpScan() {
        followUpScan?.cancel()
        followUpScan = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.followUpScanDelay)
            guard !Task.isCancelled else { return }
            self?.rescanAll(isRecheck: true)
        }
    }

    /// deinit은 nonisolated라 MainActor 상태에 접근할 수 없어 정리를 명시적 호출로 둔다.
    /// 레지스트리는 앱 수명과 같으므로 실제로는 종료 시에만 필요하다.
    public func stop() {
        followUpScan?.cancel()
        followUpScan = nil
        for task in recheckTasks.values { task.cancel() }
        recheckTasks.removeAll()

        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens {
            center.removeObserver(token)
        }
        workspaceTokens.removeAll()
    }

    // MARK: - 스캔

    /// 전체 스캔. 시작할 때와 그 2초 뒤에만 돈다 — 평소 갱신은 AX 알림이 맡는다.
    private func rescanAll(isRecheck: Bool = false) {
        for app in AccessibilitySource.switchableApplications() {
            notifications.startObserving(pid: app.processIdentifier)
        }
        if isRecheck { Log.windows.debug("시작 후 전체 재확인 스캔") }
        // 시작 직후의 불확실성은 기존 전체 재확인이 맡아 pid 재확인과 중복되지 않게 한다.
        apply(scanned: AccessibilitySource.allWindows(), scope: nil, isRecheck: true)

        Log.windows.info("전체 스캔 완료 — 창 \(self.windows.count)개")
        // 중복·누락을 따질 때만 필요한 상세 목록이라 debug로 둔다.
        Log.windows.debug("\(self.scanSummary(), privacy: .public)")
    }

    /// 한 앱만 다시 훑는다.
    ///
    /// **빈 결과도 그대로 반영해야 닫힌 창이 목록에서 사라진다.** 무시하면 같은 창을 다시 열 때
    /// 새 항목으로 쌓여 중복이 된다. 손접근성이 배경에서 잠깐 0개를 답하는 경우는 WindowServer
    /// 폴백이 받아 준다. 다만 **답을 못 받은 창이 있으면 그 빈 결과는 완전한 목록이 아니므로**
    /// `mergedWindows`가 삭제를 미룬다.
    private func rescan(pid: pid_t, isRecheck: Bool = false) {
        guard let app = NSRunningApplication(processIdentifier: pid) else {
            removeWindows(ofPID: pid)
            return
        }

        apply(scanned: AccessibilitySource.entries(for: app), scope: pid, isRecheck: isRecheck)
    }

    /// 스캔 결과를 기존 목록에 합친다. **판정하지 못한 앱의 창은 지우지 않는다.**
    ///
    /// 손접근성이 답을 주지 못한 창(`AXError` `.invalidUIElement`·`.cannotComplete`)을 "대상이
    /// 아니다"로 읽으면 멀쩡한 창이 목록에서 조용히 사라진다 — 크롬이 탭·창을 만들 때 접근성
    /// 노드를 갈아 끼우는 순간이 그렇다. 답을 못 받았으면 판정하지 않고 **직전 판정을 그대로 둔다.**
    ///
    /// 보존은 **앱 단위**다. 판정 불가 element에는 창 번호가 없어(실측) 기존 항목과 짝지을 신원이
    /// 없기 때문이고, 그래서 부속 창 하나의 조회 실패가 그 앱의 삭제를 통째로 막는 대가를 진다.
    /// 삭제만 미루고 **갱신은 막지 않는다** — 스캔에 잡힌 창의 제목·자리는 계속 최신으로 간다.
    ///
    /// 순수 함수로 둔 이유는 이 판정이 조용히 틀리기 때문이다. 시스템 없이 테스트한다.
    nonisolated static func mergedWindows(
        existing: [WindowInfo],
        result: AccessibilitySource.ScanResult,
        scope pid: pid_t?
    ) -> [WindowInfo] {
        let scannedIDs = Set(result.windows.map(\.id))
        let preserved = existing.filter {
            (pid == nil || $0.ownerPID == pid)
                && result.undecidedPIDs.contains($0.ownerPID)
                && !scannedIDs.contains($0.id)
        }
        return MRUMerge.apply(
            existing: existing,
            scanned: result.windows + preserved,
            identifiedBy: { $0.id },
            inScope: { pid == nil || $0.ownerPID == pid }
        )
    }

    private func apply(
        scanned result: AccessibilitySource.ScanResult,
        scope pid: pid_t?,
        isRecheck: Bool = false
    ) {
        windows = Self.mergedWindows(existing: windows, result: result, scope: pid)
        for pendingPID in Array(recheckTasks.keys) where pid == nil || pendingPID == pid {
            if isRecheck || !result.undecidedPIDs.contains(pendingPID) { cancelRecheck(pid: pendingPID) }
        }
        for undecidedPID in result.undecidedPIDs {
            scheduleRecheck(pid: undecidedPID, isRecheck: isRecheck) { [weak self] in
                self?.rescan(pid: undecidedPID, isRecheck: true)
            }
        }
        recordDiscoveryOrder()
        for window in windows {
            // 앱 단위 항목은 감시할 창 자체가 없다.
            guard let handle = window.handle else { continue }
            notifications.observeWindow(handle, pid: window.ownerPID)
        }
        notifyChange()
    }

    @discardableResult
    func scheduleRecheck(
        pid: pid_t,
        isRecheck: Bool,
        scan: @escaping @MainActor () -> Void
    ) -> Task<Void, Never>? {
        guard !isRecheck, recheckTasks[pid] == nil else { return nil }
        let task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.followUpScanDelay)
            guard !Task.isCancelled, let self else { return }
            self.recheckTasks[pid] = nil
            Log.windows.debug("판정 불가 재확인 스캔 · pid \(pid)")
            scan()
        }
        recheckTasks[pid] = task
        return task
    }

    private func cancelRecheck(pid: pid_t) {
        recheckTasks.removeValue(forKey: pid)?.cancel()
    }

    /// 어떤 소스로 잡힌 창인지까지 보여 준다. 목록이 이상할 때 원인을 좁히는 용도다.
    private func scanSummary() -> String {
        windows.map { window in
            let source = switch window.id {
            case .window: window.handle != nil ? "ax" : "ws"
            case .handle: "ax(번호없음)"
            case .application: "app"
            }
            return "\(window.ownerName)/\(source)『\(window.title)』"
        }
        .joined(separator: ", ")
    }

    private func recordDiscoveryOrder() {
        for window in windows where discoveryOrder[window.id] == nil {
            discoveryOrder[window.id] = nextDiscoveryNumber
            nextDiscoveryNumber += 1
        }
        let liveIdentities = Set(windows.map(\.id))
        discoveryOrder = discoveryOrder.filter { liveIdentities.contains($0.key) }
    }

    // MARK: - 정렬

    public func orderedWindows(by order: WindowOrder) -> [WindowInfo] {
        // windows 배열 자체가 MRU라 인덱스가 곧 최근 사용 순번이다.
        var focusRank: [WindowInfo.Identity: Int] = [:]
        for (index, window) in windows.enumerated() {
            focusRank[window.id] = index
        }

        return WindowOrdering.sorted(
            windows,
            by: order,
            focusRank: { focusRank[$0] ?? .max },
            creationRank: { discoveryOrder[$0] ?? 0 }
        )
    }

    private func removeWindows(ofPID pid: pid_t) {
        cancelRecheck(pid: pid)
        let remaining = windows.filter { $0.ownerPID != pid }
        guard remaining.count != windows.count else { return }
        windows = remaining
        notifyChange()
    }

    // MARK: - MRU

    private func promote(identity: WindowInfo.Identity) {
        guard let index = windows.firstIndex(where: { $0.id == identity }), index != 0 else { return }
        windows.insert(windows.remove(at: index), at: 0)
        notifyChange()
    }

    /// 앱이 앞으로 나오면 그 앱에서 지금 포커스를 가진 창을 최근 사용순 맨 앞으로 올린다.
    ///
    /// 이 읽기가 앱 내부 갱신과 경합해 **직전 창을 돌려주는 경우**가 알려져 있다. 그러면 창이
    /// 여러 개인 앱에서 목록 순서가 실제와 어긋난다. 우리에게도 나는지 재려고 무엇을 올렸는지
    /// 남긴다 — `활성화 요청` 로그와 대조하면 같은 창을 가리키는지 보인다.
    private func promoteFocusedWindow(ofPID pid: pid_t) {
        let appElement = AXUIElementCreateApplication(pid)
        guard let focused: AXUIElement = AX.attribute(appElement, kAXFocusedWindowAttribute) else {
            // 창을 노출하지 않는 앱은 앱 항목이 목록에 들어가 있다.
            Log.windows.debug("포커스 승격: pid \(pid, privacy: .public) 앱 항목 — 포커스 창 없음")
            promote(identity: .application(pid))
            return
        }

        let title: String = AX.attribute(focused, kAXTitleAttribute) ?? ""
        Log.windows.debug("포커스 승격: pid \(pid, privacy: .public) 『\(title, privacy: .public)』")
        promote(handle: WindowHandle(focused))
    }

    /// 손잡이로 항목을 찾아 승격한다.
    ///
    /// 손잡이는 신원이 아니므로 목록을 뒤져 그 항목의 신원을 얻어야 한다. 못 찾으면 아직
    /// 목록에 없는 창이고, 곧 올 재스캔이 받는다.
    private func promote(handle: WindowHandle) {
        guard let window = windows.first(where: { $0.handle == handle }) else { return }
        promote(identity: window.id)
    }

    private func refreshWindow(_ handle: WindowHandle) {
        guard let index = windows.firstIndex(where: { $0.handle == handle }),
              let app = NSRunningApplication(processIdentifier: windows[index].ownerPID),
              let updated = AccessibilitySource.makeWindowInfo(element: handle.element, app: app)
        else { return }

        windows[index] = updated
        notifyChange()
    }

    /// 죽은 손잡이를 새로 찾은 것으로 갈아 끼운다.
    ///
    /// 앱이 창은 그대로 둔 채 손접근성 노드만 다시 만들면 우리가 쥔 손잡이가 죽는다. 활성화가
    /// 그때 창 번호로 다시 찾는데, **다시 쥔 것을 여기 돌려놓지 않으면** 같은 창을 다시 골라도
    /// 또 죽은 손잡이로 시작하고 **그 창에 건 알림도 오지 않는다**(`observeWindow`가 죽은
    /// element에 걸려 있으므로).
    ///
    /// 신원이 창 번호라 **항목의 연속성은 끊기지 않는다** — 최근 사용순도 발견 순번도 그대로다.
    func replaceHandle(ofWindow windowID: CGWindowID, with element: AXUIElement) {
        let handle = WindowHandle(element)
        guard let index = windows.firstIndex(where: { $0.windowID == windowID }),
              windows[index].handle != handle
        else { return }

        Log.windows.debug("손잡이 교체 — 창 \(windowID, privacy: .public)")
        windows[index] = windows[index].replacingHandle(handle)
        notifications.observeWindow(handle, pid: windows[index].ownerPID)
    }

    // MARK: - 변경 알림

    private func notifyChange() {
        guard !isBatchingChanges else {
            hasPendingChange = true
            return
        }
        onChange?()
    }

    /// 안에서 목록이 몇 번 바뀌든 알림은 한 번만 나간다.
    private func withSingleChangeNotification(_ body: () -> Void) {
        isBatchingChanges = true
        body()
        isBatchingChanges = false

        guard hasPendingChange else { return }
        hasPendingChange = false
        onChange?()
    }

    // MARK: - 이벤트 처리

    private func handle(_ event: AXNotificationBridge.Event) {
        switch event {
        case .windowListChanged(let pid):
            rescan(pid: pid)
        case .windowFocused(let handle):
            promote(handle: handle)
        case .windowUpdated(let handle):
            refreshWindow(handle)
        }
    }

    // MARK: - 앱 생명주기

    private func subscribeToWorkspace() {
        observeWorkspace(NSWorkspace.didLaunchApplicationNotification) { [weak self] pid in
            self?.notifications.startObserving(pid: pid)
            self?.rescan(pid: pid)
        }
        observeWorkspace(NSWorkspace.didTerminateApplicationNotification) { [weak self] pid in
            self?.notifications.stopObserving(pid: pid)
            self?.removeWindows(ofPID: pid)
        }
        observeWorkspace(NSWorkspace.didActivateApplicationNotification) { [weak self] pid in
            guard let self else { return }
            // 앞에 나온 앱은 손접근성에 창을 내주는 경우가 많다. 대체 소스로 잡혀 있던 앱이라면
            // 이 시점에 다시 물어봐야 부속 창이 섞인 목록을 정확한 창 목록으로 바로잡을 수 있다.
            //
            // 재스캔과 MRU 승격이 각각 알림을 내면 앱을 전환할 때마다 목록 갱신이 두 번 간다.
            // 둘을 한 번의 변경으로 묶는다.
            withSingleChangeNotification {
                // 앱이 실행된 뒤에 목록 대상이 된 경우(이 앱이 설정 창을 띄울 때처럼)
                // 여기서 처음 감시를 건다. 이미 걸려 있으면 무시된다.
                notifications.startObserving(pid: pid)
                rescan(pid: pid)
                promoteFocusedWindow(ofPID: pid)
            }
        }
    }

    private func observeWorkspace(
        _ name: Notification.Name,
        action: @escaping @MainActor (pid_t) -> Void
    ) {
        let token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let pid = app?.processIdentifier else { return }
            // queue: .main으로 등록했으므로 항상 메인 스레드에서 호출된다.
            MainActor.assumeIsolated { action(pid) }
        }
        workspaceTokens.append(token)
    }

}
