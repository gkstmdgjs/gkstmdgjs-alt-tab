import AppKit

/// 손접근성 좌표와 AppKit 좌표 사이를 옮긴다.
///
/// 손접근성은 **주 화면 좌상단**이 원점이고 y가 아래로 증가하는 반면, AppKit은 좌하단이
/// 원점이고 y가 위로 증가한다. 창 위치를 화면에 그대로 옮겨 놓으려면 매번 뒤집어야 해서
/// 한곳에 모아 둔다.
@MainActor
enum AccessibilityGeometry {
    static func frame(from accessibilityRect: CGRect) -> CGRect {
        guard let primary = NSScreen.screens.first else { return accessibilityRect }
        return CGRect(
            x: accessibilityRect.origin.x,
            y: primary.frame.maxY - accessibilityRect.maxY,
            width: accessibilityRect.width,
            height: accessibilityRect.height
        )
    }

    static func screenContaining(_ accessibilityPoint: CGPoint) -> NSScreen? {
        let flipped = point(from: accessibilityPoint)
        return NSScreen.screens.first { $0.frame.contains(flipped) }
    }

    /// 좌상단 원점 좌표를 AppKit 좌표로 옮긴다.
    ///
    /// 손접근성뿐 아니라 `CGEvent.location`도 같은 좌상단 원점 체계를 쓴다.
    static func point(from accessibilityPoint: CGPoint) -> CGPoint {
        guard let primary = NSScreen.screens.first else { return accessibilityPoint }
        return CGPoint(
            x: accessibilityPoint.x,
            y: primary.frame.maxY - accessibilityPoint.y
        )
    }
}
