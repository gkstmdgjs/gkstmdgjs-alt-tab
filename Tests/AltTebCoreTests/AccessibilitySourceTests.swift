import ApplicationServices
import Testing

@testable import AltTebCore

@Suite("AX 창 판정")
struct AccessibilitySourceTests {
    @Test("표준 창과 대화상자는 role을 묻지 않고 포함한다")
    func includesStandardWindowsWithoutReadingRole() {
        for name in [kAXStandardWindowSubrole, kAXDialogSubrole] {
            var queried = false
            func role() -> (value: String?, error: AXError) {
                queried = true
                return (nil, .cannotComplete)
            }
            #expect(AccessibilitySource.verdict(subrole: (name, .success), role: role()) == .included)
            #expect(!queried)
        }
    }

    @Test("부속 창은 AXWindow role이 있어도 제외한다")
    func excludesAuxiliaryWindows() {
        for name in ["AXUnknown", "AXSystemDialog"] {
            #expect(AccessibilitySource.verdict(subrole: (name, .success),
                role: (kAXWindowRole, .success)) == .excluded)
        }
    }

    @Test("subrole이 없는 창은 role로 포함 여부를 판단한다")
    func fallsBackToRole() {
        for error in [AXError.attributeUnsupported, .noValue] {
            #expect(AccessibilitySource.verdict(subrole: (nil, error),
                role: (kAXWindowRole, .success)) == .included)
            #expect(AccessibilitySource.verdict(subrole: (nil, error),
                role: ("AXButton", .success)) == .excluded)
            #expect(AccessibilitySource.verdict(subrole: (nil, error),
                role: (nil, .noValue)) == .excluded)
        }
    }

    @Test("subrole 조회 실패는 role을 묻지 않고 판정을 미룬다")
    func defersUnansweredSubrole() {
        for error in [AXError.invalidUIElement, .cannotComplete] {
            var queried = false
            func role() -> (value: String?, error: AXError) {
                queried = true
                return (kAXWindowRole, .success)
            }
            #expect(AccessibilitySource.verdict(subrole: (nil, error), role: role()) == .undecided)
            #expect(!queried)
        }
    }

    @Test("대체 role 조회도 실패하면 판정을 미룬다")
    func defersUnansweredRole() {
        for error in [AXError.invalidUIElement, .cannotComplete] {
            #expect(AccessibilitySource.verdict(subrole: (nil, .attributeUnsupported),
                role: (nil, error)) == .undecided)
        }
    }
}
