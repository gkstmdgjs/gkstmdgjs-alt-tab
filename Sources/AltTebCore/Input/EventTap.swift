import Carbon
import CoreGraphics
import Foundation

/// CGEventTap 콜백. 메인 런루프에 붙이므로 항상 메인 스레드에서 호출된다.
///
/// C 콜백 경계라 컴파일러가 격리를 증명할 수 없어 명시적으로 표시한다.
private let eventTapCallback: CGEventTapCallBack = { _, type, event, userInfo in
    let passthrough = Unmanaged.passUnretained(event)
    guard let userInfo else { return passthrough }

    nonisolated(unsafe) let incoming = event
    nonisolated(unsafe) let context = userInfo

    let shouldConsume = MainActor.assumeIsolated { () -> Bool in
        let tap = Unmanaged<EventTap>.fromOpaque(context).takeUnretainedValue()
        return tap.handle(type: type, event: incoming) == .consume
    }
    return shouldConsume ? nil : passthrough
}

/// 키보드 이벤트를 가로채는 이벤트 탭.
///
/// Carbon의 RegisterEventHotKey 대신 이것을 쓰는 이유는 **모디파이어를 떼는 순간**을 알아야
/// 하기 때문이다. HotKey API는 키 조합이 눌린 시점만 알려주므로 alt-tab 방식의 인터랙션을
/// 만들 수 없다.
@MainActor
final class EventTap {
    enum Decision {
        /// 이벤트를 원래 대상 앱으로 전달한다.
        case pass
        /// 이벤트를 삼킨다. 스위처가 처리한 Tab이 편집 중인 문서에 들어가면 안 된다.
        case consume
    }

    typealias Handler = @MainActor (CGEventType, CGEvent) -> Decision

    private let handler: Handler
    private var machPort: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var lastCallbackAt: Date?
    private var tapStartedAt: Date?
    private var rebuiltAt: Date?
    private var health = EventTapHealth.RecoveryState()

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    /// - Returns: 탭 생성 성공 여부. 손접근성 권한이 없으면 조용히 실패한다.
    @discardableResult
    func start() -> Bool {
        guard machPort == nil else { return true }
        if tapStartedAt == nil { tapStartedAt = Date() }

        // 마우스 눌림도 받는다. 스위처가 열려 있을 때 바깥을 클릭하면 취소해야 하는데,
        // 오버레이 밖에서 일어나는 클릭은 패널이 알 방법이 없다.
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)

        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            // 이벤트를 삼키려면 listenOnly가 아닌 defaultTap이어야 한다.
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            Log.input.error("이벤트 탭 생성 실패 — 손접근성 권한을 확인하세요")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        machPort = port
        runLoopSource = source
        Log.input.info("이벤트 탭 시작")
        return true
    }

    func stop() {
        invalidatePort()
        tapStartedAt = nil
        lastCallbackAt = nil
        rebuiltAt = nil
        health = EventTapHealth.RecoveryState()
    }

    private func invalidatePort() {
        guard let machPort else { return }
        CGEvent.tapEnable(tap: machPort, enable: false)
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CFMachPortInvalidate(machPort)
        self.machPort = nil
        runLoopSource = nil
    }

    /// 회차 취소 여부는 상태를 가진 Controller가 정한다.
    func checkHealth() -> Int {
        guard let tapStartedAt else { return 0 }
        let now = Date()
        let isSecureInput = IsSecureEventInputEnabled()
        // 보안 입력에서는 시스템 조회도 생략하고 누적 근거를 버린다.
        let systemElapsed = isSecureInput ? 0 : min(
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged)
        )
        let callbackElapsed = now.timeIntervalSince(lastCallbackAt ?? tapStartedAt)
        let checks = health.observe(now: now, secondsSinceSystemInput: systemElapsed,
            secondsSinceOurCallback: callbackElapsed, isSecureInput: isSecureInput)
        if checks > 0 {
            let mismatchElapsed = now.timeIntervalSince(health.mismatchSince ?? now)
            Log.input.notice(
                "이벤트 탭 귀먹음 — 시스템 입력 \(systemElapsed, privacy: .public)초 전 · 콜백 \(callbackElapsed, privacy: .public)초 전 · 어긋남 \(mismatchElapsed, privacy: .public)초 지속 · 확인 \(checks)회"
            )
        }
        return checks
    }

    func rebuild() {
        let now = Date()
        health.didAttemptRecovery(at: now)
        // 생성만으로 누락 근거를 지우면, 입력이 더 없는 장애는 다음 재시도에 도달하지 못한다.
        invalidatePort()
        if start() {
            rebuiltAt = now
            Log.input.notice("이벤트 탭 다시 만듦 — 생성 성공")
        } else {
            rebuiltAt = nil
            Log.input.notice(
                "이벤트 탭 재생성 실패 — \(self.health.recoveryAttempts)회 연속 · 다음 시도 \(self.health.recoveryDelay, privacy: .public)초 뒤"
            )
        }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Decision {
        let now = Date()
        lastCallbackAt = now
        health.clearMismatch()
        // 시스템은 탭이 너무 느리거나 사용자 입력이 몰리면 탭을 꺼버린다.
        // 되살리지 않으면 어느 순간 조용히 동작을 멈춘다.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let machPort {
                CGEvent.tapEnable(tap: machPort, enable: true)
                Log.input.notice("이벤트 탭이 비활성화되어 재활성화함")
            }
            return .pass
        }
        // 비활성화 알림은 실제 입력 수신의 증거가 아니다.
        health.receivedCallback()
        if let rebuiltAt {
            Log.input.notice("이벤트 탭 복구 확인 — 재생성 \(now.timeIntervalSince(rebuiltAt), privacy: .public)초 만에 첫 콜백")
            self.rebuiltAt = nil
        }
        return handler(type, event)
    }
}
