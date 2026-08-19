import AppKit

/// 창 하나를 나타내는 셀. 표시 모드에 따라 내부 배치가 달라진다.
final class WindowCellView: NSView {
    /// 선택 표시 배경의 진하기. 강조색을 그대로 깔면 썸네일이 묻힌다.
    private static let selectionFillOpacity: CGFloat = 0.22
    /// 최소화된 창은 목록에 남기되 한눈에 구분되도록 흐리게 표시한다.
    private static let minimizedOpacity: CGFloat = 0.45
    private static let thumbnailCornerRadius: CGFloat = 6
    /// 썸네일이 도착하기 전 빈 사각형이 뚫려 보이지 않도록 깔아 두는 바탕.
    private static let thumbnailPlaceholderOpacity: CGFloat = 0.12

    /// "열린 창 없음" 테두리의 선 굵기와 점선 간격.
    private static let emptyFrameLineWidth: CGFloat = 1.5
    private static let emptyFrameDashPattern: [NSNumber] = [5, 4]
    private static let emptyFrameOpacity: Float = 0.45

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let thumbnailView = NSImageView()
    private let emptyWindowFrame = CAShapeLayer()

    private var style = AppearanceStyle.thumbnails
    private var metrics = AppearanceMetrics.metrics(style: .thumbnails, size: .medium)
    private var thumbnailHeight: CGFloat = 0
    private var fallbackIcon: NSImage?
    private var trackingArea: NSTrackingArea?

    /// 마우스가 셀 위로 올라왔을 때. 선택을 이 셀로 옮긴다.
    var onHover: (() -> Void)?
    /// 셀을 클릭했을 때. 이 창으로 전환하고 스위처를 닫는다.
    var onClick: (() -> Void)?

    var isSelected = false {
        didSet { updateAppearance() }
    }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)

        wantsLayer = true

        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.cell?.usesSingleLineMode = true
        addSubview(titleLabel)

        thumbnailView.imageScaling = .scaleProportionallyUpOrDown
        thumbnailView.wantsLayer = true
        thumbnailView.layer?.cornerRadius = Self.thumbnailCornerRadius
        thumbnailView.layer?.masksToBounds = true
        addSubview(thumbnailView)

        emptyWindowFrame.fillColor = nil
        emptyWindowFrame.lineWidth = Self.emptyFrameLineWidth
        emptyWindowFrame.lineDashPattern = Self.emptyFrameDashPattern
        emptyWindowFrame.opacity = Self.emptyFrameOpacity
        emptyWindowFrame.isHidden = true
        thumbnailView.layer?.addSublayer(emptyWindowFrame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("스토리보드를 쓰지 않는다")
    }

    func configure(
        with window: WindowInfo,
        thumbnail: CGImage?,
        style: AppearanceStyle,
        metrics: AppearanceMetrics,
        thumbnailHeight: CGFloat
    ) {
        self.style = style
        self.metrics = metrics
        self.thumbnailHeight = thumbnailHeight

        // 크기는 레이아웃이 정하므로 원본을 그대로 받는다.
        fallbackIcon = AppInfo.icon(ofPID: window.ownerPID)
        iconView.image = fallbackIcon
        titleLabel.stringValue = window.displayTitle
        titleLabel.font = .systemFont(ofSize: metrics.fontSize)
        titleLabel.alignment = (style == .appIcons) ? .center : .left
        titleLabel.toolTip = "\(window.ownerName) — \(window.displayTitle)"

        layer?.cornerRadius = metrics.cellCornerRadius
        thumbnailView.isHidden = thumbnailHeight <= 0
        alphaValue = window.isMinimized ? Self.minimizedOpacity : 1

        updateEmptyWindowFrame(window.isWindowlessApp)
        updateThumbnail(thumbnail)
        updateAppearance()
        needsLayout = true
    }

    /// 썸네일은 캡처가 끝나는 대로 뒤늦게 도착한다. 그동안은 앱 아이콘이 자리를 지킨다.
    func updateThumbnail(_ image: CGImage?) {
        guard thumbnailHeight > 0 else { return }

        guard let image else {
            // 창이 없는 앱이나 캡처 전에는 앱 아이콘으로 자리를 채운다. 비워 두면 셀 높이가
            // 같은데도 어떤 칸만 텅 비어 목록이 들쭉날쭉해 보인다.
            // 앱 아이콘은 1024px까지 들어 있어 키워도 뭉개지지 않는다.
            thumbnailView.image = fallbackIcon
            return
        }

        thumbnailView.image = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
        // 진짜 모습이 도착했으면 "열린 창 없음" 표시는 걷는다.
        emptyWindowFrame.isHidden = true
    }

    /// 열린 창이 없는 앱임을 알리는 빈 창 테두리.
    ///
    /// 창이 없는 앱도 아이콘으로 자리를 채우는데, 그러면 **캡처가 아직 안 끝난 칸**과 생김새가
    /// 같아진다. 점선 테두리를 둘러 "여기는 원래 보여줄 창이 없다"는 것을 구분해 준다.
    private func updateEmptyWindowFrame(_ isWindowless: Bool) {
        emptyWindowFrame.isHidden = !isWindowless || thumbnailHeight <= 0
        guard !emptyWindowFrame.isHidden else { return }

        // CGColor는 다크/라이트 전환을 자동으로 따라오지 않아 표시할 때마다 다시 만든다.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            emptyWindowFrame.strokeColor = NSColor.labelColor.cgColor
        }
        needsLayout = true
    }

    // MARK: - 배치

    override func layout() {
        super.layout()

        switch style {
        case .appIcons:
            layoutStacked()
        case .thumbnails, .titles:
            layoutSideBySide()
        }
        layoutEmptyWindowFrame()
    }

    /// 점선 테두리는 CALayer라 자동 배치를 따르지 않는다. 썸네일 자리를 따라 직접 그린다.
    private func layoutEmptyWindowFrame() {
        guard !emptyWindowFrame.isHidden else { return }

        let inset = Self.emptyFrameLineWidth / 2
        let area = CGRect(origin: .zero, size: thumbnailView.bounds.size).insetBy(dx: inset, dy: inset)
        guard area.width > 0, area.height > 0 else { return }

        // 레이어 애니메이션이 기본으로 붙어 선택을 옮길 때마다 테두리가 흐물거린다.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emptyWindowFrame.frame = thumbnailView.bounds
        emptyWindowFrame.path = CGPath(
            roundedRect: area,
            cornerWidth: Self.thumbnailCornerRadius,
            cornerHeight: Self.thumbnailCornerRadius,
            transform: nil
        )
        CATransaction.commit()
    }

    /// 아이콘과 제목이 가로로 놓이고, 썸네일 모드면 그 아래에 미리보기가 붙는다.
    private func layoutSideBySide() {
        let padding = metrics.cellPadding
        let headerHeight = max(metrics.iconSize, metrics.fontSize * 1.4)

        iconView.frame = CGRect(
            x: padding,
            y: padding + (headerHeight - metrics.iconSize) / 2,
            width: metrics.iconSize,
            height: metrics.iconSize
        )

        let titleX = iconView.frame.maxX + metrics.iconTitleGap
        let titleHeight = titleLabel.intrinsicContentSize.height
        titleLabel.frame = CGRect(
            x: titleX,
            y: padding + (headerHeight - titleHeight) / 2,
            width: max(0, bounds.width - titleX - padding),
            height: titleHeight
        )

        guard thumbnailHeight > 0 else { return }
        thumbnailView.frame = CGRect(
            x: padding,
            y: padding + headerHeight + metrics.iconTitleGap,
            width: max(0, bounds.width - padding * 2),
            height: thumbnailHeight
        )
    }

    /// 큰 아이콘이 위, 제목이 아래 중앙에 놓인다.
    private func layoutStacked() {
        let padding = metrics.cellPadding

        iconView.frame = CGRect(
            x: (bounds.width - metrics.iconSize) / 2,
            y: padding,
            width: metrics.iconSize,
            height: metrics.iconSize
        )

        let titleHeight = titleLabel.intrinsicContentSize.height
        titleLabel.frame = CGRect(
            x: padding,
            y: iconView.frame.maxY + metrics.iconTitleGap,
            width: max(0, bounds.width - padding * 2),
            height: titleHeight
        )
    }

    // MARK: - 마우스

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        // 오버레이는 비활성 앱 위에 떠 있으므로 activeAlways라야 호버가 잡힌다.
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self
        )
        addTrackingArea(area)
        trackingArea = area
    }

    /// 스위처는 키 윈도우가 아니다. 이걸 켜지 않으면 첫 클릭이 창 활성화에만 쓰이고
    /// 뷰까지 내려오지 않아 한 번 더 눌러야 선택된다.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseEntered(with event: NSEvent) {
        onHover?()
    }

    override func mouseUp(with event: NSEvent) {
        onClick?()
    }

    // MARK: - 외형

    /// 다크/라이트 전환 시 CGColor는 자동으로 따라오지 않으므로 다시 만들어야 한다.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    private func updateAppearance() {
        // CGColor 변환은 현재 appearance를 따르므로 이 뷰 기준으로 해석되게 감싼다.
        effectiveAppearance.performAsCurrentDrawingAppearance { [self] in
            thumbnailView.layer?.backgroundColor = NSColor.labelColor
                .withAlphaComponent(Self.thumbnailPlaceholderOpacity).cgColor

            guard isSelected else {
                layer?.backgroundColor = NSColor.clear.cgColor
                layer?.borderWidth = 0
                titleLabel.textColor = .secondaryLabelColor
                titleLabel.font = .systemFont(ofSize: metrics.fontSize)
                return
            }

            let highlight = NSColor.controlAccentColor
            if style == .titles {
                // 목록에서는 행 전체를 채우는 편이 어느 줄인지 훨씬 빨리 읽힌다.
                layer?.backgroundColor = highlight.cgColor
                layer?.borderWidth = 0
                titleLabel.textColor = .white
            } else {
                layer?.backgroundColor = highlight
                    .withAlphaComponent(Self.selectionFillOpacity).cgColor
                layer?.borderColor = highlight.cgColor
                layer?.borderWidth = metrics.selectionBorderWidth
                titleLabel.textColor = .labelColor
            }
            titleLabel.font = .systemFont(ofSize: metrics.fontSize, weight: .semibold)
        }
    }
}
