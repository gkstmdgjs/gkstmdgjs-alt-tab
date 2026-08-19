/// MRU(최근 사용순) 정렬을 보존하며 스캔 결과를 반영하는 순수 함수.
///
/// 창 목록은 주기적으로 다시 스캔되지만 스캔 결과에는 "얼마나 최근에 썼는가"가 담겨 있지 않다.
/// 그래서 기존 순서를 뼈대로 삼고 스캔 결과로 내용만 갱신한다.
enum MRUMerge {
    /// - Parameters:
    ///   - existing: 현재 MRU 순 목록
    ///   - scanned: 새로 스캔한 목록 (순서에 의미 없음)
    ///   - inScope: 이번 스캔이 다룬 범위. 범위 밖의 기존 항목은 스캔에 없더라도 보존한다.
    ///     (앱 하나만 다시 스캔했을 때 다른 앱의 창이 통째로 사라지는 것을 막는다.)
    static func apply<Item, ID: Hashable>(
        existing: [Item],
        scanned: [Item],
        identifiedBy id: (Item) -> ID,
        inScope: (Item) -> Bool
    ) -> [Item] {
        let scannedByID = Dictionary(
            scanned.map { (id($0), $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var result: [Item] = []
        var seen: Set<ID> = []

        for item in existing {
            let itemID = id(item)
            guard inScope(item) else {
                result.append(item)
                seen.insert(itemID)
                continue
            }
            // 스캔 범위 안인데 결과에 없다면 닫힌 창이다.
            guard let updated = scannedByID[itemID] else { continue }
            result.append(updated)
            seen.insert(itemID)
        }

        // 새로 발견된 창은 끝에 붙인다. 아직 쓰인 적이 없으니 MRU 상 가장 오래된 자리다.
        // 스캔 결과 자체에 같은 창이 두 번 들어 있어도 목록에는 한 번만 실린다.
        for item in scanned where !seen.contains(id(item)) {
            result.append(item)
            seen.insert(id(item))
        }
        return result
    }
}
