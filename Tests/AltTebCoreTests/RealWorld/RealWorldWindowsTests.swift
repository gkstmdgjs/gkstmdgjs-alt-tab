import CoreGraphics
import Testing

@testable import AltTebCore

/// 실제 기계에서 기록한 원시 값을 목록 판정에 그대로 먹인다.
///
/// 이 프로젝트에서 가장 많이 데인 자리가 **"무엇을 창으로 셀 것인가"** 였고, 그때마다 자가
/// 진단으로 재고 문서에 적었지만 테스트로 굳히지는 않았다. 판정을 고칠 때 그 사례들이 다시
/// 깨지지 않는지 여기서 확인한다.
@Suite("실세계 창 목록")
struct RealWorldWindowsTests {
    private func candidates(_ windows: [RawWindow], pid: pid_t, name: String) -> [WindowInfo] {
        WindowServerSnapshot.candidates(
            from: windows,
            pid: pid,
            ownerName: name,
            bundleIdentifier: nil
        )
    }

    // MARK: - 창을 없애는 앱이 남기는 조각

    @Test("카카오톡이 창을 닫고 남긴 조각은 하나도 창으로 세지 않는다 — 세면 앱 항목이 안 나온다")
    func kakaoTalkLeftoversAreNotWindows() {
        let result = candidates(RecordedWindows.kakaoTalkAfterClosingAll, pid: 648, name: "카카오톡")

        #expect(result.isEmpty)
    }

    @Test("Finder가 창을 닫고 남긴 조각도 마찬가지다")
    func finderLeftoversAreNotWindows() {
        let result = candidates(RecordedWindows.finderAfterClosingAll, pid: 9864, name: "Finder")

        #expect(result.isEmpty)
    }

    @Test("화면 폭만 한 조각도 걸러진다 — 한 변만 보면 통과해 버린다")
    func fullWidthSliversAreStillFiltered() {
        let widest = RecordedWindows.kakaoTalkAfterClosingAll
            .max { $0.bounds.width < $1.bounds.width }

        #expect(widest?.bounds.width == 3008)
        #expect(widest?.bounds.height == 30)
        #expect(WindowSelection.isPresentable(frame: widest!.bounds) == false)
    }

    // MARK: - 크기로는 못 거르는 것

    @Test("닫은 직후의 창은 크기 문턱을 통과한다 — 그래서 캡처 실패로 걸러야 한다")
    func justClosedWindowPassesTheSizeGate() {
        let result = candidates(RecordedWindows.finderJustClosed, pid: 9864, name: "Finder")

        // 목록에는 잡힌다. 크기만 보면 멀쩡한 창이다.
        #expect(result.count == 1)
        #expect(result.first?.windowID == 37353)
        // 화면에는 없으므로 최소화된 것으로 기록된다.
        #expect(result.first?.isMinimized == true)
    }

    /// 문턱을 올려 고치려는 시도를 막는다. 926x442는 정상 창과 구분되지 않는 크기다.
    @Test("문턱을 올려서는 못 고친다 — 정상 창과 같은 크기 범위다")
    func raisingTheThresholdWouldNotHelp() {
        let ghost = RecordedWindows.finderJustClosed[0]
        let real = RecordedWindows.chromeThreeWindows[0]

        #expect(ghost.bounds.width < real.bounds.width)
        #expect(ghost.bounds.height < real.bounds.height)
        // 둘 다 통과한다. 크기로 가르려면 정상 창까지 걸러내야 한다.
        #expect(WindowSelection.isPresentable(frame: ghost.bounds))
        #expect(WindowSelection.isPresentable(frame: real.bounds))
    }

    // MARK: - 정상 창

    @Test("정상 창 셋은 그대로 남는다")
    func normalWindowsSurvive() {
        let windows = RecordedWindows.chromeThreeWindows
        let result = candidates(windows, pid: 643, name: "Google Chrome")

        #expect(result.count == 3)
        #expect(Set(result.compactMap(\.windowID)) == [34515, 1215, 149])
        #expect(result.allSatisfy { !$0.isMinimized })
    }

    @Test("제목이 있고 화면에 떠 있는 창은 대표 선택에서도 모두 살아남는다")
    func normalWindowsSurvivePreferredSelection() {
        let candidates = candidates(RecordedWindows.chromeThreeWindows, pid: 643, name: "Google Chrome")
        let onScreen = Set(RecordedWindows.chromeThreeWindows.filter(\.isOnScreen).map(\.windowID))

        let picked = WindowServerSnapshot.pickRealWindows(from: candidates, onScreen: onScreen)

        #expect(picked.count == 3)
    }

    // MARK: - 다른 앱의 창

    @Test("다른 앱의 창은 섞이지 않는다")
    func otherApplicationsAreExcluded() {
        let mixed = RecordedWindows.chromeThreeWindows + RecordedWindows.finderJustClosed
        let result = candidates(mixed, pid: 643, name: "Google Chrome")

        #expect(result.count == 3)
        #expect(result.allSatisfy { $0.ownerPID == 643 })
    }

    // MARK: - 화면 목록 판정

    @Test("일반 레이어가 아닌 항목은 화면 목록에서도 빠진다")
    func nonNormalLayersAreNotPresentable() {
        let others = RecordedWindows.kakaoTalkAfterClosingAll.filter { $0.layer != 0 }

        #expect(!others.isEmpty)
        #expect(others.allSatisfy { !WindowServerSnapshot.isPresentableWindow($0) })
    }

    @Test("정상 창은 화면 목록 판정을 통과한다")
    func normalWindowsArePresentable() {
        #expect(RecordedWindows.chromeThreeWindows.allSatisfy(WindowServerSnapshot.isPresentableWindow))
    }
}
