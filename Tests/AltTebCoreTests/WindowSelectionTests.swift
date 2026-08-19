import CoreGraphics
import Testing

@testable import AltTebCore

@Suite("WindowSelection")
struct WindowSelectionTests {
    private struct Candidate {
        let name: String
        var title = ""
        var onScreen = false
        var size = CGSize(width: 400, height: 300)
    }

    private func pick(_ candidates: [Candidate]) -> [String] {
        WindowSelection.preferred(
            from: candidates,
            title: \.title,
            isOnScreen: \.onScreen,
            area: { $0.size.width * $0.size.height }
        )
        .map(\.name)
    }

    // MARK: - 크기 문턱

    /// 앱들은 레이어 0에 화면 폭만 한 30pt 높이의 창을 여러 개 둔다. 한 변만 검사하면
    /// 이것들이 통과해 미리보기가 상단 바를 가리키게 된다.
    @Test("화면 폭만 한 얇은 창은 창으로 보지 않는다")
    func rejectsThinFullWidthWindows() {
        #expect(WindowSelection.isPresentable(frame: CGRect(x: 0, y: 0, width: 3008, height: 30)) == false)
        #expect(WindowSelection.isPresentable(frame: CGRect(x: 0, y: 0, width: 1470, height: 33)) == false)
    }

    @Test("작은 배지나 팝오버도 걸러진다")
    func rejectsSmallWindows() {
        #expect(WindowSelection.isPresentable(frame: CGRect(x: 0, y: 0, width: 64, height: 64)) == false)
    }

    @Test("보통 크기의 창은 통과한다")
    func acceptsRegularWindows() {
        #expect(WindowSelection.isPresentable(frame: CGRect(x: 0, y: 0, width: 405, height: 643)))
    }

    // MARK: - 선별 규칙

    @Test("제목이 있는 창이 하나라도 있으면 제목 없는 창은 걸러진다")
    func prefersTitledCandidates() {
        let result = pick([
            Candidate(name: "무제"),
            Candidate(name: "진짜", title: "문서"),
        ])
        #expect(result == ["진짜"])
    }

    @Test("제목이 여럿이면 화면에 떠 있는 것만 남는다")
    func prefersOnScreenCandidates() {
        let result = pick([
            Candidate(name: "숨은", title: "보조 창"),
            Candidate(name: "보이는", title: "본 창", onScreen: true),
        ])
        #expect(result == ["보이는"])
    }

    /// 다른 Space나 최소화 상태라 화면에 하나도 없을 수 있다. 전부 내보내면 같은 앱이
    /// 목록에 여러 번 실린다.
    @Test("화면에 아무것도 없으면 가장 큰 창 하나만 남는다")
    func fallsBackToLargest() {
        let result = pick([
            Candidate(name: "작은", title: "a", size: CGSize(width: 200, height: 200)),
            Candidate(name: "큰", title: "b", size: CGSize(width: 800, height: 600)),
        ])
        #expect(result == ["큰"])
    }

    @Test("후보가 하나뿐이면 그대로 통과한다")
    func keepsSingleCandidate() {
        #expect(pick([Candidate(name: "유일", title: "창")]) == ["유일"])
    }
}
