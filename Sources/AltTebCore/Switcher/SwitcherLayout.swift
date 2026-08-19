import CoreGraphics
import Foundation

/// 셀들의 그리드 배치를 계산한다. 뷰와 분리된 순수 계산이라 단독으로 테스트할 수 있다.
///
/// 좌표는 **좌상단 원점** 기준이다. 콘텐츠 뷰가 isFlipped를 켜서 AppKit 기본 좌표계를 뒤집는다.
struct SwitcherLayout {
    /// 셀을 채우는 방향. 썸네일은 행 우선(가로), 제목 목록은 열 우선(세로)으로 흐른다.
    enum FillDirection {
        case horizontal
        case vertical
    }

    /// 제목 모드의 셀 폭. 창 제목은 대체로 길어서 좁으면 앞부분만 보이고 잘린다.
    private static let titleCellWidth: CGFloat = 680
    /// 앱 아이콘 모드에서 제목이 최소한 읽힐 만큼은 확보하는 폭.
    private static let minimumIconCellWidth: CGFloat = 132

    let columns: Int
    let rows: Int
    let cellSize: CGSize
    let panelSize: CGSize
    /// 셀 안에서 썸네일이 차지하는 높이. 제목 모드에서는 0이다.
    let thumbnailHeight: CGFloat

    private let metrics: AppearanceMetrics
    private let fill: FillDirection

    init(itemCount: Int, screen: CGSize, style: AppearanceStyle, metrics: AppearanceMetrics) {
        self.metrics = metrics
        fill = (style == .titles) ? .vertical : .horizontal

        let count = max(itemCount, 1)
        let available = CGSize(
            width: screen.width * metrics.maximumScreenRatio - metrics.panelPadding * 2,
            height: screen.height * metrics.maximumScreenRatio - metrics.panelPadding * 2
        )

        let solution: Solution = switch style {
        case .thumbnails:
            Self.fitThumbnails(count: count, available: available, screen: screen, metrics: metrics)
        case .appIcons:
            Self.fitAppIcons(count: count, available: available, metrics: metrics)
        case .titles:
            Self.fitTitles(count: count, available: available, metrics: metrics)
        }

        columns = solution.columns
        rows = solution.rows
        cellSize = solution.cellSize
        thumbnailHeight = solution.thumbnailHeight

        panelSize = CGSize(
            width: Self.extent(count: columns, length: cellSize.width, metrics: metrics),
            height: Self.extent(count: rows, length: cellSize.height, metrics: metrics)
        )
    }

    func frame(at index: Int) -> CGRect {
        let column: Int
        let row: Int
        switch fill {
        case .horizontal:
            column = index % columns
            row = index / columns
        case .vertical:
            column = index / rows
            row = index % rows
        }

        return CGRect(
            x: metrics.panelPadding + CGFloat(column) * (cellSize.width + metrics.cellSpacing),
            y: metrics.panelPadding + CGFloat(row) * (cellSize.height + metrics.cellSpacing),
            width: cellSize.width,
            height: cellSize.height
        )
    }

    // MARK: - 배치 탐색

    private struct Solution {
        let columns: Int
        let rows: Int
        let cellSize: CGSize
        let thumbnailHeight: CGFloat
    }

    /// 셀에서 썸네일을 뺀 고정 높이 — 여백 + 헤더(아이콘·제목) + 간격.
    private static func headerExtent(_ metrics: AppearanceMetrics) -> CGFloat {
        let headerHeight = max(metrics.iconSize, metrics.fontSize * 1.4)
        return metrics.cellPadding * 2 + headerHeight + metrics.iconTitleGap
    }

    /// 행 수를 1부터 늘려가며 화면에 들어가는 첫 조합을 찾는다.
    /// 행이 적을수록 셀이 커지므로 첫 성공이 곧 가장 큰 배치다.
    private static func fitThumbnails(
        count: Int,
        available: CGSize,
        screen: CGSize,
        metrics: AppearanceMetrics
    ) -> Solution {
        // 창은 대체로 화면과 비슷한 비율이라 썸네일 영역도 화면 비율을 따른다.
        let aspect = screen.height > 0 ? screen.width / screen.height : 16.0 / 10.0
        let fixedHeight = headerExtent(metrics)
        let maxRows = max(metrics.preferredRowCount, 1)

        for rows in 1...maxRows {
            let columns = Int(ceil(Double(count) / Double(rows)))
            let cellHeight = (available.height - metrics.cellSpacing * CGFloat(rows - 1)) / CGFloat(rows)
            let thumbnailHeight = cellHeight - fixedHeight
            guard thumbnailHeight > 0 else { continue }

            let cellWidth = thumbnailHeight * aspect + metrics.cellPadding * 2
            let totalWidth = CGFloat(columns) * cellWidth + metrics.cellSpacing * CGFloat(columns - 1)
            guard totalWidth <= available.width else { continue }

            return Solution(
                columns: columns,
                rows: rows,
                cellSize: CGSize(width: cellWidth, height: cellHeight),
                thumbnailHeight: thumbnailHeight
            )
        }

        // 목표 행 수로도 안 들어가면 폭을 기준으로 셀을 줄인다.
        let rows = maxRows
        let columns = Int(ceil(Double(count) / Double(rows)))
        let cellWidth = (available.width - metrics.cellSpacing * CGFloat(columns - 1)) / CGFloat(columns)
        let thumbnailHeight = max(1, (cellWidth - metrics.cellPadding * 2) / aspect)

        return Solution(
            columns: columns,
            rows: rows,
            cellSize: CGSize(width: cellWidth, height: fixedHeight + thumbnailHeight),
            thumbnailHeight: thumbnailHeight
        )
    }

    /// 큰 아이콘을 한 줄로 늘어놓는다. 화면 폭을 넘칠 때만 행이 늘어난다.
    private static func fitAppIcons(
        count: Int,
        available: CGSize,
        metrics: AppearanceMetrics
    ) -> Solution {
        // 아이콘 폭에만 맞추면 제목이 두어 글자 만에 잘린다.
        let cellWidth = max(metrics.iconSize + metrics.cellPadding * 2, minimumIconCellWidth)
        let cellHeight = metrics.iconSize + metrics.iconTitleGap
            + metrics.fontSize * 1.4 + metrics.cellPadding * 2

        let stride = cellWidth + metrics.cellSpacing
        let fittingColumns = max(1, Int((available.width + metrics.cellSpacing) / stride))
        let columns = min(count, fittingColumns)
        let rows = Int(ceil(Double(count) / Double(columns)))

        return Solution(
            columns: columns,
            rows: rows,
            cellSize: CGSize(width: cellWidth, height: cellHeight),
            thumbnailHeight: 0
        )
    }

    /// 세로 목록. 화면 높이가 허용하는 만큼 한 열에 담고 넘치면 열을 추가한다.
    private static func fitTitles(
        count: Int,
        available: CGSize,
        metrics: AppearanceMetrics
    ) -> Solution {
        let cellHeight = max(metrics.iconSize, metrics.fontSize * 1.4) + metrics.cellPadding * 2
        let stride = cellHeight + metrics.cellSpacing
        let fittingRows = max(1, Int((available.height + metrics.cellSpacing) / stride))

        let rows = min(count, fittingRows)
        let columns = Int(ceil(Double(count) / Double(rows)))

        return Solution(
            columns: columns,
            rows: rows,
            // 화면이 좁으면 고정 폭이 밖으로 삐져나가므로 사용 가능한 폭 안으로 접는다.
            cellSize: CGSize(width: min(titleCellWidth, available.width), height: cellHeight),
            thumbnailHeight: 0
        )
    }

    private static func extent(count: Int, length: CGFloat, metrics: AppearanceMetrics) -> CGFloat {
        CGFloat(count) * length + CGFloat(count - 1) * metrics.cellSpacing + metrics.panelPadding * 2
    }
}
