import Foundation

enum GitHubError: LocalizedError, Equatable {
    case invalidToken
    case rateLimited(until: Date?)
    case server(Int)
    case graphql(String)
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .invalidToken:
            return "GitHub rejected this token (401) — check it or create a new one."
        case .rateLimited(let until):
            if let until {
                return "GitHub rate limit reached — paused until \(until.formatted(date: .omitted, time: .shortened))."
            }
            return "GitHub rate limit reached — try again in a few minutes."
        case .server(let code):
            if code == 502 || code == 503 || code == 504 {
                return "GitHub server hiccup (HTTP \(code)) — even retries failed; hit Refresh again in a moment."
            }
            return "GitHub server error (HTTP \(code))."
        case .graphql(let message):
            return "GitHub API: \(message)"
        case .badResponse(let message):
            return "Unexpected response: \(message)"
        }
    }
}

/// Fetches the viewer's starred + owned repositories from the GitHub REST
/// API with ETag-based conditional requests (RepoBar's proven mechanism):
///
/// - every page is stored with its `ETag`; on later syncs the page is sent
///   back with `If-None-Match`, and GitHub answers `304 Not Modified` —
///   free, no rate-limit cost, no data transfer;
/// - quota snapshots come from each response's `X-RateLimit-*` headers;
/// - rate-limit responses impose a cooldown derived from
///   `max(Retry-After, X-RateLimit-Reset)`;
/// - 502/503/504 are transient and retried with backoff;
/// - failures leave the caller's cached data untouched (stale-safe).
///
/// Both lists run in parallel and stream partial results per page.
@MainActor
final class GitHubClient {
    struct SyncResult {
        let login: String
        let repos: [Repo]
        let requestCount: Int
        /// Pages served as free `304 Not Modified` responses.
        let unchangedCount: Int
    }

    struct SyncProgress {
        let stage: String
        let pages: Int
        let repos: Int
        let partial: [Repo]
    }

    private let token: String
    private let etagStore: EtagStore

    /// Last observed REST quota ("core" resource), from response headers.
    private(set) var quota: RateLimitSnapshot?
    /// While in the future, every request fails fast with `.rateLimited`.
    private(set) var blockedUntil: Date?
    private(set) var requestCount = 0
    private(set) var unchangedCount = 0
    /// Optional progress sink, called after every fetched page.
    var onProgress: ((SyncProgress) -> Void)?

    init(
        token: String,
        etagStore: EtagStore,
        seed quota: RateLimitSnapshot? = nil,
        seedCooldownUntil: Date? = nil
    ) {
        self.token = token
        self.etagStore = etagStore
        self.quota = quota
        // Seeded from the persisted cache: stay paused across app restarts
        // until GitHub's window actually resets.
        if let reset = quota?.reset, quota?.remaining == 0, reset > Date() {
            blockedUntil = reset
        }
        if let seedCooldownUntil, seedCooldownUntil > Date() {
            blockedUntil = max(blockedUntil ?? seedCooldownUntil, seedCooldownUntil)
        }
    }

    // MARK: - Wire models

    private struct UserNode: Codable {
        let login: String
    }

    private struct RESTError: Codable {
        let message: String?
    }

    private struct RepoNode: Codable {
        let id: Int
        let fullName: String
        let description: String?
        let stargazersCount: Int
        let language: String?
        let topics: [String]?
        let htmlUrl: String
        let sshUrl: String
        let isPrivate: Bool
        let defaultBranch: String?
        let pushedAt: String?

        enum CodingKeys: String, CodingKey {
            case id
            case fullName = "full_name"
            case description
            case stargazersCount = "stargazers_count"
            case language
            case topics
            case htmlUrl = "html_url"
            case sshUrl = "ssh_url"
            case isPrivate = "private"
            case defaultBranch = "default_branch"
            case pushedAt = "pushed_at"
        }
    }

    /// The three endpoints we sync. Listing endpoints use stable default
    /// ordering (alphabetical) so unchanged pages keep their ETags.
    private enum Stage {
        case user
        case starred
        case owned

        var path: String {
            switch self {
            case .user: return "/user"
            case .starred: return "/user/starred"
            case .owned: return "/user/repos"
            }
        }

        var cacheKey: String {
            switch self {
            case .user: return "user"
            case .starred: return "starred"
            case .owned: return "repos"
            }
        }

        func url(page: Int) -> URL {
            var components = URLComponents(string: "https://api.github.com\(path)")!
            var items: [URLQueryItem] = []
            if page > 0 {
                items.append(URLQueryItem(name: "per_page", value: "100"))
                items.append(URLQueryItem(name: "page", value: String(page)))
            }
            if self == .owned {
                items.append(URLQueryItem(name: "affiliation", value: "owner,collaborator"))
            }
            if !items.isEmpty {
                components.queryItems = items
            }
            return components.url!
        }
    }

    // MARK: - Fetch

    func fetchRepos() async throws -> SyncResult {
        defer { etagStore.flush() }
        requestCount = 0
        unchangedCount = 0

        let login = try await fetchLogin()

        // Both lists in parallel — halves the wall time of a full sync.
        async let starred = fetchList(.starred, source: .starred)
        async let owned = fetchList(.owned, source: .owned)
        let starredRepos = try await starred
        let ownedRepos = try await owned

        // Dedupe: a repo can be both starred and owned.
        var byID: [String: Repo] = [:]
        for repo in starredRepos {
            byID[repo.id] = repo
        }
        for repo in ownedRepos {
            if var existing = byID[repo.id] {
                existing.source = .both
                byID[repo.id] = existing
            } else {
                byID[repo.id] = repo
            }
        }

        return SyncResult(
            login: login,
            repos: Array(byID.values),
            requestCount: requestCount,
            unchangedCount: unchangedCount
        )
    }

    private func fetchLogin() async throws -> String {
        let key = Stage.user.cacheKey
        let (data, _, _) = try await fetchJSON(url: Stage.user.url(page: 0), cacheKey: key)
        return try JSONDecoder().decode(UserNode.self, from: data).login
    }

    /// Pages through one listing endpoint end to end, reporting progress.
    private func fetchList(_ stage: Stage, source: Repo.Source) async throws -> [Repo] {
        var repos: [Repo] = []
        // 100 pages × 100 nodes = 10k repos per list, far beyond any real account.
        for pageNumber in 1...100 {
            let cacheKey = "\(stage.cacheKey):\(pageNumber)"
            let (data, http, _) = try await fetchJSON(url: stage.url(page: pageNumber), cacheKey: cacheKey)

            let nodes = try JSONDecoder().decode([RepoNode].self, from: data)
            repos += nodes.map { repo(from: $0, source: source) }
            onProgress?(SyncProgress(stage: stage.cacheKey, pages: pageNumber, repos: repos.count, partial: repos))

            // Stop on a short page or when GitHub says there is no next page.
            if nodes.count < 100 { break }
            let link = http.value(forHTTPHeaderField: "Link") ?? ""
            if !link.contains("rel=\"next\"") { break }
        }
        return repos
    }

    private func repo(from node: RepoNode, source: Repo.Source) -> Repo {
        Repo(
            id: String(node.id),
            nameWithOwner: node.fullName,
            description: node.description,
            stars: node.stargazersCount,
            language: node.language,
            topics: node.topics ?? [],
            url: node.htmlUrl,
            sshUrl: node.sshUrl,
            isPrivate: node.isPrivate,
            defaultBranch: node.defaultBranch,
            pushedAt: node.pushedAt,
            source: source
        )
    }

    // MARK: - Transport

    /// GET with `If-None-Match` when a cached body exists. On 304 the cached
    /// body is served (counted as an unchanged, quota-free response).
    private func fetchJSON(url: URL, cacheKey: String) async throws -> (Data, HTTPURLResponse, Bool) {
        let etag = etagStore.etag(for: cacheKey)
        let (data, http) = try await run(url: url, etag: etag)

        if http.statusCode == 304 {
            guard let cached = etagStore.body(for: cacheKey) else {
                throw GitHubError.badResponse("304 without a cached body for \(cacheKey)")
            }
            unchangedCount += 1
            return (Data(cached.utf8), http, true)
        }

        if let etagValue = http.value(forHTTPHeaderField: "ETag"),
           let body = String(data: data, encoding: .utf8) {
            etagStore.save(key: cacheKey, etag: etagValue, body: body)
        }
        return (data, http, false)
    }

    /// Runs a request, retrying transient gateway failures (502/503/504).
    private func run(url: URL, etag: String?) async throws -> (Data, HTTPURLResponse) {
        var lastFailure: GitHubError?
        for attempt in 0..<3 {
            do {
                return try await request(url: url, etag: etag)
            } catch let error as GitHubError {
                guard case .server(let code) = error, code == 502 || code == 503 || code == 504 else {
                    throw error // Rate limits, auth and other errors fail fast.
                }
                lastFailure = error
            }
            if attempt < 2 {
                try? await Task.sleep(nanoseconds: UInt64(attempt + 1) * 500_000_000)
            }
        }
        throw lastFailure ?? GitHubError.badResponse("request failed")
    }

    private func request(url: URL, etag: String?) async throws -> (Data, HTTPURLResponse) {
        // Budget gate: refuse to spend network while a rate-limit cooldown runs.
        try checkBudget()
        requestCount += 1

        var request = URLRequest(url: url)
        // Conditional requests must bypass URLSession's local HTTP cache so
        // 304s reach us instead of being masked as cached 200s.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("oh-my-repos", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        if let etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, urlResponse) = try await URLSession.shared.data(for: request)
        guard let http = urlResponse as? HTTPURLResponse else {
            throw GitHubError.badResponse("no HTTP response")
        }

        // Track quota from every response's headers (RepoBar-style).
        if let snapshot = RateLimitSnapshot.from(response: http) {
            quota = snapshot
        }

        switch http.statusCode {
        case 200, 304:
            return (data, http)
        case 401:
            throw GitHubError.invalidToken
        case 403, 429:
            // Rate limits vs. permission problems share these codes.
            if hasRateLimitSignal(response: http, data: data) {
                let until = rateLimitDeadline(response: http)
                applyCooldown(until)
                throw GitHubError.rateLimited(until: until)
            }
            if let message = try? JSONDecoder().decode(RESTError.self, from: data).message {
                throw GitHubError.graphql(message)
            }
            throw GitHubError.server(http.statusCode)
        default:
            throw GitHubError.server(http.statusCode)
        }
    }

    // MARK: - Rate-limit policy (adapted from RepoBar's GitHubRateLimitPolicy)

    private func checkBudget() throws {
        if let until = blockedUntil, until > Date() {
            throw GitHubError.rateLimited(until: until)
        }
        blockedUntil = nil
    }

    private func applyCooldown(_ until: Date) {
        blockedUntil = max(blockedUntil ?? until, until)
    }

    private func hasRateLimitSignal(response: HTTPURLResponse, data: Data) -> Bool {
        if response.statusCode == 429 { return true }
        if response.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init) == 0 { return true }
        if retryAfterDate(response: response) != nil { return true }
        if let message = try? JSONDecoder().decode(RESTError.self, from: data).message,
           message.localizedCaseInsensitiveContains("rate limit") {
            return true
        }
        return false
    }

    /// Deadline for the current rate-limit window.
    private func rateLimitDeadline(response: HTTPURLResponse) -> Date {
        [retryAfterDate(response: response), primaryResetDate(response: response)]
            .compactMap(\.self)
            .max() ?? Date().addingTimeInterval(60)
    }

    private func primaryResetDate(response: HTTPURLResponse) -> Date? {
        guard response.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap(Int.init) == 0,
              let raw = response.value(forHTTPHeaderField: "X-RateLimit-Reset"),
              let epoch = TimeInterval(raw), epoch.isFinite else { return nil }
        return Date(timeIntervalSince1970: epoch)
    }

    private func retryAfterDate(response: HTTPURLResponse) -> Date? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if let seconds = TimeInterval(raw), seconds.isFinite, seconds >= 0 {
            return Date().addingTimeInterval(seconds)
        }
        // Retry-After can also carry an HTTP date.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        return formatter.date(from: raw)
    }
}
