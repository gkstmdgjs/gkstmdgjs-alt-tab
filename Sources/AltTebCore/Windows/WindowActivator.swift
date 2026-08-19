import AppKit
import ApplicationServices

/// 고른 창을 화면 맨 앞으로 가져온다.
///
/// **시도하고, 됐는지 확인하고, 안 됐으면 다음 수단으로 내려간다.** 이 순서가 전부다.
///
/// 예전에는 창의 출처와 상태에 따라 경로가 다섯 갈래로 갈렸고, 각 수단이 돌려주는 성공 여부를
/// 그대로 믿었다. 그런데 macOS의 활성화 API들은 **성공을 반환하고도 아무 일이 없는 경우가
/// 흔하다** — 비활성 앱의 `activate`는 조용히 무시되고, 최소화된 창은 raise로 복원되지 않는다.
/// 반환값 대신 화면 상태를 보고 판정하도록 바꾼 것이 이 타입의 핵심이다.
@MainActor
enum WindowActivator {
    /// 한 단을 시도한 뒤 결과를 확인하는 간격과 횟수.
    ///
    /// 창이 올라오는 것은 우리 요청과 별개로 진행되므로 곧바로는 알 수 없다. 대개 첫 확인에서
    /// 끝나고, 곱한 값(200ms)은 다음 수단으로 넘어가기까지 기다리는 최대 시간이다.
    private static let settleInterval = 40
    private static let settleAttempts = 5

    /// 죽은 손잡이를 창 번호로 다시 찾았을 때 알린다. 목록이 그것으로 갈아 끼운다.
    ///
    /// 활성화는 목록을 모르므로(그래야 순수하게 "고른 창을 세우는 일"만 한다) 통로만 두고
    /// 잇는 것은 `AppDelegate`가 한다.
    static var onHandleRefreshed: ((CGWindowID, AXUIElement) -> Void)?

    /// 지금 돌고 있는 활성화. **새 활성화가 시작되면 취소한다.**
    ///
    /// 사다리는 한 단에 200ms까지 기다리므로 최대 600ms를 산다. 그동안 사용자가 다음 전환을
    /// 확정하면 두 활성화가 겹치는데, 지난 것은 자기 창이 안 왔다고 보고(`hasArrived`가 거짓
    /// — 이미 새 창으로 넘어갔으니 당연하다) **사다리를 내려가 앱 단위로 그 창을 다시 올린다.**
    /// 방금 고른 창 대신 직전 창이, 그것도 그 앱의 다른 창까지 함께 올라온다.
    private static var activation: Task<Void, Never>?

    /// 창을 앞으로 세우는 수단. 위에서부터 시도한다.
    enum Step: Equatable {
        /// 그 창 **하나만** 앞으로 세운다. 같은 앱의 다른 창은 있던 자리에 둔다.
        case targetWindow
        /// 손접근성으로 창을 세우고 앱을 활성화한다. 최소화 복원도 여기서 한다.
        /// 앱 활성화라 그 앱의 창이 함께 올라온다.
        case accessibility
        /// 시스템에 앱 열기를 맡긴다. Dock 아이콘을 누른 것과 같아 창이 없거나 최소화된
        /// 상태에서도 창이 돌아온다. 대신 앱이 한 번 반응하는 티가 난다.
        case reopen
    }

    /// 이 항목에 시도할 수 있는 단계.
    ///
    /// 창 번호가 있어야 그 창 하나만 지목할 수 있고, 손접근성 핸들이 있어야 창을 직접 다룰 수
    /// 있다. 둘 다 없는 앱 항목은 앱 열기만 남는다. **어느 경우든 마지막 수단은 같다.**
    static func ladder(for window: WindowInfo) -> [Step] {
        var steps: [Step] = []
        if window.windowID != nil { steps.append(.targetWindow) }
        if window.handle != nil { steps.append(.accessibility) }
        steps.append(.reopen)
        return steps
    }

    static func activate(_ window: WindowInfo) {
        Log.switcher.debug(
            """
            활성화 요청: \(window.ownerName, privacy: .public) \
            [\(source(of: window), privacy: .public)\
            \(window.isMinimized ? ", 최소화" : "", privacy: .public)] \
            — \(window.title, privacy: .public)
            """
        )

        // 앞선 전환이 아직 사다리를 오르내리는 중이면 여기서 접는다.
        activation?.cancel()
        activation = Task { @MainActor in
            for step in ladder(for: window) {
                guard !Task.isCancelled else { return }
                guard !hasArrived(window) else { return }

                Log.switcher.debug("시도: \(String(describing: step), privacy: .public)")
                perform(step, on: window)
                guard await settles(window, after: step) else { continue }

                Log.switcher.debug("도착: \(String(describing: step), privacy: .public)")
                return
            }
            // 취소는 실패가 아니다. 다음 전환에 자리를 내준 것뿐이라 조용히 끝낸다.
            guard !Task.isCancelled else { return }
            Log.switcher.error("전환 실패 — \(window.ownerName, privacy: .public)")
        }
    }

    // MARK: - 판정

    /// 전환이 끝났다고 볼 수 있는가.
    ///
    /// "그 앱이 맨 앞인가"로는 부족하다. 최소화된 창을 고르면 앱만 앞으로 서고 화면은 그대로인데도
    /// 통과해 버린다. **고른 창이 실제로 화면 맨 앞에 보이는가**를 기준으로 삼는다.
    /// 최소화된 창은 화면 목록에 없으므로 이 하나로 자연히 걸러진다.
    /// 확인 한 번은 화면 한 장으로 판단한다. 판정 셋이 저마다 목록을 다시 훑으면 조회가 세 배가
    /// 되고, 그 사이 화면이 바뀌어 서로 다른 순간을 보고 판단하게 된다.
    ///
    /// - Parameter step: 방금 시도한 수단. **앱 열기는 창을 지목하지 않으므로 창 번호로 묻지
    ///   않는다.** 그 앱이 새 창을 열면 우리가 든 옛 번호는 영영 오지 않는데, 그 번호의 껍데기가
    ///   `exists`에 걸려 남아 있으면 성공을 영영 못 알아본다 — 실제로 Finder에서 창이 멀쩡히
    ///   열렸는데도 "전환 실패"가 거짓으로 기록됐다. 생략하면(미리보기 등) 가장 엄격한 창 기준.
    static func hasArrived(_ window: WindowInfo, after step: Step? = nil) -> Bool {
        let snapshot = WindowServerSnapshot()

        guard step != .reopen, let windowID = window.windowID else {
            return applicationHasCome(window, in: snapshot)
        }

        if snapshot.isFrontmost(windowID) { return true }

        // 창이 아직 있는데 앞에 없다면 아직 도착하지 않은 것이다. 최소화한 창이 여기 걸린다.
        guard !snapshot.exists(windowID) else { return false }

        // 창이 정말 사라졌다면 그 번호로는 영영 오지 않는다. 앱이 새 창을 내놓았는지로 본다.
        return applicationHasCome(window, in: snapshot)
    }

    private static func applicationHasCome(
        _ window: WindowInfo,
        in snapshot: WindowServerSnapshot
    ) -> Bool {
        snapshot.hasPresentableWindow(ofPID: window.ownerPID)
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == window.ownerPID
    }

    /// 사다리가 가장 오래 머무는 곳이라 **취소를 여기서도 본다.** 그러지 않으면 다음 전환이
    /// 시작된 뒤에도 최대 200ms를 더 기다렸다가 다음 단으로 내려간다.
    ///
    /// 취소는 "도착 못 함"으로 돌려준다. 호출부가 다음 단으로 넘어가려다 루프 맨 위의 취소
    /// 확인에 걸려 조용히 끝난다 — **도착했다고 하면 그 로그가 거짓이 된다.**
    private static func settles(_ window: WindowInfo, after step: Step) async -> Bool {
        for _ in 0..<settleAttempts {
            try? await Task.sleep(for: .milliseconds(settleInterval))
            guard !Task.isCancelled else { return false }
            if hasArrived(window, after: step) { return true }
        }
        return false
    }

    // MARK: - 수단

    private static func perform(_ step: Step, on window: WindowInfo) {
        switch step {
        case .targetWindow:
            raiseTargetWindowOnly(window)
        case .accessibility:
            raiseWithAccessibility(window)
        case .reopen:
            reopen(window)
        }
    }

    /// 고른 창 하나만 앞으로 세운다.
    ///
    /// 앱을 활성화하면 그 앱의 창이 한 덩어리로 올라온다. 창이 여러 개인 앱(Chrome·VSCode)에서
    /// 나머지까지 딸려 나오지 않게 하는 유일한 길이다.
    ///
    /// **성공했는지는 여기서 판단하지 않는다.** `FrontWindow.raise`는 이미 닫힌 창이나 최소화된
    /// 창에도 성공을 돌려주므로, 사다리가 `hasArrived`로 확인하고 안 됐으면 다음 단으로 내려간다.
    private static func raiseTargetWindowOnly(_ window: WindowInfo) {
        guard let windowID = window.windowID else { return }

        // 최소화된 창은 이 경로로 복원되지 않는다. 손접근성이 있으면 먼저 펴 준다.
        if window.isMinimized, let handle = window.handle {
            AX.setAttribute(handle.element, kAXMinimizedAttribute, false as CFTypeRef)
        }
        FrontWindow.raise(windowID, ofPID: window.ownerPID)

        // 앱 안에서의 순서도 맞춰야 다음에 그 앱을 활성화했을 때 이 창이 나온다.
        if let handle = window.handle {
            raise(handle.element, of: window)
        }
    }

    private static func raiseWithAccessibility(_ window: WindowInfo) {
        guard let handle = window.handle else { return }

        // 최소화된 창은 raise가 통하지 않으므로 먼저 복원한다.
        if window.isMinimized {
            AX.setAttribute(handle.element, kAXMinimizedAttribute, false as CFTypeRef)
        }
        raise(handle.element, of: window)

        // 창을 앱 안에서 세우는 것과 앱을 앞으로 세우는 것은 별개다. 둘 다 해야 화면에 나온다.
        let appElement = AXUIElementCreateApplication(window.ownerPID)
        AX.setAttribute(appElement, kAXFrontmostAttribute, true as CFTypeRef)
    }

    /// 창을 앱 안에서 앞으로 세운다. **손잡이가 죽었으면 다시 찾아 쥐고 한 번 더 시도한다.**
    ///
    /// 앱이 창은 그대로 둔 채 손접근성 노드만 다시 만드는 경우가 있다. 그러면 목록을 만들 때
    /// 쥔 손잡이가 죽어 `.invalidUIElement`로 튕기는데, 그대로 두면 0단과 1단이 **같은 이유로**
    /// 함께 실패해 앱 열기까지 내려간다. 그러면 그 앱의 다른 창까지 딸려 올라와, 창 하나만
    /// 세우려던 것이 무너진다.
    ///
    /// 다시 쥔 것은 **목록에도 돌려준다**(`onHandleRefreshed`). 그러지 않으면 같은 창을 다시
    /// 골라도 또 죽은 손잡이로 시작하고, 그 창에 건 알림도 죽은 element에 걸린 채 남는다.
    private static func raise(_ element: AXUIElement, of window: WindowInfo) {
        guard AX.perform(element, kAXRaiseAction) == .invalidUIElement else { return }
        guard let windowID = window.windowID,
              let fresh = WindowIdentity.element(for: windowID, ofPID: window.ownerPID)
        else { return }

        Log.switcher.debug("죽은 손잡이를 다시 찾음 — 창 \(windowID, privacy: .public)")
        AX.perform(fresh, kAXRaiseAction)
        onHandleRefreshed?(windowID, fresh)
    }

    /// 시스템에 앱 열기를 맡긴다.
    ///
    /// `NSRunningApplication.activate`는 여기서 쓸 수 없다. 스위처는 포커스를 뺏지 않는 패널이라
    /// 우리 앱은 늘 비활성이고, **비활성 앱의 활성화 요청은 성공을 반환하고도 버려진다.**
    /// 반환값도 `isActive`도 믿을 수 없어 시스템에 맡긴다.
    private static func reopen(_ window: WindowInfo) {
        guard let app = NSRunningApplication(processIdentifier: window.ownerPID) else { return }

        guard let bundleURL = app.bundleURL else {
            app.activate(options: .activateAllWindows)
            return
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { _, error in
            guard let error else { return }
            Log.switcher.error("앱 열기 실패: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 이 창을 어느 소스에서 찾았는지. 문제가 생겼을 때 경로를 가르는 첫 단서다.
    private static func source(of window: WindowInfo) -> String {
        switch window.id {
        case .window: window.handle != nil ? "손접근성" : "WindowServer"
        case .handle: "손접근성(창번호 없음)"
        case .application: "앱 항목"
        }
    }
}
