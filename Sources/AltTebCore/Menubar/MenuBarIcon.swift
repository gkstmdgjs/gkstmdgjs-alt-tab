import AppKit

/// 메뉴바에 들어갈 아이콘. 앱 아이콘과 같은 "겹친 두 창" 모양이다.
///
/// 컬러 이미지를 그대로 쓰면 어두운 메뉴바에서 뭉개지므로 **템플릿 이미지**로 만든다.
/// 템플릿은 알파 채널만 보고 시스템이 색을 입히므로, 어떤 색으로 그리든 결과는 같다.
enum MenuBarIcon {
    private enum Style {
        /// 메뉴바가 허용하는 크기대의 위쪽. 높이가 18pt를 넘으면 시스템이 줄이며 선이 흐려진다.
        static let canvas = NSSize(width: 20, height: 16)
        /// 선이 캔버스 경계에 닿아 잘리는 것을 막는 사방 여백.
        static let padding: CGFloat = 1
        /// 1pt는 Retina에서 정확히 2px이라 또렷하게 떨어진다. 더 얇게 잡으면 반픽셀이 생겨 흐려진다.
        static let lineWidth: CGFloat = 1
        static let cornerRadius: CGFloat = 1.5
        /// 가로로 조금 긴 비율이라야 정사각형이 아니라 창처럼 읽힌다.
        static let windowSize = NSSize(width: 12.5, height: 10)
        /// 두 창이 어긋난 정도. 앱 아이콘처럼 오른쪽 아래로 밀려 절반 넘게 겹친다.
        /// 이 값을 키우면 창은 작아지고 겹침도 줄어든다 — 캔버스를 나눠 쓰기 때문이다.
        static let gap = NSPoint(x: 5.5, y: 4)
        /// 창 위쪽 타이틀바를 나타내는 선의 높이.
        static let titleBarHeight: CGFloat = 2.2
        /// 앞 창 둘레를 지워 뒤 창과 떨어져 보이게 하는 간격.
        static let separation: CGFloat = 0.8
    }

    static func make() -> NSImage {
        let image = NSImage(size: Style.canvas, flipped: false) { _ in
            draw()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func draw() {
        // 선은 경로를 중심으로 양쪽으로 퍼지므로 절반만큼 안쪽에서 시작한다.
        let half = Style.lineWidth / 2
        let back = NSRect(
            x: Style.padding + half,
            y: Style.padding + Style.gap.y + half,
            width: Style.windowSize.width,
            height: Style.windowSize.height
        )
        let front = NSRect(
            x: Style.padding + Style.gap.x + half,
            y: Style.padding + half,
            width: Style.windowSize.width,
            height: Style.windowSize.height
        )

        NSColor.black.setStroke()
        stroke(window: back)

        // 앞 창이 놓일 자리를 오려내 두 창이 겹쳐 보이게 한다.
        // 조금 더 넓게 지워야 뒤 창의 테두리가 앞 창에 붙지 않는다.
        NSGraphicsContext.current?.compositingOperation = .clear
        NSBezierPath(
            roundedRect: front.insetBy(dx: -Style.separation, dy: -Style.separation),
            xRadius: Style.cornerRadius + Style.separation,
            yRadius: Style.cornerRadius + Style.separation
        ).fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver

        stroke(window: front)
    }

    /// 창 하나 — 둥근 사각형과 그 위쪽을 가로지르는 타이틀바 선.
    private static func stroke(window frame: NSRect) {
        let outline = NSBezierPath(
            roundedRect: frame,
            xRadius: Style.cornerRadius,
            yRadius: Style.cornerRadius
        )
        outline.lineWidth = Style.lineWidth
        outline.stroke()

        // 타이틀바는 테두리보다 살짝 얇게 그어 위계를 만든다.
        let titleBar = NSBezierPath()
        let titleBarY = frame.maxY - Style.titleBarHeight
        titleBar.move(to: NSPoint(x: frame.minX, y: titleBarY))
        titleBar.line(to: NSPoint(x: frame.maxX, y: titleBarY))
        titleBar.lineWidth = Style.lineWidth * 0.85
        titleBar.stroke()
    }
}
