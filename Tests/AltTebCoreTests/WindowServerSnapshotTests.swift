import CoreGraphics
import Testing

@testable import AltTebCore

/// 레이어 0에는 진짜 창과 부속 창(팝오버·툴바·그림자)이 섞여 들어온다.
/// 그중 사용자에게 보이는 창만 골라내는 규칙을 고정한다.
@Suite("WindowServerSnapshot 필터")
struct WindowServerSnapshotTests {
    private func window(
        id: CGWindowID,
        title: String = "",
        size: CGSize = CGSize(width: 400, height: 300)
    ) -> WindowInfo {
        WindowInfo(
            id: .window(id),
            windowID: id,
            handle: nil,
            ownerPID: 1,
            ownerName: "테스트",
            ownerBundleIdentifier: nil,
            title: title,
            isMinimized: false,
            frame: CGRect(origin: .zero, size: size)
        )
    }

    private func pick(_ windows: [WindowInfo], onScreen: Set<CGWindowID> = []) -> [CGWindowID] {
        WindowServerSnapshot.pickRealWindows(from: windows, onScreen: onScreen)
            .compactMap(\.windowID)
    }

    @Test("제목이 있는 창이 하나라도 있으면 제목 없는 창은 걸러진다")
    func prefersTitledWindows() {
        let result = pick([
            window(id: 1),
            window(id: 2, title: "진짜 창"),
        ])
        #expect(result == [2])
    }

    /// 메모의 빠른 메모처럼 제목이 붙은 보조 창을 쓰는 앱이 있다.
    @Test("제목이 여럿이면 화면에 떠 있는 창만 남는다")
    func prefersOnScreenWindows() {
        let result = pick(
            [
                window(id: 1, title: "숨은 보조 창"),
                window(id: 2, title: "보이는 창"),
            ],
            onScreen: [2]
        )
        #expect(result == [2])
    }

    /// 다른 Space나 최소화 상태라 화면에 하나도 없을 수 있다. 이때 전부 내보내면 목록에
    /// 같은 앱이 여러 번 실린다.
    @Test("화면에 아무것도 없으면 가장 큰 창 하나만 대표로 남는다")
    func fallsBackToLargestWindow() {
        let result = pick([
            window(id: 1, title: "작은 창", size: CGSize(width: 200, height: 200)),
            window(id: 2, title: "큰 창", size: CGSize(width: 800, height: 600)),
        ])
        #expect(result == [2])
    }

    @Test("창이 하나뿐이면 그대로 통과한다")
    func keepsSingleWindow() {
        #expect(pick([window(id: 7, title: "유일한 창")]) == [7])
    }
}
