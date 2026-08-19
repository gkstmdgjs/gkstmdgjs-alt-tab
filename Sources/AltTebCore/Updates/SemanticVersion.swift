import Foundation

/// 배포 태그에 쓰는 `major.minor.patch`.
///
/// 두 버전 중 어느 쪽이 새것인지 **문자열 비교로는 답할 수 없다** — `"0.10.0" < "0.9.0"`이
/// 참이 되기 때문이다. 그래서 숫자로 쪼개 비교한다.
///
/// 사전 릴리스 꼬리표(`0.2.0-beta`)는 **읽지 않고 실패로 돌려준다.** 꼬리표를 버리면
/// `0.2.0-beta`가 `0.2.0`과 같아져 아직 나오지 않은 버전을 알리게 된다. GitHub이 그런 태그에
/// `prerelease` 표시를 붙여 주므로 판정은 그쪽에서 먼저 걸러지고, 여기 오는 것은 표시가
/// 빠진 경우뿐이다. 모르는 규칙으로 만든 태그는 알리지 않는 편이 안전하다.
struct SemanticVersion: Comparable, Equatable, Sendable {
    let major: Int
    let minor: Int
    let patch: Int

    /// 생략된 자리는 0으로 읽는다 — `"1.2"`는 `1.2.0`이다.
    private static let componentCount = 3

    init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// `"v0.2.0"` · `"0.2.0"` · `"1.2"`를 읽는다. 그 밖은 nil.
    init?(_ text: String) {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.first == "v" || body.first == "V" { body.removeFirst() }

        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= Self.componentCount else { return nil }

        var numbers: [Int] = []
        for part in parts {
            // Int(_:)는 "+1"이나 "-0" 같은 부호도 받아 준다. 태그에 그런 것이 오면 우리가 모르는
            // 규칙이므로 읽지 않는다.
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber),
                  let number = Int(part)
            else { return nil }
            numbers.append(number)
        }

        major = numbers[0]
        minor = numbers.count > 1 ? numbers[1] : 0
        patch = numbers.count > 2 ? numbers[2] : 0
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

extension SemanticVersion: CustomStringConvertible {
    var description: String { "\(major).\(minor).\(patch)" }
}
