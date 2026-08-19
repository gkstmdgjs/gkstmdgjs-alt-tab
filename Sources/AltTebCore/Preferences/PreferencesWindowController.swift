import AppKit
import SwiftUI

/// 설정 창을 띄우고 하나만 유지한다.
@MainActor
final class PreferencesWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    func show() {
        if let window {
            bringToFront(window)
            return
        }

        // styleMask는 반드시 생성 시점에 확정한다. NSWindow(contentViewController:)로 만든 뒤
        // 나중에 바꾸면 SwiftUI 호스팅 뷰의 제약이 깨져 레이아웃 사이클에서 예외로 죽는다.
        let created = NSWindow(
            contentRect: NSRect(origin: .zero, size: PreferencesView.windowSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        created.title = "\(AppInfo.displayName) 설정"
        created.isReleasedWhenClosed = false
        created.delegate = self
        created.contentView = NSHostingView(rootView: PreferencesView(preferences: .shared))
        // 호스팅 뷰가 붙은 뒤 다시 잡아 줘야 SwiftUI가 요구한 크기로 창이 부풀지 않는다.
        created.setContentSize(PreferencesView.windowSize)
        created.center()

        window = created
        bringToFront(created)
    }

    /// 닫힌 창을 다시 쓰지 않고 매번 새로 만든다. 숨겨진 창에 SwiftUI가 갱신을 시도하다
    /// 죽는 경우를 원천적으로 없앤다.
    func windowWillClose(_ notification: Notification) {
        window = nil
        // 창을 닫았으니 다시 메뉴바에만 사는 앱으로 돌아간다.
        NSApp.setActivationPolicy(.accessory)
    }

    /// 설정 창을 앞으로 가져온다.
    ///
    /// 메뉴바 앱은 Dock 아이콘이 없어, 창이 다른 앱 뒤로 밀리면 되돌릴 방법이 사라진다
    /// (Cmd+Tab에도 나타나지 않는다). 그래서 **설정 창이 떠 있는 동안만 일반 앱으로 바꿔**
    /// Dock에 자리를 만든다. 창을 닫으면 원래대로 돌아간다.
    ///
    /// 메뉴에서 호출되면 메뉴가 닫히는 중이라 활성화가 무시되기도 해서 다음 런루프로 미룬다.
    private func bringToFront(_ window: NSWindow) {
        // 기다리는 곳이 없어 취소 지점을 두지 않는다. 다음 런루프로 미루기만 한다.
        Task { @MainActor in
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }
}
