/// 창 목록 정렬. 뷰·레지스트리와 분리된 순수 함수라 단독으로 테스트할 수 있다.
///
/// 선택한 기준 **하나만** 적용한다. 최소화된 창이나 창을 못 읽은 앱을 따로 뒤로 미는 식으로
/// 손대면, 이름순을 골라도 같은 앱이 목록 여기저기에 흩어져 정렬이 깨진 것처럼 보인다.
/// 최소화된 창을 목록에서 빼고 싶으면 정렬이 아니라 필터로 거른다.
enum WindowOrdering {
    /// - Parameters:
    ///   - focusRank: 작을수록 최근에 쓴 창 (MRU 순번).
    ///   - creationRank: 클수록 최근에 생긴 창.
    static func sorted(
        _ windows: [WindowInfo],
        by order: WindowOrder,
        focusRank: (WindowInfo.Identity) -> Int,
        creationRank: (WindowInfo.Identity) -> Int
    ) -> [WindowInfo] {
        windows.sorted { lhs, rhs in
            switch order {
            case .recentlyFocused:
                return focusRank(lhs.id) < focusRank(rhs.id)
            case .recentlyCreated:
                return creationRank(lhs.id) > creationRank(rhs.id)
            case .alphabetical:
                return isAlphabeticallyBefore(lhs, rhs, focusRank: focusRank)
            }
        }
    }

    private static func isAlphabeticallyBefore(
        _ lhs: WindowInfo,
        _ rhs: WindowInfo,
        focusRank: (WindowInfo.Identity) -> Int
    ) -> Bool {
        let byApp = lhs.ownerName.localizedStandardCompare(rhs.ownerName)
        guard byApp == .orderedSame else { return byApp == .orderedAscending }

        let byTitle = lhs.displayTitle.localizedStandardCompare(rhs.displayTitle)
        guard byTitle == .orderedSame else { return byTitle == .orderedAscending }

        // 앱과 제목이 같은 창이 여럿일 수 있다. 순서가 매번 흔들리지 않도록 최근 사용순으로 고정한다.
        return focusRank(lhs.id) < focusRank(rhs.id)
    }

    /// 지금 쓰고 있는 창이 목록의 몇 번째인지.
    ///
    /// 정렬을 바꿔도 Tab 한 번은 "지금 창의 다음"으로 가야 한다. 목록 자체를 돌리면
    /// 정렬이 무의미해지므로, 목록은 그대로 두고 출발점만 여기서 찾는다.
    static func indexOfCurrentWindow(
        in windows: [WindowInfo],
        current: WindowInfo.Identity?
    ) -> Int {
        guard let current,
              let index = windows.firstIndex(where: { $0.id == current })
        else { return 0 }
        return index
    }
}
