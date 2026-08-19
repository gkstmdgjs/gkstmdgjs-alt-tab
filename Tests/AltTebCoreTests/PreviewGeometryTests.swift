import CoreGraphics
import Testing

@testable import AltTebCore

/// 테두리가 창 안쪽에 그려지거나 화면 밖으로 나가는 것은 눈으로 보기 전엔 알 수 없다.
/// 실제로 두 경우 다 겪었으므로 경계를 못 박아 둔다.
@Suite("미리보기 테두리 자리")
struct PreviewGeometryTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let borderWidth: CGFloat = 3

    private func borderFrame(around window: CGRect, within screenFrame: CGRect? = nil) -> CGRect {
        PreviewGeometry.borderFrame(
            around: window,
            borderWidth: borderWidth,
            within: screenFrame ?? screen
        )
    }

    @Test("화면 안쪽 창은 테두리 두께만큼 바깥으로 넓힌다")
    func windowInsideScreenGetsOuterBorder() {
        let window = CGRect(x: 200, y: 150, width: 800, height: 600)
        let result = borderFrame(around: window)

        #expect(result == CGRect(x: 197, y: 147, width: 806, height: 606))
    }

    @Test("전체 화면 창은 화면을 넘지 않는다 — 넘으면 테두리가 안 보인다")
    func fullScreenWindowStaysWithinScreen() {
        let result = borderFrame(around: screen)

        #expect(result == screen)
    }

    @Test("한 변만 화면 끝에 닿으면 그 변만 들이고 나머지는 넓힌다")
    func onlyTouchingEdgeIsPulledIn() {
        // 왼쪽 끝에 붙은 창.
        let window = CGRect(x: 0, y: 150, width: 800, height: 600)
        let result = borderFrame(around: window)

        #expect(result.minX == 0)
        #expect(result.minY == 147)
        #expect(result.maxX == 803)
        #expect(result.maxY == 753)
    }

    @Test("원점이 음수인 화면에서도 그 화면 기준으로 다듬는다")
    func negativeOriginScreenIsRespected() {
        let left = CGRect(x: -1470, y: 311, width: 1470, height: 956)
        let result = borderFrame(around: left, within: left)

        #expect(result == left)
    }

    @Test("화면을 모르면 다듬지 않고 그대로 넓힌다")
    func withoutScreenTheFrameIsOnlyExpanded() {
        let window = CGRect(x: 0, y: 0, width: 100, height: 100)
        let result = PreviewGeometry.borderFrame(
            around: window,
            borderWidth: borderWidth,
            within: nil
        )

        #expect(result == CGRect(x: -3, y: -3, width: 106, height: 106))
    }

    @Test("겹치는 넓이로 창이 놓인 화면을 고를 수 있다")
    func overlapMeasuresSharedArea() {
        let window = CGRect(x: -100, y: 0, width: 200, height: 100)
        let other = CGRect(x: -1000, y: 0, width: 1000, height: 1000)

        // 창의 왼쪽 절반(100×100)만 겹친다.
        #expect(PreviewGeometry.overlap(window, other) == 10000)
        #expect(PreviewGeometry.overlap(window, CGRect(x: 500, y: 0, width: 10, height: 10)) == 0)
    }
}
