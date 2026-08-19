import CoreGraphics

/// 스위처 외형 수치.
struct AppearanceMetrics {
    let iconSize: CGFloat
    let fontSize: CGFloat
    let cellCornerRadius: CGFloat
    let cellPadding: CGFloat
    let cellSpacing: CGFloat
    let iconTitleGap: CGFloat
    let panelPadding: CGFloat
    let panelCornerRadius: CGFloat
    let selectionBorderWidth: CGFloat
    /// 썸네일 모드에서 목표로 하는 행 수. 창이 많으면 셀을 줄여 이 안에 맞춘다.
    let preferredRowCount: Int
    /// 패널이 화면에서 차지할 수 있는 최대 비율.
    let maximumScreenRatio: CGFloat

    static func metrics(style: AppearanceStyle, size: AppearanceSize) -> AppearanceMetrics {
        switch style {
        case .thumbnails: thumbnails(size: size)
        case .appIcons: appIcons(size: size)
        case .titles: titles(size: size)
        }
    }

    private static func thumbnails(size: AppearanceSize) -> AppearanceMetrics {
        let iconSize: CGFloat
        let rowCount: Int
        switch size {
        case .small: (iconSize, rowCount) = (16, 5)
        case .medium: (iconSize, rowCount) = (20, 4)
        case .large: (iconSize, rowCount) = (24, 3)
        }

        return AppearanceMetrics(
            iconSize: iconSize,
            fontSize: fontSize(for: size),
            cellCornerRadius: 12,
            cellPadding: 8,
            // 셀 사이가 붙어 있으면 경계가 모호해 어느 것이 선택됐는지 읽기 어렵다.
            cellSpacing: 10,
            iconTitleGap: 7,
            panelPadding: 18,
            panelCornerRadius: 20,
            selectionBorderWidth: 2,
            preferredRowCount: rowCount,
            maximumScreenRatio: 0.8
        )
    }

    private static func appIcons(size: AppearanceSize) -> AppearanceMetrics {
        let iconSize: CGFloat
        switch size {
        case .small: iconSize = 64
        case .medium: iconSize = 96
        case .large: iconSize = 128
        }

        return AppearanceMetrics(
            iconSize: iconSize,
            fontSize: fontSize(for: size),
            cellCornerRadius: 14,
            cellPadding: 12,
            cellSpacing: 6,
            iconTitleGap: 8,
            panelPadding: 16,
            panelCornerRadius: 22,
            selectionBorderWidth: 2,
            // 한 줄 배치가 기본이고, 화면을 넘칠 때만 행이 늘어난다.
            preferredRowCount: 1,
            maximumScreenRatio: 0.9
        )
    }

    private static func titles(size: AppearanceSize) -> AppearanceMetrics {
        // 목록 모드는 셀 안에 썸네일이 없어 아이콘과 글자가 곧 정보의 전부다.
        // 다른 모드와 같은 크기를 쓰면 넓은 행 안에서 내용이 왜소해 보인다.
        let iconSize: CGFloat
        let titleFontSize: CGFloat
        switch size {
        case .small: (iconSize, titleFontSize) = (22, 13)
        case .medium: (iconSize, titleFontSize) = (28, 15)
        case .large: (iconSize, titleFontSize) = (34, 17)
        }

        return AppearanceMetrics(
            iconSize: iconSize,
            fontSize: titleFontSize,
            cellCornerRadius: 8,
            cellPadding: 5,
            // 목록은 행이 촘촘해야 훑기 좋다.
            cellSpacing: 1,
            iconTitleGap: 10,
            panelPadding: 12,
            panelCornerRadius: 16,
            selectionBorderWidth: 0,
            // 제목 모드는 세로 목록이라 행 수를 미리 정하지 않는다.
            preferredRowCount: 0,
            maximumScreenRatio: 0.8
        )
    }

    private static func fontSize(for size: AppearanceSize) -> CGFloat {
        switch size {
        case .small: 12
        case .medium: 13
        case .large: 15
        }
    }
}
