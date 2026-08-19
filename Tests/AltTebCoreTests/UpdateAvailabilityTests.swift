import Foundation
import Testing

@testable import AltTebCore

@Suite("UpdateAvailability")
struct UpdateAvailabilityTests {
    private static func release(
        tag: String,
        page: String = "https://github.com/owner/repo/releases/tag/x",
        draft: Bool = false,
        prerelease: Bool = false
    ) -> ReleaseEntry {
        ReleaseEntry(tagName: tag, pageAddress: page, isDraft: draft, isPrerelease: prerelease)
    }

    @Test("태그가 지금 버전보다 높으면 새 버전으로 알린다")
    func reportsNewerTag() {
        let verdict = UpdateAvailability.verdict(current: "0.1.0", latest: Self.release(tag: "v0.2.0"))

        guard case .available(let version, let page) = verdict else {
            Issue.record("새 버전이어야 한다 — \(verdict)")
            return
        }
        #expect(version == SemanticVersion(major: 0, minor: 2, patch: 0))
        #expect(page.absoluteString == "https://github.com/owner/repo/releases/tag/x")
    }

    @Test("같거나 낮은 태그는 최신으로 본다 — 롤백 태그를 새 버전으로 알리지 않는다")
    func treatsSameOrOlderTagAsUpToDate() {
        #expect(UpdateAvailability.verdict(current: "0.2.0", latest: Self.release(tag: "v0.2.0")) == .upToDate)
        #expect(UpdateAvailability.verdict(current: "0.2.0", latest: Self.release(tag: "v0.1.9")) == .upToDate)
    }

    @Test("초안과 사전 릴리스는 알리지 않는다")
    func ignoresDraftAndPrerelease() {
        let draft = UpdateAvailability.verdict(current: "0.1.0", latest: Self.release(tag: "v9.0.0", draft: true))
        let beta = UpdateAvailability.verdict(current: "0.1.0", latest: Self.release(tag: "v9.0.0", prerelease: true))

        #expect(draft == .undetermined(.notAFinalRelease))
        #expect(beta == .undetermined(.notAFinalRelease))
    }

    /// 여기서 `.upToDate`를 돌려주면 번들 밖 실행이 "최신"으로 보고된다. 그러면 다음에 진짜
    /// 최신인 경우와 구분할 수 없다.
    @Test("번들 밖 실행(dev)은 최신이 아니라 판정 불가로 답한다")
    func doesNotClaimUpToDateWhenCurrentVersionIsUnknown() {
        let verdict = UpdateAvailability.verdict(current: "dev", latest: Self.release(tag: "v0.2.0"))

        #expect(verdict == .undetermined(.currentVersionUnreadable))
        #expect(verdict != .upToDate)
    }

    @Test("읽을 수 없는 태그는 판정 불가로 답한다")
    func reportsUnreadableTag() {
        let verdict = UpdateAvailability.verdict(current: "0.1.0", latest: Self.release(tag: "nightly"))

        #expect(verdict == .undetermined(.tagUnreadable))
    }

    @Test("페이지 주소를 열 수 없으면 알리지 않는다 — 알려도 갈 곳이 없다")
    func requiresUsablePageAddress() {
        let verdict = UpdateAvailability.verdict(
            current: "0.1.0",
            latest: Self.release(tag: "v0.2.0", page: "")
        )

        #expect(verdict == .undetermined(.pageUnreachable))
    }

    // MARK: - 릴리스가 없는 저장소 (태그로 물러남)

    /// `/tags`는 버전순으로 오지 않는다. 문자열로 정렬하면 `v0.9.0`이 뒤로 밀린다.
    @Test("태그 목록에서 가장 높은 버전을 고른다 — 응답 순서를 믿지 않는다")
    func picksHighestTagRegardlessOfOrder() throws {
        let tags = [TagEntry(name: "v0.9.0"), TagEntry(name: "v0.10.0"), TagEntry(name: "v0.2.0")]

        let newest = try #require(UpdateAvailability.newest(among: tags, repository: "me/AltTeb"))

        #expect(newest.tagName == "v0.10.0")
        #expect(newest.pageAddress == "https://github.com/me/AltTeb/tree/v0.10.0")
    }

    @Test("읽을 수 없는 태그는 후보에서 빠진다")
    func skipsUnreadableTags() throws {
        let tags = [TagEntry(name: "latest"), TagEntry(name: "v1.0.0-rc1"), TagEntry(name: "v0.3.0")]

        let newest = try #require(UpdateAvailability.newest(among: tags, repository: "me/AltTeb"))

        #expect(newest.tagName == "v0.3.0")
    }

    @Test("읽을 수 있는 태그가 하나도 없으면 고르지 않는다")
    func returnsNothingWhenNoTagIsAVersion() {
        let tags = [TagEntry(name: "latest"), TagEntry(name: "nightly")]

        #expect(UpdateAvailability.newest(among: tags, repository: "me/AltTeb") == nil)
    }

    @Test("태그로 고른 것도 릴리스와 같은 판정을 거친다")
    func tagGoesThroughTheSameVerdict() throws {
        let tags = [TagEntry(name: "v0.5.0")]
        let newest = try #require(UpdateAvailability.newest(among: tags, repository: "me/AltTeb"))

        let verdict = UpdateAvailability.verdict(current: "0.1.0", latest: newest)

        guard case .available(let version, let page) = verdict else {
            Issue.record("새 버전이어야 한다 — \(verdict)")
            return
        }
        #expect(version == SemanticVersion(major: 0, minor: 5, patch: 0))
        #expect(page.absoluteString == "https://github.com/me/AltTeb/tree/v0.5.0")
    }

    @Test("GitHub 태그 응답의 키 이름을 그대로 읽는다")
    func decodesTagResponseShape() throws {
        let json = """
        [{"name": "v11.4.4", "commit": {"sha": "abc", "url": "https://api.github.com/x"}}]
        """

        let tags = try JSONDecoder().decode([TagEntry].self, from: Data(json.utf8))

        #expect(tags == [TagEntry(name: "v11.4.4")])
    }

    // MARK: - 응답 형태

    /// 실제 GitHub 응답(`lwouis/alt-tab-macos`, 2026-08-13 조회)에서 필요한 필드만 남긴 것이다.
    /// 키 이름이 바뀌면 여기서 먼저 드러난다.
    @Test("GitHub 릴리스 응답의 키 이름을 그대로 읽는다")
    func decodesRealResponseShape() throws {
        let json = """
        {
          "tag_name": "v11.4.4",
          "name": "v11.4.4",
          "html_url": "https://github.com/lwouis/alt-tab-macos/releases/tag/v11.4.4",
          "draft": false,
          "prerelease": false
        }
        """

        let entry = try JSONDecoder().decode(ReleaseEntry.self, from: Data(json.utf8))

        #expect(entry.tagName == "v11.4.4")
        #expect(entry.pageAddress == "https://github.com/lwouis/alt-tab-macos/releases/tag/v11.4.4")
        #expect(!entry.isDraft)
        #expect(!entry.isPrerelease)
    }
}
