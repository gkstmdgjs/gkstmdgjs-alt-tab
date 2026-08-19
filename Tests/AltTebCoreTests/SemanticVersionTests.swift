import Testing

@testable import AltTebCore

@Suite("SemanticVersion")
struct SemanticVersionTests {
    @Test("v 접두가 붙은 태그를 읽는다 — GitHub 태그는 대개 v로 시작한다")
    func readsTagWithVPrefix() {
        #expect(SemanticVersion("v11.4.4") == SemanticVersion(major: 11, minor: 4, patch: 4))
        #expect(SemanticVersion("0.1.0") == SemanticVersion(major: 0, minor: 1, patch: 0))
    }

    @Test("생략된 자리는 0으로 읽는다")
    func fillsMissingComponentsWithZero() {
        #expect(SemanticVersion("1.2") == SemanticVersion(major: 1, minor: 2, patch: 0))
        #expect(SemanticVersion("3") == SemanticVersion(major: 3, minor: 0, patch: 0))
    }

    /// 이 비교를 문자열로 하면 반대로 나온다. 순수 함수로 뽑아 테스트하는 이유 그 자체다.
    @Test("0.10.0은 0.9.0보다 새것이다 — 문자열 비교로는 반대가 된다")
    func comparesNumericallyNotLexically() {
        let ten = SemanticVersion("0.10.0")!
        let nine = SemanticVersion("0.9.0")!

        #expect(ten > nine)
        #expect("0.10.0" < "0.9.0", "전제 확인 — 문자열로는 거꾸로다")
    }

    @Test("자리마다 앞자리가 우선한다")
    func majorOutranksMinorAndPatch() {
        #expect(SemanticVersion("2.0.0")! > SemanticVersion("1.99.99")!)
        #expect(SemanticVersion("1.2.0")! > SemanticVersion("1.1.99")!)
        #expect(SemanticVersion("1.1.1")! == SemanticVersion("1.1.1")!)
    }

    /// 꼬리표를 버리면 아직 나오지 않은 버전을 정식 버전으로 알리게 된다.
    @Test("사전 릴리스 꼬리표가 붙은 태그는 읽지 않는다")
    func rejectsPrereleaseTags() {
        #expect(SemanticVersion("0.2.0-beta") == nil)
        #expect(SemanticVersion("0.2.0+build7") == nil)
    }

    @Test("숫자가 아닌 조각과 빈 조각은 읽지 않는다")
    func rejectsNonNumericComponents() {
        #expect(SemanticVersion("") == nil)
        #expect(SemanticVersion("1..2") == nil)
        #expect(SemanticVersion("1.2.") == nil)
        #expect(SemanticVersion("latest") == nil)
        // Int(_:)는 부호를 받아 주므로 따로 막지 않으면 통과한다.
        #expect(SemanticVersion("1.+2.0") == nil)
        #expect(SemanticVersion("1.-2.0") == nil)
    }

    @Test("네 자리 이상은 읽지 않는다")
    func rejectsTooManyComponents() {
        #expect(SemanticVersion("1.2.3.4") == nil)
    }
}
