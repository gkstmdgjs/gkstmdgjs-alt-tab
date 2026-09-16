import AppKit

/// 우리가 정한 자리에 그대로 놓이는 패널.
///
/// macOS는 창이 화면 밖으로 나가지 않도록 자리를 되밀어 넣는다. 그러면 전체 화면 창을 두를 때
/// 테두리 두께만큼 넓힌 사각형이 화면 안으로 밀려 들어와, 테두리가 창 **안쪽**에 그려진다.
/// 미리보기는 화면 가장자리를 조금 넘어가도 괜찮으므로 그 보정을 받지 않는다.
private final class UnconstrainedPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// 선택 중인 창을 그 자리에 살아 있는 모습으로 보여준다.
///
/// **실제 창은 건드리지 않는다.** 그 창을 계속 다시 찍어 원래 위치·크기로 겹쳐 놓을 뿐이다.
/// 진짜로 창을 앞으로 끌어오면 넘길 때마다 앱이 활성화되어 창 순서와 최근 사용순이 헝클어진다.
/// 겹쳐 놓으면 그런 부작용 없이 가려진 창까지 살아 있는 채로 보여줄 수 있다.
///
/// 어떤 앱이든 이 한 경로를 탄다. 보여줄 창이 없으면 아예 띄우지 않는다 — `WindowPreview`가
/// 자리를 못 구해 접는다.
@MainActor
final class PreviewPanel {
    private enum Style {
        /// 미리보기가 어느 창을 가리키는지 한눈에 보이도록 강조색 테두리를 두른다.
        static let borderWidth: CGFloat = 3
        static let cornerRadius: CGFloat = 8
        static let fadeInDuration: TimeInterval = 0.3
    }

    private let panel: UnconstrainedPanel
    /// 테두리를 그리는 바깥 뷰. 그림은 이 안에 두께만큼 들어가 앉는다.
    ///
    /// `CALayer`의 테두리는 레이어 **안쪽**으로 그려진다. 그림 뷰에 직접 두르면 그림의 가장자리를
    /// 덮어, 창 위에 겹쳤을 때 "창 안에 색이 칠해진" 것처럼 보인다. 한 겹 감싸면 테두리는
    /// 바깥에, 그림은 창과 정확히 같은 자리에 놓인다.
    private let borderView = NSView()
    private let imageView = NSImageView()

    /// 지금 보여주고 있는 항목. 같은 대상에서 선택만 오갈 때 페이드를 다시 시작하지 않기 위해 기억한다.
    private var currentIdentity: WindowInfo.Identity?
    /// 마지막으로 잡은 자리. 창을 따라가는 동안 바뀔 때만 기록을 남기려고 기억한다.
    private var lastFrame: CGRect?

    init() {
        panel = UnconstrainedPanel(
            contentRect: .zero,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none

        borderView.wantsLayer = true
        borderView.layer?.borderWidth = Style.borderWidth
        borderView.layer?.cornerRadius = Style.cornerRadius + Style.borderWidth
        borderView.autoresizesSubviews = true

        // 같은 시점의 그림과 자리일 때 축 늘림이 맞으므로, 표시·크기 추적 전에 비율을 검증한다.
        imageView.imageScaling = .scaleAxesIndependently
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = Style.cornerRadius
        imageView.layer?.masksToBounds = true
        imageView.autoresizingMask = [.width, .height]

        borderView.addSubview(imageView)
        panel.contentView = borderView
    }

    /// 보여줄 그림이 채워져 있는가. 테두리만 두르고 있는 상태와 구분한다.
    var hasImage: Bool { imageView.image != nil }

    /// 창의 지금 모습을 그 자리에 겹쳐 보여준다.
    ///
    /// - Parameters:
    ///   - image: 방금 찍은 그림.
    ///   - windowFrame: 그 창의 자리(좌상단 원점). 테두리는 이 바깥을 두른다.
    ///   - identity: 대상이 바뀌었는지 판단해 페이드를 다시 시작할지 정한다.
    ///   - switcher: 스위처 패널. 이보다 한 단계 아래에 놓아 목록을 가리지 않게 한다.
    func show(
        image: CGImage,
        windowFrame: CGRect,
        identity: WindowInfo.Identity,
        below switcher: NSWindow
    ) {
        imageView.image = NSImage(
            cgImage: image,
            size: NSSize(width: image.width, height: image.height)
        )
        place(at: Self.outerFrame(of: windowFrame))
        present(identity: identity, below: switcher)
    }

    /// 띄워 둔 미리보기를 그 창의 새 자리로 옮긴다. 창이 움직이면 테두리가 뒤따라간다.
    ///
    /// **띄우지 않은 상태에서는 아무것도 하지 않는다.** 그림 없이 테두리만 세우면, 찍을 내용이
    /// 없는 창(카카오톡·Finder를 닫은 직후)에서 **닫히기 전 자리에 테두리만 남는다.** 곧 접힐
    /// 테두리를 잠깐 보여 주는 것은 어디를 가리키는지 알려 주는 것이 아니라 거짓말이다.
    func follow(_ windowFrame: CGRect, identity: WindowInfo.Identity) {
        guard panel.isVisible, identity == currentIdentity else { return }

        let outer = Self.outerFrame(of: windowFrame)
        guard outer != lastFrame else { return }
        place(at: outer)
    }

    private func place(at outer: CGRect) {
        if outer != lastFrame {
            lastFrame = outer
            Log.switcher.debug(
                """
                미리보기 자리: \(Int(outer.origin.x), privacy: .public),\
                \(Int(outer.origin.y), privacy: .public) \
                \(Int(outer.width), privacy: .public)x\(Int(outer.height), privacy: .public)
                """
            )
        }
        panel.setFrame(outer, display: true)
        imageView.frame = borderView.bounds.insetBy(dx: Style.borderWidth, dy: Style.borderWidth)
    }

    private static func outerFrame(of windowFrame: CGRect) -> CGRect {
        let onScreen = AccessibilityGeometry.frame(from: windowFrame)
        return PreviewGeometry.borderFrame(
            around: onScreen,
            borderWidth: Style.borderWidth,
            within: screenShowing(onScreen)?.frame
        )
    }

    /// 그 창이 놓인 화면. 여러 화면에 걸쳐 있으면 가장 많이 겹치는 쪽으로 본다.
    private static func screenShowing(_ frame: CGRect) -> NSScreen? {
        NSScreen.screens.max { left, right in
            PreviewGeometry.overlap(frame, left.frame) < PreviewGeometry.overlap(frame, right.frame)
        }
    }

    /// 전환이 끝나는 중임을 알린다.
    ///
    /// 고른 창이 올라오는 동안 미리보기를 덮어 두는데, 강조 테두리가 남아 있으면 그것이
    /// 사라지는 순간이 깜빡임으로 보인다. 테두리를 지워 실제 창과 구분되지 않게 한다.
    func settle() {
        borderView.layer?.borderWidth = 0
    }

    func hide() {
        panel.orderOut(nil)
        currentIdentity = nil
        lastFrame = nil
        // 다음 미리보기까지 캡처 이미지를 붙들고 있을 이유가 없다.
        imageView.image = nil
    }

    private func present(identity: WindowInfo.Identity, below switcher: NSWindow) {
        let isDifferentTarget = identity != currentIdentity

        // CGColor는 다크/라이트 전환을 자동으로 따라오지 않아 표시할 때마다 다시 만든다.
        borderView.effectiveAppearance.performAsCurrentDrawingAppearance {
            borderView.layer?.borderColor = NSColor.controlAccentColor.cgColor
        }
        // 지난 전환에서 지워 둔 테두리를 되살린다.
        borderView.layer?.borderWidth = Style.borderWidth

        // level만으로는 다른 모니터로 선택이 옮겨갈 때 한 프레임 동안 스위처 위로 올라오는 일이 있다.
        panel.level = NSWindow.Level(rawValue: switcher.level.rawValue - 1)
        panel.order(.below, relativeTo: switcher.windowNumber)

        guard isDifferentTarget || !panel.isVisible else { return }
        currentIdentity = identity
        fadeIn()
    }

    private func fadeIn() {
        guard Preferences.shared.previewFadeInAnimation else {
            panel.alphaValue = 1
            return
        }

        panel.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Style.fadeInDuration
            panel.animator().alphaValue = 1
        }
    }
}
