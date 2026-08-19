import Foundation
import Observation

/// 새 버전이 나왔는지 GitHub 릴리스에 물어보고 결과를 들고 있는다.
///
/// **내려받지도 설치하지도 않는다.** 알리고, 릴리스 페이지를 열어 주는 데서 끝난다. 자동 설치는
/// 서명·공증된 배포본과 별도 설치기가 있어야 성립하는데(alt-tab은 Sparkle을 통째로 vendor에
/// 넣어 그렇게 한다), 우리 번들 파이프라인은 자체 서명이라 그 길이 막혀 있다. 여기서 멈추면
/// 의존성이 하나도 늘지 않는다.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    /// 새 버전을 밀어도 앱이 알아채는 데 걸리는 최대 시간. GitHub 비인증 API는 IP당 시간 60회를
    /// 허용하므로 시간당 1회는 여유가 크다(하루 24회 / 한도 1440회).
    private static let checkInterval: TimeInterval = 60 * 60
    /// 실행 직후는 권한 요청과 첫 창 훑기가 몰리는 구간이다. 확인은 급할 것이 없으므로 미룬다.
    private static let launchDelay: Duration = .seconds(30)
    /// 응답이 없을 때 무한정 기다리지 않는다. 확인이 실패해도 앱 동작에는 지장이 없다.
    private static let requestTimeout: TimeInterval = 10
    /// 설정이 아니라 **기록**이라 `Preferences`에 두지 않는다. "마지막으로 언제 확인했는가"는
    /// 이 타입이 답한다(규칙 2번).
    private static let lastCheckedKey = "lastUpdateCheckedAt"

    /// 확인 결과. UI는 이 값을 그대로 비춘다.
    ///
    /// **"최신이다"와 "모르겠다"를 한 칸에 담지 않는다.** 뭉뚱그리면 읽지 못한 응답을 최신으로
    /// 보고하게 되고, 그러면 다음에 진짜 실패를 구분할 수 없다.
    enum State: Equatable {
        case never
        case checking
        case upToDate
        case available(version: String, page: URL)
        case undetermined(UpdateAvailability.Obstacle)
        case failed(String)
    }

    private(set) var state: State = .never
    private(set) var lastCheckedAt: Date?

    /// 돌고 있는 확인. 새 확인이 시작되면 취소한다.
    private var check: Task<Void, Never>?
    /// 주기 확인 루프. 앱 수명과 같고 종료할 때 취소한다.
    private var periodic: Task<Void, Never>?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lastCheckedAt = defaults.object(forKey: Self.lastCheckedKey) as? Date
    }

    // MARK: - 확인 요청

    /// 주기 확인을 시작한다. 앱 수명 동안 한 번만 부른다.
    ///
    /// 메뉴바 앱은 며칠씩 떠 있어 **실행할 때 한 번만 확인하면 사실상 확인이 되지 않는다.**
    /// 창 목록 폴링과 달리 시간당 HTTP 요청 하나라 부하로 셀 것이 없다.
    func startPeriodicChecks() {
        periodic?.cancel()
        periodic = Task { @MainActor in
            try? await Task.sleep(for: Self.launchDelay)
            while !Task.isCancelled {
                // 여기서는 `isDue`를 보지 않는다. 간격이 같아 재는 시점이 조금만 어긋나도
                // 한 주기를 통째로 건너뛴다.
                if Preferences.shared.automaticUpdateCheck { start() }
                try? await Task.sleep(for: .seconds(Self.checkInterval))
            }
        }
    }

    /// 예고 없이 불리는 자리(설정 창 열기)에서 쓴다. 확인한 지 얼마 안 됐으면 아무 일도 하지 않아
    /// 창을 여닫을 때마다 요청이 나가지 않게 한다.
    func checkIfDue() {
        guard Preferences.shared.automaticUpdateCheck, isDue else { return }
        start()
    }

    /// 사용자가 "지금 확인"을 눌렀다. 간격과 토글을 무시하고 곧바로 확인한다.
    func checkNow() {
        start()
    }

    private var isDue: Bool {
        guard let lastCheckedAt else { return true }
        return Date().timeIntervalSince(lastCheckedAt) >= Self.checkInterval
    }

    private func start() {
        guard AppInfo.hasRepository else {
            Log.updates.notice("배포처가 설정되지 않아 확인하지 않습니다")
            return
        }

        check?.cancel()
        state = .checking
        check = Task { @MainActor in
            let outcome = await Self.resolve(AppInfo.repository)
            guard !Task.isCancelled else { return }
            apply(outcome)
        }
    }

    func cancel() {
        periodic?.cancel()
        periodic = nil
        check?.cancel()
        check = nil
    }

    /// 확인이 **끝까지 갔을 때만** 기록한다. 네트워크가 잠깐 끊긴 것을 하루짜리 침묵으로
    /// 바꾸지 않기 위해서다.
    private func apply(_ outcome: State) {
        state = outcome
        switch outcome {
        case .available(let version, _):
            Log.updates.info("새 버전 \(version, privacy: .public)")
        case .upToDate:
            Log.updates.debug("최신 버전")
        case .undetermined(let obstacle):
            Log.updates.notice("판정 불가 — \(String(describing: obstacle), privacy: .public)")
        case .failed(let reason):
            Log.updates.error("확인 실패 — \(reason, privacy: .public)")
            return
        case .never, .checking:
            return
        }
        recordCheck()
    }

    private func recordCheck() {
        let now = Date()
        lastCheckedAt = now
        defaults.set(now, forKey: Self.lastCheckedKey)
    }

    // MARK: - 조회

    private static func endpoint(_ path: String, of repository: String) -> URL? {
        URL(string: "https://api.github.com/repos/\(repository)/\(path)")
    }

    private static func resolve(_ repository: String) async -> State {
        do {
            let entry = try await fetchLatest(of: repository)
            switch UpdateAvailability.verdict(current: AppInfo.shortVersion, latest: entry) {
            case .upToDate:
                return .upToDate
            case .available(let version, let page):
                return .available(version: version.description, page: page)
            case .undetermined(let obstacle):
                return .undetermined(obstacle)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// 릴리스를 먼저 묻고, 없으면 태그를 본다.
    ///
    /// **릴리스를 만들지 않고 태그만 미는 저장소가 흔하다.** 그때 `/releases/latest`는 404를
    /// 돌려주는데, 이것을 실패로 보고하면 사용자에게는 "저장소를 못 찾았다"로 읽힌다.
    private static func fetchLatest(of repository: String) async throws -> ReleaseEntry {
        do {
            guard let url = endpoint("releases/latest", of: repository) else {
                throw Failure.badRepository
            }
            return try await fetch(ReleaseEntry.self, from: url)
        } catch Failure.status(404) {
            Log.updates.debug("릴리스가 없어 태그를 봅니다")
            return try await fetchNewestTag(of: repository)
        }
    }

    private static func fetchNewestTag(of repository: String) async throws -> ReleaseEntry {
        guard let url = endpoint("tags", of: repository) else { throw Failure.badRepository }
        let tags = try await fetch([TagEntry].self, from: url)
        guard let newest = UpdateAvailability.newest(among: tags, repository: repository) else {
            throw Failure.noVersionTags
        }
        return newest
    }

    /// 200이 아니면 본문은 릴리스가 아니라 오류 설명이다. 그대로 디코드하면 엉뚱한 값이
    /// 나오므로 **상태 코드를 먼저 본다.**
    private static func fetch<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
        var request = URLRequest(url: url, timeoutInterval: requestTimeout)
        // User-Agent가 없는 요청은 GitHub API가 403으로 거절한다.
        request.setValue(
            "\(AppInfo.displayName)/\(AppInfo.shortVersion)",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Failure.notHTTP }
        guard http.statusCode == 200 else { throw Failure.status(http.statusCode) }
        return try JSONDecoder().decode(type, from: data)
    }

    private enum Failure: LocalizedError {
        case notHTTP
        case badRepository
        case noVersionTags
        case status(Int)

        var errorDescription: String? {
            switch self {
            case .notHTTP: "응답을 읽을 수 없습니다"
            case .badRepository: "배포처 주소가 올바르지 않습니다"
            case .noVersionTags: "버전 태그가 아직 없습니다"
            case .status(404): "저장소를 찾을 수 없습니다"
            case .status(403): "요청이 너무 잦습니다. 잠시 뒤에 다시 시도하세요"
            case .status(let code): "서버가 \(code)로 응답했습니다"
            }
        }
    }
}
