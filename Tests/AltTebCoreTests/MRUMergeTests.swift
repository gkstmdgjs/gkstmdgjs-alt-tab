import Testing

@testable import AltTebCore

@Suite("MRUMerge")
struct MRUMergeTests {
    private struct Window: Equatable {
        let id: Int
        let pid: Int
        var title: String = ""
    }

    private func merge(
        existing: [Window],
        scanned: [Window],
        scopePID: Int? = nil
    ) -> [Window] {
        MRUMerge.apply(
            existing: existing,
            scanned: scanned,
            identifiedBy: { $0.id },
            inScope: { scopePID == nil || $0.pid == scopePID }
        )
    }

    @Test("스캔 순서가 아니라 기존 MRU 순서를 따른다")
    func preservesExistingOrder() {
        let result = merge(
            existing: [Window(id: 3, pid: 1), Window(id: 1, pid: 1), Window(id: 2, pid: 1)],
            scanned: [Window(id: 1, pid: 1), Window(id: 2, pid: 1), Window(id: 3, pid: 1)]
        )
        #expect(result.map(\.id) == [3, 1, 2])
    }

    @Test("스캔에서 사라진 창은 제거된다")
    func dropsClosedWindows() {
        let result = merge(
            existing: [Window(id: 1, pid: 1), Window(id: 2, pid: 1)],
            scanned: [Window(id: 1, pid: 1)]
        )
        #expect(result.map(\.id) == [1])
    }

    /// 새 창을 앞에 넣으면 Option+Tab 한 번이 방금 열린 창으로 가버려 MRU가 깨진다.
    @Test("새로 발견된 창은 목록 끝에 붙는다")
    func appendsNewWindowsAtEnd() {
        let result = merge(
            existing: [Window(id: 1, pid: 1)],
            scanned: [Window(id: 2, pid: 1), Window(id: 1, pid: 1)]
        )
        #expect(result.map(\.id) == [1, 2])
    }

    @Test("스캔 범위 밖 앱의 창은 스캔에 없어도 남는다")
    func keepsWindowsOutsideScope() {
        let result = merge(
            existing: [Window(id: 1, pid: 1), Window(id: 2, pid: 2), Window(id: 3, pid: 1)],
            scanned: [Window(id: 1, pid: 1)],
            scopePID: 1
        )
        #expect(result.map(\.id) == [1, 2])
    }

    @Test("스캔 결과로 창 정보가 갱신된다")
    func refreshesContent() {
        let result = merge(
            existing: [Window(id: 1, pid: 1, title: "이전 제목")],
            scanned: [Window(id: 1, pid: 1, title: "새 제목")]
        )
        #expect(result.first?.title == "새 제목")
    }

    @Test("빈 목록에서 시작하면 스캔 결과를 그대로 받는다")
    func acceptsInitialScan() {
        let result = merge(
            existing: [],
            scanned: [Window(id: 1, pid: 1), Window(id: 2, pid: 2)]
        )
        #expect(result.map(\.id) == [1, 2])
    }

    /// 두 소스(손접근성·WindowServer)가 같은 창을 함께 보고할 수 있다.
    @Test("스캔 결과에 중복이 있어도 한 번만 실린다")
    func deduplicatesScannedItems() {
        let result = merge(
            existing: [],
            scanned: [Window(id: 1, pid: 1), Window(id: 1, pid: 1), Window(id: 2, pid: 1)]
        )
        #expect(result.map(\.id) == [1, 2])
    }

    /// 창을 닫으면 스캔이 비어 온다. 이때 목록에서 빠지지 않으면 다시 열 때 중복으로 쌓인다.
    @Test("빈 스캔은 범위 안의 창을 모두 걷어낸다")
    func emptyScanClearsScope() {
        let result = merge(
            existing: [Window(id: 1, pid: 1), Window(id: 2, pid: 2)],
            scanned: [],
            scopePID: 1
        )
        #expect(result.map(\.id) == [2])
    }
}
