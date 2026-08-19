import AppKit

@MainActor
final class StatusItemController: NSObject {
    /// 메뉴가 화면을 넘칠 만큼 길어지는 것을 막는 상한.
    private static let maximumListedWindows = 25
    /// 메뉴 폭은 가장 긴 항목이 정한다. 창 제목을 그대로 쓰면 메뉴가 화면 절반을 덮는다.
    private static let maximumMenuTitleLength = 46
    /// 메뉴 항목 텍스트 높이에 맞춘 아이콘 크기. 더 키우면 줄 간격이 벌어진다.
    private static let menuIconSide: CGFloat = 16

    private var statusItem: NSStatusItem?
    private let registry: WindowRegistry
    private let preferencesWindow = PreferencesWindowController()

    init(registry: WindowRegistry) {
        self.registry = registry
        super.init()
    }

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = MenuBarIcon.make()
        item.button?.image?.accessibilityDescription = AppInfo.displayName

        // menu를 미리 붙이면 클릭이 곧장 메뉴로 넘어가 좌·우 클릭을 구분할 수 없다.
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        statusItem = item
        applyVisibility()
    }

    /// 설정에 따라 메뉴바에서 아이콘을 감춘다. 항목을 없애지 않고 숨기기만 하므로
    /// 다시 켜면 그대로 돌아온다.
    func applyVisibility() {
        statusItem?.isVisible = Preferences.shared.showMenuBarIcon
    }

    /// 메뉴바 아이콘을 숨긴 뒤에는 앱을 다시 실행하는 것이 설정으로 들어오는 통로다.
    func openPreferencesWindow() {
        preferencesWindow.show()
    }

    // MARK: - 클릭 처리

    @objc private func statusItemClicked() {
        let isRightClick = NSApp.currentEvent?.type == .rightMouseUp
        present(isRightClick ? makeManagementMenu() : makeWindowListMenu())
    }

    /// 메뉴를 잠깐 붙여 띄운 뒤 곧바로 떼어낸다. 붙인 채로 두면 다음 클릭에서
    /// action이 호출되지 않아 좌·우 구분이 사라진다.
    private func present(_ menu: NSMenu) {
        guard let statusItem else { return }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    // MARK: - 메뉴 구성

    private func makeWindowListMenu() -> NSMenu {
        let menu = NSMenu()

        guard PermissionGate.hasAccessibility else {
            appendAccessibilityPrompt(to: menu)
            appendFooter(to: menu)
            return menu
        }

        let order = Preferences.shared.windowOrder
        let windows = registry.orderedWindows(by: order)
        if windows.isEmpty {
            menu.addItem(disabled: "열린 창 없음")
        } else {
            menu.addItem(disabled: "창 \(windows.count)개 (\(order.localizedName))")
            menu.addItem(.separator())
            for window in windows.prefix(Self.maximumListedWindows) {
                menu.addItem(makeWindowItem(for: window))
            }
            let overflow = windows.count - Self.maximumListedWindows
            if overflow > 0 {
                menu.addItem(disabled: "… 외 \(overflow)개")
            }
        }

        appendFooter(to: menu)
        return menu
    }

    private func makeManagementMenu() -> NSMenu {
        let menu = NSMenu()

        appendUpdateNotice(to: menu)
        // 버전은 설정 창 "일반" 탭에서만 보여 준다. 메뉴에도 두면 두 곳을 함께 고쳐야 한다.
        menu.addItem(action: #selector(openPreferences), title: "설정…", keyEquivalent: ",", target: self)

        menu.addItem(.separator())
        menu.addItem(
            withTitle: "종료",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        return menu
    }

    /// 창을 고르면 그 창으로 바로 전환된다. 스위처를 열지 않고도 쓸 수 있는 통로다.
    private func makeWindowItem(for window: WindowInfo) -> NSMenuItem {
        let item = NSMenuItem(
            title: menuTitle(for: window),
            action: #selector(activateWindow(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = window.id
        item.image = AppInfo.icon(ofPID: window.ownerPID, size: Self.menuIconSide)
        return item
    }

    private func menuTitle(for window: WindowInfo) -> String {
        // 창 제목이 없는 앱 항목은 앱 이름만 쓴다. "Finder — Finder"처럼 겹쳐 보이지 않게.
        var title = window.title.isEmpty
            ? window.ownerName
            : "\(window.ownerName) — \(window.title)"

        if title.count > Self.maximumMenuTitleLength {
            title = title.prefix(Self.maximumMenuTitleLength)
                .trimmingCharacters(in: .whitespaces) + "…"
        }
        return window.isMinimized ? "\(title) (최소화됨)" : title
    }

    /// 새 버전이 있을 때만 맨 위에 붙인다. **없으면 메뉴에 흔적이 없다** — 늘 자리를 차지하면
    /// 다섯 항목짜리 메뉴에서 눈에 띄지 않는다.
    private func appendUpdateNotice(to menu: NSMenu) {
        guard case .available(let version, let page) = UpdateChecker.shared.state else { return }

        let item = NSMenuItem(
            title: "새 버전 \(version)",
            action: #selector(openReleasePage(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = page
        menu.addItem(item)
        menu.addItem(.separator())
    }

    private func appendAccessibilityPrompt(to menu: NSMenu) {
        menu.addItem(disabled: "손쉬운 사용 권한이 필요합니다")
        let openSettings = NSMenuItem(
            title: "시스템 설정 열기…",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        openSettings.target = self
        menu.addItem(openSettings)
    }

    private func appendFooter(to menu: NSMenu) {
        menu.addItem(.separator())
        menu.addItem(disabled: "\(AppInfo.displayName) \(AppInfo.versionDescription)")
        menu.addItem(
            withTitle: "종료",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
    }

    // MARK: - 동작

    @objc private func openPreferences() {
        preferencesWindow.show()
    }

    @objc private func openAccessibilitySettings() {
        PermissionGate.openAccessibilitySettings()
    }

    @objc private func openReleasePage(_ sender: NSMenuItem) {
        guard let page = sender.representedObject as? URL else { return }
        NSWorkspace.shared.open(page)
    }

    @objc private func activateWindow(_ sender: NSMenuItem) {
        guard let identity = sender.representedObject as? WindowInfo.Identity,
              let window = registry.windows.first(where: { $0.id == identity })
        else { return }
        WindowActivator.activate(window)
    }
}

private extension NSMenu {
    /// 클릭할 수 없는 정보성 항목.
    func addItem(disabled title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        addItem(item)
    }

    /// target을 지정해야 상태 항목 메뉴에서 동작이 전달된다.
    func addItem(action: Selector, title: String, keyEquivalent: String = "", target: AnyObject) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = target
        addItem(item)
    }
}
