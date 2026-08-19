import AppKit

/// 오버레이 패널의 표시·갱신·숨김을 담당한다. 상태 전이는 SwitcherController가 맡는다.
@MainActor
final class SwitcherPresenter {
    private let panel = SwitcherPanel()
    private let contentView = SwitcherContentView()
    private let blurView = NSVisualEffectView()
    private let thumbnails = ThumbnailStore()
    private let preview: WindowPreview

    /// 지금 띄워 둔 목록과 선택 위치. 뒤늦게 도착한 캡처를 어디에 반영할지 판단하는 데 쓴다.
    private var presentedWindows: [WindowInfo] = []
    private var selectedIndex = 0

    /// 회차를 열 때의 창 목록 조회 수와 시각.
    ///
    /// 한 회차가 시스템을 얼마나 훑는지 재는 계측용이다. 코드를 읽어 세는 것과 실제로 도는
    /// 횟수는 다르다 — 자리 맞추기·다시 찍기·활성화 확인이 서로 겹쳐 돌기 때문이다.
    private var sessionStart: (queries: Int, at: TimeInterval)?

    /// 마우스가 셀 위로 올라왔을 때 전달되는 인덱스.
    var onHoverIndex: ((Int) -> Void)? {
        get { contentView.onHoverIndex }
        set { contentView.onHoverIndex = newValue }
    }

    /// 셀을 클릭했을 때 전달되는 인덱스.
    var onClickIndex: ((Int) -> Void)? {
        get { contentView.onClickIndex }
        set { contentView.onClickIndex = newValue }
    }

    init() {
        preview = WindowPreview(thumbnails: thumbnails)

        blurView.material = .hudWindow
        blurView.blendingMode = .behindWindow
        blurView.state = .active
        blurView.wantsLayer = true
        blurView.layer?.masksToBounds = true

        blurView.addSubview(contentView)
        panel.contentView = blurView
    }

    func show(windows: [WindowInfo], selectedIndex: Int) {
        guard !windows.isEmpty, let screen = targetScreen(for: windows) else { return }
        sessionStart = (WindowServerSnapshot.queryCount, ProcessInfo.processInfo.systemUptime)
        // 지난번에 붙들어 둔 미리보기가 남아 있으면 새 선택을 덮는다.
        preview.restart()

        presentedWindows = windows
        self.selectedIndex = selectedIndex

        let preferences = Preferences.shared
        let style = preferences.appearanceStyle
        let metrics = AppearanceMetrics.metrics(style: style, size: preferences.appearanceSize)
        let layout = SwitcherLayout(
            itemCount: windows.count,
            screen: screen.frame.size,
            style: style,
            metrics: metrics
        )

        // 패널에 appearance를 걸면 셀의 labelColor·재질이 모두 그 테마로 해석된다.
        panel.appearance = preferences.appearanceTheme.nsAppearance
        blurView.layer?.cornerRadius = metrics.panelCornerRadius
        panel.setFrame(Self.centeredFrame(size: layout.panelSize, in: screen), display: false)
        contentView.frame = CGRect(origin: .zero, size: layout.panelSize)
        contentView.present(
            windows: windows,
            selectedIndex: selectedIndex,
            layout: layout,
            style: style,
            metrics: metrics,
            thumbnail: { [thumbnails] in thumbnails.cached(for: $0)?.image }
        )

        // orderFront가 아니라 orderFrontRegardless여야 우리 앱이 비활성 상태에서도 뜬다.
        panel.orderFrontRegardless()

        // 셀 썸네일뿐 아니라 미리보기도 같은 캡처를 쓴다.
        if style.needsScreenRecording || preferences.previewSelectedWindow {
            loadThumbnails(for: windows, startingAt: selectedIndex)
        }
        refreshPreview()
    }

    func updateSelection(_ index: Int) {
        selectedIndex = index
        contentView.updateSelection(index)
        refreshPreview()
    }

    /// 화면 좌표(좌상단 원점)가 오버레이 위인지. 바깥 클릭을 가려내는 데 쓴다.
    func containsDisplayPoint(_ point: CGPoint) -> Bool {
        guard panel.isVisible else { return false }
        return panel.frame.contains(AccessibilityGeometry.point(from: point))
    }

    /// 오버레이를 닫는다.
    ///
    /// - Parameter window: 지금 활성화하는 창. 미리보기가 그 창이 실제로 나타날 때까지 자리를
    ///   덮고 있어야 전환이 이어져 보인다. 뒷정리는 `WindowPreview.finish`가 맡는다.
    func hide(revealing window: WindowInfo? = nil) {
        thumbnails.cancelLoading()
        preview.finish(revealing: window)
        panel.orderOut(nil)
        logSessionCost(itemCount: presentedWindows.count)
        presentedWindows = []
    }

    /// 이번 회차가 시스템 창 목록을 몇 번 훑었는지 남긴다.
    ///
    /// 한 항목에 머물다 고른 회차와 여러 항목을 빠르게 스친 회차의 값 차이가, 조회를 줄이는
    /// 일이 얼마나 급한지를 말해 준다.
    private func logSessionCost(itemCount: Int) {
        guard let sessionStart else { return }
        self.sessionStart = nil

        let queries = WindowServerSnapshot.queryCount - sessionStart.queries
        let elapsed = (ProcessInfo.processInfo.systemUptime - sessionStart.at) * 1000
        Log.switcher.debug(
            """
            회차 끝 — 창 목록 조회 \(queries, privacy: .public)회, \
            \(String(format: "%.0f", elapsed), privacy: .public)ms, 항목 \(itemCount, privacy: .public)개
            """
        )
    }

    /// 선택이 바뀔 때마다 미리보기에 지금 고른 창을 알린다.
    private func refreshPreview() {
        preview.update(to: presentedWindows[safe: selectedIndex], below: panel)
    }

    // MARK: - 썸네일

    /// 사용자가 먼저 보는 셀이 먼저 채워지도록 선택 항목부터 순환하며 캡처한다.
    private func loadThumbnails(for windows: [WindowInfo], startingAt selectedIndex: Int) {
        let ordered = (0..<windows.count).map { offset in
            windows[(selectedIndex + offset) % windows.count]
        }
        thumbnails.load(windows: ordered) { [weak self] window in
            guard let self else { return }
            contentView.updateThumbnail(for: window.id, image: thumbnails.cached(for: window)?.image)

            // 선택 중인 창의 캡처가 뒤늦게 도착했다면 미리보기도 그때 채운다.
            if presentedWindows[safe: self.selectedIndex]?.id == window.id {
                refreshPreview()
            }
        }
    }

    // MARK: - 표시 위치

    private func targetScreen(for windows: [WindowInfo]) -> NSScreen? {
        switch Preferences.shared.showOnScreen {
        case .cursor:
            return NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
                ?? NSScreen.main
        case .activeWindow:
            guard let origin = windows.first?.frame.origin else { return NSScreen.main }
            return AccessibilityGeometry.screenContaining(origin) ?? NSScreen.main
        }
    }

    private static func centeredFrame(size: CGSize, in screen: NSScreen) -> CGRect {
        CGRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }
}
