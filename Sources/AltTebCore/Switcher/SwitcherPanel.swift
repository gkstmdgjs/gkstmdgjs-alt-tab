import AppKit

/// 스위처 오버레이 창.
///
/// 일반 NSWindow를 쓰면 창을 띄우는 순간 직전 앱이 비활성화되어 "직전 창"이라는 개념 자체가
/// 무너진다. nonactivatingPanel + canBecomeKey=false 조합이라야 포커스를 건드리지 않는다.
final class SwitcherPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        // 전체화면 앱이나 다른 창에 가리지 않도록 메뉴 수준까지 올린다.
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .none
        // 키 윈도우가 아니어도 호버를 추적하려면 이동 이벤트를 받아야 한다.
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
