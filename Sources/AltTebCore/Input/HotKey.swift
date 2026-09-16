import Carbon

/// Carbon 응용 프로그램 이벤트는 메인 런루프에서 오지만 C 경계는 격리를 표현하지 못한다.
private let hotKeyCallback: EventHandlerUPP = { _, event, userInfo in
    guard let event, let userInfo else { return OSStatus(eventNotHandledErr) }
    var identifier = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
    guard status == noErr else { return status }

    nonisolated(unsafe) let context = userInfo
    let incoming = identifier
    return MainActor.assumeIsolated {
        let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
        return hotKey.receive(incoming)
    }
}

/// 탭이 키 이벤트를 받지 못하는 동안에도 트리거를 받을 수 있도록 별도로 등록한다.
@MainActor
final class HotKey {
    /// 다른 Carbon 핸들러의 이벤트를 가로채지 않도록 서명과 등록별 번호를 함께 비교한다.
    private static let signature: OSType = 0x41545442 // ATTB
    private static var nextIdentifier: UInt32 = 0

    private var identifier: EventHotKeyID?
    private var reference: EventHotKeyRef?
    private var handlerReference: EventHandlerRef?
    private var onPress: (@MainActor () -> Void)?
    private(set) var pressCount = 0

    @discardableResult
    func register(_ shortcut: ShortcutSpec, onPress: @escaping @MainActor () -> Void) -> Bool {
        unregister()
        pressCount = 0
        let modifiers = ShortcutSpec.carbonModifiers(from: shortcut.holdModifiers)
        guard modifiers != 0 else {
            Log.input.error("핫키 등록 생략 — 유지 모디파이어가 없음")
            return false
        }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed))
        let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback,
            1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerReference)
        guard handlerStatus == noErr else {
            Log.input.error("핫키 핸들러 등록 실패 — 상태 \(handlerStatus, privacy: .public)")
            unregister()
            return false
        }

        Self.nextIdentifier &+= 1
        let identifier = EventHotKeyID(signature: Self.signature, id: Self.nextIdentifier)
        // 독점 선점을 요구하지 않는다. 수신 성공은 등록 반환값과 별도로 확인한다.
        let status = RegisterEventHotKey(UInt32(shortcut.triggerKey), modifiers, identifier,
            GetApplicationEventTarget(), 0, &reference)
        guard status == noErr else {
            Log.input.error("핫키 등록 실패 — 상태 \(status, privacy: .public), 탭 경로만 사용")
            unregister()
            return false
        }
        self.identifier = identifier
        self.onPress = onPress
        Log.input.info("핫키 등록 성공 — 키 \(shortcut.triggerKey, privacy: .public), 모디파이어 \(modifiers, privacy: .public)")
        return true
    }

    func unregister() {
        if let reference { UnregisterEventHotKey(reference) }
        if let handlerReference { RemoveEventHandler(handlerReference) }
        reference = nil
        handlerReference = nil
        identifier = nil
        onPress = nil
    }

    fileprivate func receive(_ incoming: EventHotKeyID) -> OSStatus {
        guard let identifier,
              incoming.signature == identifier.signature, incoming.id == identifier.id
        else { return OSStatus(eventNotHandledErr) }
        pressCount += 1
        onPress?()
        return noErr
    }
}
