import AppKit
import Carbon
import CoreGraphics

/// 키 입력을 받아 창 전환을 수행한다.
@MainActor
public final class SwitcherController {
    private let registry: WindowRegistry

    /// 설정에서 매번 읽어 단축키 변경이 재시작 없이 반영되게 한다.
    private var shortcut: ShortcutSpec { Preferences.shared.shortcut }

    private var machine = SwitcherStateMachine()

    private lazy var presenter: SwitcherPresenter = {
        let presenter = SwitcherPresenter()
        presenter.onHoverIndex = { [weak self] index in
            self?.apply(.pointerMoved(to: index))
        }
        presenter.onClickIndex = { [weak self] index in
            self?.apply(.pointerClicked(at: index))
        }
        return presenter
    }()

    /// 스위처가 열린 동안의 창 목록. 열린 채로 목록이 바뀌면 선택 인덱스가 엉키므로 고정한다.
    private var snapshot: [WindowInfo] = []
    /// 스냅샷에서 지금 쓰고 있는 창의 위치. 첫 Tab이 여기서 한 칸 움직인다.
    private var currentIndexInSnapshot = 0
    /// Shift를 "새로 누른" 순간만 잡기 위해 직전 상태를 기억한다.
    private var wasShiftDown = false
    private var healthTask: Task<Void, Never>?
    private let hotKey = HotKey()
    private var shortcutObserver: NSObjectProtocol?
    private var registeredShortcut: ShortcutSpec?
    private var lastTapTriggerAt: Date?
    private var lastHotKeyTriggerAt: Date?

    private lazy var eventTap = EventTap { [weak self] type, event in
        self?.handle(type: type, event: event) ?? .pass
    }

    public init(registry: WindowRegistry) {
        self.registry = registry
    }

    @discardableResult
    public func start() -> Bool {
        let started = eventTap.start()
        startHotKey()
        guard healthTask == nil else { return started }
        healthTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(EventTapHealth.healthCheckInterval))
                } catch { return }
                guard !Task.isCancelled, let self else { return }
                self.checkEventTapHealth()
            }
        }
        return started
    }

    public func stop() {
        healthTask?.cancel()
        healthTask = nil
        if let shortcutObserver { NotificationCenter.default.removeObserver(shortcutObserver) }
        shortcutObserver = nil
        hotKey.unregister()
        registeredShortcut = nil
        lastTapTriggerAt = nil
        lastHotKeyTriggerAt = nil
        eventTap.stop()
    }

    private func startHotKey() {
        guard shortcutObserver == nil else { return }
        // onChange는 메뉴바 표시가 소유한다. 저장 통지를 관찰해 그 콜백을 보존한다.
        shortcutObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshHotKey() }
        }
        refreshHotKey()
    }

    private func refreshHotKey() {
        let updated = shortcut
        guard updated != registeredShortcut else { return }
        hotKey.unregister()
        registeredShortcut = updated
        lastTapTriggerAt = nil
        lastHotKeyTriggerAt = nil
        hotKey.register(updated) { [weak self] in self?.handleHotKey() }
    }

    private func checkEventTapHealth() {
        let deafChecks = eventTap.checkHealth()
        guard deafChecks > 0 else { return }
        if machine.isActive {
            guard deafChecks >= EventTapHealth.deafChecksBeforeClosingSession else { return }
            Log.input.notice("이벤트 탭 회차 취소 — 열린 채 귀먹어 닫고 다시 만든다")
            apply(.cancelled)
        }
        eventTap.rebuild()
    }

    // MARK: - 이벤트 해석

    private func handle(type: CGEventType, event: CGEvent) -> EventTap.Decision {
        switch type {
        case .keyDown:
            return handleKeyDown(event)
        case .flagsChanged:
            return handleFlagsChanged(event)
        case .leftMouseDown, .rightMouseDown:
            return handleMouseDown(event)
        default:
            return .pass
        }
    }

    /// 오버레이 밖을 클릭하면 아무것도 고르지 않고 닫는다.
    ///
    /// 클릭은 삼킨다. 사용자는 스위처를 물리려던 것이지 뒤에 있는 앱을 조작하려던 것이 아니다.
    /// 메뉴 바깥을 클릭했을 때 메뉴만 닫히는 것과 같은 감각이다.
    private func handleMouseDown(_ event: CGEvent) -> EventTap.Decision {
        guard machine.isActive else { return .pass }
        // 오버레이 위쪽 클릭은 셀이 직접 처리하므로 건드리지 않는다.
        guard !presenter.containsDisplayPoint(event.location) else { return .pass }

        Log.switcher.debug(
            """
            바깥 클릭으로 닫음 — 위치 \(Int(event.location.x), privacy: .public),\
            \(Int(event.location.y), privacy: .public)
            """
        )
        apply(.cancelled)
        return .consume
    }

    private func handleKeyDown(_ event: CGEvent) -> EventTap.Decision {
        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))

        if machine.isActive, keyCode == KeyCode.escape {
            Log.switcher.debug("Esc 로 닫음")
            return apply(.cancelled)
        }

        guard keyCode == shortcut.triggerKey,
              shortcut.isHoldSatisfied(by: event.flags)
        else { return .pass }

        let now = Date()
        guard HotKeyGate.shouldAccept(.tap, now: now,
            lastTapTriggerAt: lastTapTriggerAt, lastHotKeyTriggerAt: lastHotKeyTriggerAt)
        else {
            logDuplicate(from: .tap, now: now, otherAcceptedAt: lastHotKeyTriggerAt)
            return .consume
        }
        lastTapTriggerAt = now
        return apply(.triggerPressed(reverse: event.flags.contains(.maskShift)))
    }

    private func handleHotKey() {
        let now = Date()
        guard HotKeyGate.shouldAccept(.hotKey, now: now,
            lastTapTriggerAt: lastTapTriggerAt, lastHotKeyTriggerAt: lastHotKeyTriggerAt)
        else {
            logDuplicate(from: .hotKey, now: now, otherAcceptedAt: lastTapTriggerAt)
            return
        }
        lastHotKeyTriggerAt = now
        Log.input.notice("핫키로 트리거 — 보안 입력 \(IsSecureEventInputEnabled() ? "켜짐" : "꺼짐", privacy: .public)")
        apply(.triggerPressed(reverse: false))
    }

    private func logDuplicate(from source: HotKeyGate.TriggerSource, now: Date, otherAcceptedAt: Date?) {
        guard let otherAcceptedAt else { return }
        let incoming = source == .tap ? "탭" : "핫키"
        let accepted = source == .tap ? "핫키" : "탭"
        let elapsed = Int(now.timeIntervalSince(otherAcceptedAt) * 1000)
        Log.input.debug("트리거 무시 — \(incoming, privacy: .public) 입구, \(accepted, privacy: .public)이 \(elapsed, privacy: .public)ms 전에 처리함")
    }

    private func handleFlagsChanged(_ event: CGEvent) -> EventTap.Decision {
        let flags = event.flags
        let shiftIsDown = flags.contains(.maskShift)
        defer { wasShiftDown = shiftIsDown }

        // 유지 키를 뗐다 — 선택 확정.
        guard shortcut.isHoldSatisfied(by: flags) else {
            if machine.isActive {
                // 유지 키가 풀린 것이 사용자의 손인지 다른 곳에서 온 이벤트인지 로그로 가른다.
                Log.switcher.debug("유지 키 풀림 — flags \(flags.rawValue, privacy: .public)")
                apply(.holdReleased)
            }
            // 모디파이어 이벤트는 절대 삼키지 않는다. 삼키면 다른 앱이 추적하는
            // 모디파이어 상태가 눌린 채로 남아버린다.
            return .pass
        }

        // 스위처가 열린 채로 Shift를 새로 누르면 한 칸 되돌아간다.
        if machine.isActive, shiftIsDown, !wasShiftDown {
            apply(.triggerPressed(reverse: true))
        }
        return .pass
    }

    // MARK: - 상태 적용

    @discardableResult
    private func apply(_ input: SwitcherInput) -> EventTap.Decision {
        if !machine.isActive, case .triggerPressed = input {
            snapshot = switchableWindows()
            currentIndexInSnapshot = WindowOrdering.indexOfCurrentWindow(
                in: snapshot,
                current: registry.windows.first?.id
            )
        }

        let action = machine.apply(
            input,
            windowCount: snapshot.count,
            currentIndex: currentIndexInSnapshot
        )
        if case .commit = action {
            Log.switcher.debug("확정 경로: \(String(describing: input), privacy: .public)")
        }
        return perform(action)
    }

    private func perform(_ action: SwitcherAction) -> EventTap.Decision {
        switch action {
        case .none:
            return .pass

        case .open(let index):
            logSelection(at: index)
            presenter.show(windows: snapshot, selectedIndex: index)
            return .consume

        case .moveSelection(let index):
            logSelection(at: index)
            presenter.updateSelection(index)
            return .consume

        case .commit(let index):
            guard let window = snapshot[safe: index] else {
                presenter.hide()
                snapshot = []
                return .pass
            }
            // 미리보기를 먼저 남긴 뒤 창을 올린다. 순서가 반대면 그 틈에 옛 화면이 드러난다.
            presenter.hide(revealing: window)

            WindowActivator.activate(window)
            snapshot = []
            return .pass

        case .dismiss:
            // 미리보기로 열어 둔 창은 여기서 모두 열기 전으로 되돌아간다.
            presenter.hide()
            snapshot = []
            return .consume
        }
    }

    /// 목록은 선택한 정렬 그대로 둔다. 순서를 돌리면 "이름순"을 골라도 중간부터 시작해
    /// 정렬이 적용되지 않은 것처럼 보인다. 출발점은 currentIndex로 따로 알려 준다.
    private func switchableWindows() -> [WindowInfo] {
        let preferences = Preferences.shared
        var windows = registry.orderedWindows(by: preferences.windowOrder)

        // 목록이 만들어진 뒤 앱이 종료되거나 메뉴바 앱으로 돌아갔을 수 있다(이 앱의 설정 창이
        // 그렇다). 레지스트리 갱신이 늦어도 스위처에는 남지 않도록 여는 시점에 다시 확인한다.
        //
        // 창이 아니라 **앱마다** 한 번씩 묻는다. 창이 여럿인 앱(Chrome·VSCode)에서 같은 답을
        // 창 수만큼 다시 구하게 되기 때문이다.
        var isSwitchableByPID: [pid_t: Bool] = [:]
        windows = windows.filter { window in
            if let known = isSwitchableByPID[window.ownerPID] { return known }

            let switchable = NSRunningApplication(processIdentifier: window.ownerPID)
                .map(AccessibilitySource.isSwitchable) ?? false
            isSwitchableByPID[window.ownerPID] = switchable
            return switchable
        }

        if !preferences.showMinimizedWindows {
            windows = windows.filter { !$0.isMinimized }
        }

        Log.switcher.debug(
            """
            정렬 \(preferences.windowOrder.rawValue, privacy: .public): \
            \(windows.map(\.ownerName).joined(separator: " / "), privacy: .public)
            """
        )
        return windows
    }

    private func logSelection(at index: Int) {
        guard let window = snapshot[safe: index] else { return }
        Log.switcher.debug("선택 \(index + 1)/\(self.snapshot.count): \(window.displayTitle)")
    }
}
