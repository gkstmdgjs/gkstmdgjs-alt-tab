import Foundation

/// GitHub 릴리스 응답 한 건을 그대로 담은 값.
///
/// 시스템(여기서는 네트워크) 값은 경계에서 값 타입으로 받는다 — 규칙 5번. 이 뒤의 판정은
/// 전부 순수 함수라 서버 없이 테스트할 수 있다. **파생된 것은 담지 않는다.**
struct ReleaseEntry: Decodable, Equatable, Sendable {
    let tagName: String
    let pageAddress: String
    let isDraft: Bool
    let isPrerelease: Bool

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case pageAddress = "html_url"
        case isDraft = "draft"
        case isPrerelease = "prerelease"
    }

    init(tagName: String, pageAddress: String, isDraft: Bool, isPrerelease: Bool) {
        self.tagName = tagName
        self.pageAddress = pageAddress
        self.isDraft = isDraft
        self.isPrerelease = isPrerelease
    }

    /// 태그를 릴리스처럼 다룬다.
    ///
    /// 태그에는 초안·사전 릴리스 표시가 없으므로 정식으로 본다. 꼬리표가 붙은 태그
    /// (`v1.0.0-beta`)는 `SemanticVersion`이 읽지 못해 어차피 걸러진다.
    init(tag: TagEntry, repository: String) {
        self.init(
            tagName: tag.name,
            // 릴리스가 없는 저장소라 `releases/tag/…`는 빈 페이지다. 그 태그의 소스를 가리킨다.
            pageAddress: "https://github.com/\(repository)/tree/\(tag.name)",
            isDraft: false,
            isPrerelease: false
        )
    }
}

/// GitHub 태그 목록 항목.
///
/// **릴리스를 만들지 않고 태그만 미는 저장소가 흔하다.** 릴리스 조회가 404를 돌려줄 때
/// 여기로 물러난다.
struct TagEntry: Decodable, Equatable, Sendable {
    let name: String
}

/// "받을 새 버전이 있는가"를 답하는 유일한 곳.
enum UpdateAvailability {
    /// 비교할 수 없었던 이유. **"없다"와 "모르겠다"를 구분한다** — 뭉뚱그리면 조용히 잘못된
    /// 응답을 최신으로 보고하게 된다.
    enum Obstacle: Equatable, Sendable {
        /// 번들 밖에서 실행 중이라 지금 버전을 모른다(`AppInfo.shortVersion`이 `dev`).
        case currentVersionUnreadable
        /// 태그가 `major.minor.patch` 꼴이 아니다.
        case tagUnreadable
        /// 초안이거나 사전 릴리스다. 정식으로 내놓은 것만 알린다.
        case notAFinalRelease
        /// 릴리스 페이지 주소를 URL로 읽을 수 없다. 알려도 열어 줄 곳이 없다.
        case pageUnreachable
    }

    enum Verdict: Equatable, Sendable {
        case upToDate
        case available(version: SemanticVersion, page: URL)
        case undetermined(Obstacle)
    }

    /// 태그 목록에서 가장 높은 버전 하나를 고른다.
    ///
    /// **`/tags`는 버전순으로 오지 않는다** — 저장소마다 순서가 다르므로 우리가 정렬해야 한다.
    /// 문자열로 정렬하면 `v0.9.0`이 `v0.10.0`보다 뒤로 가므로 `SemanticVersion`으로 비교한다.
    /// 읽을 수 없는 태그(사전 릴리스·`latest` 같은 이름표)는 걸러진다.
    static func newest(among tags: [TagEntry], repository: String) -> ReleaseEntry? {
        let readable = tags.compactMap { tag in
            SemanticVersion(tag.name).map { (version: $0, tag: tag) }
        }
        guard let highest = readable.max(by: { $0.version < $1.version }) else { return nil }
        return ReleaseEntry(tag: highest.tag, repository: repository)
    }

    /// - Parameter current: 지금 실행 중인 버전 문자열(`AppInfo.shortVersion`).
    static func verdict(current: String, latest: ReleaseEntry) -> Verdict {
        guard !latest.isDraft, !latest.isPrerelease else {
            return .undetermined(.notAFinalRelease)
        }
        guard let installed = SemanticVersion(current) else {
            return .undetermined(.currentVersionUnreadable)
        }
        guard let published = SemanticVersion(latest.tagName) else {
            return .undetermined(.tagUnreadable)
        }
        guard published > installed else { return .upToDate }
        guard let page = URL(string: latest.pageAddress) else {
            return .undetermined(.pageUnreachable)
        }
        return .available(version: published, page: page)
    }
}
