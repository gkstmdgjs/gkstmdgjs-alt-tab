import CoreGraphics
import Testing

@testable import AltTebCore

@Suite("SwitcherLayout")
struct SwitcherLayoutTests {
    private static let screen = CGSize(width: 1920, height: 1080)

    private func layout(
        itemCount: Int,
        style: AppearanceStyle = .thumbnails,
        size: AppearanceSize = .medium
    ) -> SwitcherLayout {
        SwitcherLayout(
            itemCount: itemCount,
            screen: Self.screen,
            style: style,
            metrics: AppearanceMetrics.metrics(style: style, size: size)
        )
    }

    @Test("모든 창을 담을 칸이 확보된다", arguments: [1, 2, 5, 12, 40])
    func providesEnoughCells(itemCount: Int) {
        let result = layout(itemCount: itemCount)
        #expect(result.columns * result.rows >= itemCount)
    }

    /// 행이 늘어날수록 셀이 작아지므로 크기 설정이 정한 상한을 지켜야 한다.
    @Test("행 수는 설정된 상한을 넘지 않는다", arguments: [AppearanceSize.small, .medium, .large])
    func respectsPreferredRowCount(size: AppearanceSize) {
        let metrics = AppearanceMetrics.metrics(style: .thumbnails, size: size)
        let result = layout(itemCount: 40, size: size)
        #expect(result.rows <= metrics.preferredRowCount)
    }

    @Test("패널은 화면 상한을 넘지 않는다", arguments: [3, 10, 30])
    func staysWithinScreenBudget(itemCount: Int) {
        let metrics = AppearanceMetrics.metrics(style: .thumbnails, size: .medium)
        let result = layout(itemCount: itemCount)

        #expect(result.panelSize.width <= Self.screen.width * metrics.maximumScreenRatio)
        #expect(result.panelSize.height <= Self.screen.height * metrics.maximumScreenRatio)
    }

    @Test("썸네일 모드는 셀 안에 썸네일 자리를 남긴다")
    func reservesThumbnailArea() {
        let result = layout(itemCount: 6)
        #expect(result.thumbnailHeight > 0)
        #expect(result.thumbnailHeight < result.cellSize.height)
    }

    @Test("제목 모드는 썸네일 자리를 두지 않는다")
    func titlesHaveNoThumbnail() {
        let result = layout(itemCount: 6, style: .titles)
        #expect(result.thumbnailHeight == 0)
    }

    /// 제목 모드는 세로 목록이라 위에서 아래로 먼저 채워야 한다.
    @Test("제목 모드는 열을 세로로 먼저 채운다")
    func titlesFillVertically() {
        let result = layout(itemCount: 3, style: .titles)
        #expect(result.columns == 1)

        let first = result.frame(at: 0)
        let second = result.frame(at: 1)
        #expect(second.origin.x == first.origin.x)
        #expect(second.origin.y > first.origin.y)
    }

    /// 썸네일 모드는 그리드라 좌에서 우로 먼저 채워야 한다.
    @Test("썸네일 모드는 행을 가로로 먼저 채운다")
    func thumbnailsFillHorizontally() {
        let result = layout(itemCount: 6)
        guard result.columns >= 2 else { return }

        let first = result.frame(at: 0)
        let second = result.frame(at: 1)
        #expect(second.origin.y == first.origin.y)
        #expect(second.origin.x > first.origin.x)
    }

    @Test("첫 셀은 패널 여백에서 시작한다")
    func firstCellStartsAtPadding() {
        let metrics = AppearanceMetrics.metrics(style: .thumbnails, size: .medium)
        let origin = layout(itemCount: 4).frame(at: 0).origin

        #expect(origin.x == metrics.panelPadding)
        #expect(origin.y == metrics.panelPadding)
    }
}
