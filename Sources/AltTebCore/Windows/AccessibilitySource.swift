import AppKit
import ApplicationServices

/// 창 목록을 만드는 진입점. 손접근성을 우선 쓰고 모자란 곳을 WindowServer로 메운다.
///
/// 손접근성은 최소화된 창과 다른 Space의 창까지 보여주고, 개별 창을 지목해 앞으로 세울 수도
/// 있어 1순위다. 다만 창을 전혀 노출하지 않는 앱이 적지 않아 [WindowServerSource]가 2순위로
/// 받쳐 준다. 둘 다 빈손이면 앱 자체를 항목 하나로 세운다.
@MainActor
enum AccessibilitySource {
    /// 응답이 없는 앱 하나 때문에 열거 전체가 멈추는 것을 막는 상한.
    /// 기본값 6초는 너무 길고, 반대로 너무 짧으면 바쁜 앱의 창이 통째로 누락된다.
    private static let messagingTimeoutSeconds: Float = 1.0

    /// 목록에 오를 수 있는 앱인지. Dock에 자리를 갖는 일반 앱만 대상이다.
    ///
    /// 이 앱도 예외가 아니다. 설정 창을 띄우는 동안에는 일반 앱이 되므로 목록에 함께 실리고,
    /// 창을 닫아 메뉴바 앱으로 돌아가면 자연히 빠진다. 스위처 오버레이나 미리보기 같은 보조
    /// 창은 표준 창이 아니고 창 레이어도 달라 뒤쪽 필터에서 걸러진다.
    static func isSwitchable(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular
    }

    /// 목록에 오를 수 있는 앱. Dock에 뜨는 일반 앱만 대상이며 자기 자신은 뺀다.
    static func switchableApplications() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter(isSwitchable)
    }

    static func allWindows() -> [WindowInfo] {
        // 시스템 창 목록은 한 번만 조회해 앱들이 나눠 쓴다.
        let snapshot = WindowServerSnapshot()
        return switchableApplications().flatMap { entries(for: $0, snapshot: snapshot) }
    }

    /// 앱 하나가 목록에 기여하는 항목들.
    ///
    /// 손접근성이 창을 주지 않으면 WindowServer에 다시 물어보고, 그래도 없으면 앱 자체를
    /// 항목 하나로 세운다. macOS 앱은 창을 다 닫아도 종료되지 않는 경우가 흔한데, 그때
    /// 목록에서 통째로 사라지면 다시 불러낼 방법이 없어진다.
    ///
    /// 백그라운드에서 창을 0개로 답하는 앱(메모·카카오톡 등)이 적지 않아 WindowServer 경로를
    /// 늘 열어 둔다. 부속 창이 섞이는 문제는 `WindowServerSource` 쪽 필터가 걸러 낸다.
    /// - Parameter snapshot: 여러 앱을 훑을 때 시스템 창 목록 조회를 한 번으로 줄이기 위해
    ///   호출부가 만들어 넘긴다. 앱 하나만 다시 스캔할 때는 생략해도 된다.
    static func entries(
        for app: NSRunningApplication,
        snapshot: WindowServerSnapshot? = nil
    ) -> [WindowInfo] {
        // 단일 앱 재스캔도 이 함수를 지나므로 여기서 함께 판단한다.
        // 빈 결과를 돌려주면 이미 목록에 있던 항목이 정리되어, 메뉴바 앱으로 돌아간 뒤
        // 설정 창이 목록에 남는 일이 없다.
        guard isSwitchable(app) else { return [] }

        let accessibilityWindows = windows(of: app)
        guard accessibilityWindows.isEmpty else { return accessibilityWindows }

        let serverWindows = (snapshot ?? WindowServerSnapshot()).windows(of: app)
        guard serverWindows.isEmpty else { return serverWindows }

        guard Preferences.shared.showWindowlessApps else { return [] }
        return [applicationEntry(for: app)]
    }

    private static func applicationEntry(for app: NSRunningApplication) -> WindowInfo {
        WindowInfo(
            id: .application(app.processIdentifier),
            windowID: nil,
            handle: nil,
            ownerPID: app.processIdentifier,
            ownerName: app.localizedName ?? "",
            ownerBundleIdentifier: app.bundleIdentifier,
            title: "",
            isMinimized: false,
            frame: .zero
        )
    }

    static func windows(of app: NSRunningApplication) -> [WindowInfo] {
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeoutSeconds)

        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        guard status == .success, let elements = value as? [AXUIElement] else {
            // 창을 노출하지 않는 앱에서는 늘 실패한다. 이상 상황이 아니므로 조용히 둔다.
            Log.windows.debug(
                "\(app.localizedName ?? "?", privacy: .public): 창 조회 실패 (AXError \(status.rawValue))"
            )
            return []
        }

        let windows = elements.compactMap { makeWindowInfo(element: $0, app: app) }
        Log.windows.debug(
            """
            \(app.localizedName ?? "?", privacy: .public): \
            AX \(elements.count) → 대상 \(windows.count)
            """
        )
        return windows
    }

    static func makeWindowInfo(element: AXUIElement, app: NSRunningApplication) -> WindowInfo? {
        guard isSwitchable(element) else { return nil }

        let position: CGPoint? = AX.point(element, kAXPositionAttribute)
        let size: CGSize? = AX.size(element, kAXSizeAttribute)
        let handle = WindowHandle(element)
        let windowID = WindowIdentity.windowID(of: element)

        return WindowInfo(
            // 창 번호가 있으면 그것이 신원이다. 손잡이는 앱이 갈아 끼울 수 있어 기준이 못 된다.
            id: windowID.map(WindowInfo.Identity.window) ?? .handle(handle),
            windowID: windowID,
            handle: handle,
            ownerPID: app.processIdentifier,
            ownerName: app.localizedName ?? "",
            ownerBundleIdentifier: app.bundleIdentifier,
            title: AX.attribute(element, kAXTitleAttribute) ?? "",
            isMinimized: AX.attribute(element, kAXMinimizedAttribute) ?? false,
            frame: CGRect(origin: position ?? .zero, size: size ?? .zero)
        )
    }

    /// 전환 대상이 되는 "진짜 창"만 남긴다. 팝오버·툴팁·시트는 subrole로 걸러진다.
    private static func isSwitchable(_ element: AXUIElement) -> Bool {
        guard let subrole: String = AX.attribute(element, kAXSubroleAttribute) else {
            // subrole을 노출하지 않는 앱(일부 Electron·Java 기반)은 role로 판단한다.
            return AX.attribute(element, kAXRoleAttribute) == kAXWindowRole
        }
        // 대화상자로 보고하는 앱이 적지 않다. 이걸 빼면 그 앱 창이 통째로 사라진다.
        return subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
    }
}
