import CoreGraphics
import Testing

@testable import AltTebCore

@Suite("불완전 스캔 병합", .serialized)
struct WindowRegistryTests {
    private func window(_ id: CGWindowID, pid: pid_t = 1, title: String = "이전",
                        minimized: Bool = false, frame: CGRect = .zero) -> WindowInfo {
        WindowInfo(id: .window(id), windowID: id, handle: nil, ownerPID: pid,
            ownerName: "앱", ownerBundleIdentifier: nil, title: title,
            isMinimized: minimized, frame: frame)
    }

    @Test("불완전 스캔은 누락 창을 보존하면서 정상 창의 내용과 위치를 갱신한다")
    func preservesMissingAndUpdatesScanned() {
        let frame = CGRect(x: 20, y: 30, width: 800, height: 600)
        let result = AccessibilitySource.ScanResult(
            windows: [window(2, title: "새 제목", minimized: true, frame: frame), window(3)],
            undecidedPIDs: [1])
        let merged = WindowRegistry.mergedWindows(existing: [window(1), window(2), window(9, pid: 2)],
            result: result, scope: 1)
        #expect(merged.map(\.id) == [.window(1), .window(2), .window(9), .window(3)])
        #expect(merged[1].title == "새 제목")
        #expect(merged[1].frame == frame)
        #expect(merged[1].isMinimized)
    }

    @Test("전체 스캔에서도 판정 불가인 pid만 보존한다")
    func preservesOnlyUndecidedPIDs() {
        let result = AccessibilitySource.ScanResult.combining([
            .init(windows: [], undecidedPIDs: [1]),
            .init(windows: [window(3, pid: 2)])
        ])
        #expect(result.hasUndecided)
        let merged = WindowRegistry.mergedWindows(existing: [window(1), window(2, pid: 2)],
            result: result, scope: nil)
        #expect(merged.map(\.id) == [.window(1), .window(3)])
    }

    @Test("연속 실패도 보존하고 다음 완전한 빈 스캔이 정리한다")
    func preservesRepeatedFailureUntilCompleteScan() {
        let incomplete = AccessibilitySource.ScanResult(undecidedPIDs: [1])
        let first = WindowRegistry.mergedWindows(existing: [window(1), window(2, pid: 2)],
            result: incomplete, scope: 1)
        let second = WindowRegistry.mergedWindows(existing: first, result: incomplete, scope: 1)
        #expect(second.map(\.id) == first.map(\.id))
        let complete = WindowRegistry.mergedWindows(existing: second, result: .init(), scope: 1)
        #expect(complete.map(\.id) == [.window(2)])
    }

    @Test("판정 불가만 있는 첫 스캔은 새 창을 만들어 넣지 않는다")
    func doesNotInventUndecidedWindows() {
        let result = WindowRegistry.mergedWindows(existing: [],
            result: .init(undecidedPIDs: [1]), scope: 1)
        #expect(result.isEmpty)
    }

    @Test("폴백으로 창을 바꿔도 판정 불가 pid는 유지한다")
    func fallbackRetainsUncertainty() {
        let source = AccessibilitySource.ScanResult(undecidedPIDs: [1])
        let fallback = source.replacingWindows(with: [window(1)])
        #expect(fallback.undecidedPIDs == [1])
        #expect(fallback.windows.map(\.id) == [.window(1)])
    }
    @Test("같은 pid의 예약은 합쳐지고 재확인에서는 다시 예약하지 않는다")
    @MainActor
    func coalescesRechecksWithoutRecursion() async throws {
        let registry = WindowRegistry()
        defer { registry.stop() }
        var calls = 0
        let first = try #require(registry.scheduleRecheck(pid: 1, isRecheck: false) {
            calls += 1
            let recursive = registry.scheduleRecheck(pid: 1, isRecheck: true) { calls += 100 }
            #expect(recursive == nil)
        })
        let duplicate = registry.scheduleRecheck(pid: 1, isRecheck: false) { calls += 100 }
        #expect(duplicate == nil)
        let otherPID = try #require(registry.scheduleRecheck(pid: 2, isRecheck: false) { calls += 1 })
        await first.value
        await otherPID.value
        #expect(calls == 2)
    }

    @Test("stop은 모든 pid 예약을 취소한다")
    @MainActor
    func stopCancelsAllRechecks() async throws {
        let registry = WindowRegistry()
        var calls = 0
        let first = try #require(registry.scheduleRecheck(pid: 1, isRecheck: false) { calls += 1 })
        let second = try #require(registry.scheduleRecheck(pid: 2, isRecheck: false) { calls += 1 })
        registry.stop()
        await first.value
        await second.value
        #expect(first.isCancelled)
        #expect(second.isCancelled)
        #expect(calls == 0)
    }

}
