import AppKit
import CoreGraphics

/// WindowServer가 알고 있는 창을 읽는다.
///
/// 손접근성에 창을 전혀 노출하지 않는 앱이 있다(GitHub Desktop·Telegram·Slack — 자가 진단으로
/// 확인한 목록은 `docs/verified-system-behaviors.md`에 있다). 화면에는 멀쩡히 떠 있으므로
/// WindowServer는 알고 있고, 여기서 창 ID와 위치를 얻을 수 있다. 다만 AXUIElement가 없어
/// 개별 창을 직접 앞으로 세우지는 못한다.
///
/// **조회 한 번이 3.1ms다**(창 303개 기준, `docs/verified-system-behaviors.md`). 이름이 값싸
/// 보이는 것과 달리 화면 전체를 훑는 작업이라, 판정마다 새로 부르면 메인 스레드가 금세
/// 포화된다. 실제로 그 탓에 25ms 주기 루프가 밀려 창이 뜨는 순간을 놓쳤다. 그래서 **판정 한
/// 묶음이 이 인스턴스 하나를 나눠 쓴다.**
///
/// - Important: 수명은 **확인 한 번**이다. 더 오래 들고 있으면 낡은 화면으로 판정하게 된다.
///   창이 올라왔는지 닫혔는지는 그 순간을 봐야 알 수 있다(규칙 1).
@MainActor
final class WindowServerSnapshot {
    /// 일반 창의 레이어. 메뉴·독·상태 항목 등은 다른 레이어를 쓴다.
    ///
    /// 순수 판정들이 참조하므로 액터에 묶지 않는다.
    nonisolated static let normalWindowLayer = 0

    /// 창 목록 조회가 지금까지 몇 번 일어났는지.
    ///
    /// **계측 전용이다 — 어떤 판정에도 쓰지 않는다.** 한 회차에 목록을 몇 번이나 훑는지가
    /// 이 타입을 나눠 쓰도록 고칠지를 가른 숫자였고, 앞으로도 회귀를 잡는 데 쓴다.
    private(set) static var queryCount = 0

    /// 조회 결과. **처음 물을 때만 뜬다** — 대부분의 판정은 둘 중 하나만 쓴다.
    private var allWindows: [RawWindow]?
    private var onScreenWindows: [RawWindow]?

    init() {}

    // MARK: - 지연 조회

    /// 최소화·숨김·다른 Space의 창까지 포함한 전체 목록.
    private func all() -> [RawWindow] {
        if let allWindows { return allWindows }

        let queried = Self.query([.optionAll, .excludeDesktopElements])
        allWindows = queried
        return queried
    }

    /// 화면에 올라와 있는 창 목록. **앞에서 뒤 순서다.**
    private func onScreen() -> [RawWindow] {
        if let onScreenWindows { return onScreenWindows }

        let queried = Self.query([.optionOnScreenOnly, .excludeDesktopElements])
        onScreenWindows = queried
        return queried
    }

    /// 시스템에 묻고 값으로 옮긴다. **시스템 딕셔너리는 여기서 끝나고** 그 뒤로는 `RawWindow`만
    /// 다닌다 — 판정이 딕셔너리를 뒤지면 테스트가 시스템 없이 그 판정을 부를 수 없다.
    private static func query(_ options: CGWindowListOption) -> [RawWindow] {
        queryCount += 1
        let entries = (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]) ?? []
        return entries.compactMap(RawWindow.init(entry:))
    }

    // MARK: - 판정

    /// 그 창이 아직 **진짜 창으로** 존재하는지. **최소화하거나 숨긴 창도 존재하는 것으로 본다.**
    ///
    /// 창 하나만 물어보는 `optionIncludingWindow`는 값싸 보이지만 **화면에 떠 있는 창만 걸린다.**
    /// 그걸로 판정하면 최소화한 창이 "사라졌다"가 되어, 그 앱의 다른 창이 이미 앞에 있을 때
    /// 전환이 통째로 건너뛰어진다. 전체 목록을 훑더라도 정확한 쪽을 쓴다.
    ///
    /// 크기를 함께 보는 데도 이유가 있다. 창을 없애는 앱은 같은 번호로 30px짜리 조각을 남기는데
    /// (Finder·카카오톡), 그것까지 창으로 세면 **이미 닫힌 창이 영영 살아 있다고 나온다.**
    /// 그 탓에 닫은 창을 계속 닫으려 들었고, 전환이 끝났는데도 끝나지 않은 것으로 판정했다.
    func exists(_ windowID: CGWindowID) -> Bool {
        guard let window = all().first(where: { $0.windowID == windowID }) else { return false }
        return WindowSelection.isPresentable(frame: window.bounds)
    }

    /// 그 창의 지금 위치와 크기(좌상단 원점).
    ///
    /// 미리보기를 놓을 자리를 잡는 데 쓴다. 캡처가 실패해도 창은 화면에 떠 있으므로, 자리를
    /// 아는 데 캡처 결과에 기대면 안 된다.
    func frame(of windowID: CGWindowID) -> CGRect? {
        all().first { $0.windowID == windowID }?.bounds
    }

    /// 그 앱이 화면에 내놓은 진짜 창이 있는지.
    ///
    /// 창을 닫아 둔 앱을 고르면 앱이 새 창을 만들 때까지 시간이 걸린다. 그 창이 실제로 떴는지
    /// 알아야 전환이 끝났는지 판정할 수 있다.
    func hasPresentableWindow(ofPID pid: pid_t) -> Bool {
        presentableOnScreenWindows().contains { $0.ownerPID == pid }
    }

    /// 그 창이 지금 맨 앞에 있는지. 전환이 끝났음을 판정하는 기준이다.
    func isFrontmost(_ windowID: CGWindowID) -> Bool {
        presentableOnScreenWindows().first?.windowID == windowID
    }

    /// 화면에 떠 있는 일반 창을 **앞에서 뒤 순서로** 돌려준다.
    ///
    /// 스위처와 미리보기 패널은 일반 창보다 위 레이어에 있어 이 목록에 섞이지 않는다.
    /// 그래서 첫 항목이 곧 사용자가 보는 맨 앞 창이다.
    private func presentableOnScreenWindows() -> [RawWindow] {
        onScreen().filter(Self.isPresentableWindow)
    }

    /// 화면 목록에서 사용자가 보는 창만 남기는 기준. 순수 계산이라 테스트가 직접 부른다.
    nonisolated static func isPresentableWindow(_ window: RawWindow) -> Bool {
        window.layer == normalWindowLayer
            && WindowSelection.isPresentable(frame: CGRect(origin: .zero, size: window.bounds.size))
    }

    // MARK: - 목록 만들기

    /// 그 앱이 목록에 기여할 창. 대표 하나로 좁힌 결과다.
    func windows(of app: NSRunningApplication) -> [WindowInfo] {
        let candidates = Self.candidates(
            from: all(),
            pid: app.processIdentifier,
            ownerName: app.localizedName ?? "",
            bundleIdentifier: app.bundleIdentifier
        )
        // 후보가 없으면 화면 목록까지 뜰 이유가 없다. 창을 닫아 둔 앱에서 조회 한 번이 통째로 준다.
        guard !candidates.isEmpty else { return [] }

        return Self.pickRealWindows(from: candidates, onScreen: Set(onScreen().map(\.windowID)))
    }

    /// 원시 목록에서 그 앱의 창 후보를 고른다. **시스템에 묻지 않는 순수 계산이다.**
    ///
    /// 실제 기계에서 기록한 원시 값을 그대로 먹여 볼 수 있어야 하므로 `NSRunningApplication`을
    /// 받지 않는다 — 테스트가 만들 수 없는 타입이다(`Tests/AltTebCoreTests/RealWorld`).
    nonisolated static func candidates(
        from windows: [RawWindow],
        pid: pid_t,
        ownerName: String,
        bundleIdentifier: String?
    ) -> [WindowInfo] {
        windows
            .filter { $0.ownerPID == pid }
            .compactMap { makeWindowInfo(from: $0, ownerName: ownerName, bundleIdentifier: bundleIdentifier) }
    }

    /// 시스템에 묻지 않고 후보만 보고 고르는 순수 계산이라 액터에 묶지 않는다 — 그래야 테스트가
    /// 직접 부를 수 있다.
    nonisolated static func pickRealWindows(
        from candidates: [WindowInfo],
        onScreen: Set<CGWindowID>
    ) -> [WindowInfo] {
        WindowSelection.preferred(
            from: candidates,
            title: \.title,
            isOnScreen: { $0.windowID.map(onScreen.contains) ?? false },
            area: { $0.frame.width * $0.frame.height }
        )
    }

    /// 원시 항목 하나를 목록 후보로 옮긴다. 창이 아니라고 판정하면 nil이다.
    nonisolated static func makeWindowInfo(
        from window: RawWindow,
        ownerName: String,
        bundleIdentifier: String?
    ) -> WindowInfo? {
        guard window.layer == normalWindowLayer,
              WindowSelection.isPresentable(frame: window.bounds),
              // 완전히 투명한 창은 그림자·클릭 영역용 보조 창이다.
              window.alpha > 0
        else { return nil }

        return WindowInfo(
            // 손접근성으로 찾은 같은 창과 **같은 신원**이다. 앱이 창을 내주기 시작하면
            // 소스만 바뀔 뿐 목록에서는 이어져야 한다.
            id: .window(window.windowID),
            windowID: window.windowID,
            handle: nil,
            ownerPID: window.ownerPID,
            ownerName: ownerName,
            ownerBundleIdentifier: bundleIdentifier,
            // 창 제목은 화면 기록 권한이 있어야 채워진다. 없으면 앱 이름으로 대체된다.
            title: window.title,
            // WindowServer 목록에서 화면에 없는 창은 최소화됐거나 다른 Space에 있다.
            isMinimized: !window.isOnScreen,
            frame: window.bounds
        )
    }
}
