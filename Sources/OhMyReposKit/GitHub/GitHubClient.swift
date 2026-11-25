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

/// Fetches the viewer's starred + owned repositories from the GitHub GraphQL API.
///
/// Fetch policy adapted from RepoBar (MIT):
/// - every response's `X-RateLimit-*` headers update a quota snapshot;
/// - rate-limit responses impose a cooldown derived from
///   `max(Retry-After, X-RateLimit-Reset)`; requests fail fast while paused;
/// - 502/503/504 are transient and retried with backoff, never cooled down;
/// - HTTP-200-with-GraphQL-errors is never treated as success;
/// - failures leave the caller's cached data untouched (stale-safe).
///
/// Both lists run in parallel and report progress per page so the UI can
/// stream partial results while pagination continues.
@MainActor
final class GitHubClient {
    struct SyncResult {
        let login: String
        let repos: [Repo]
        let requestCount: Int
    }

    struct SyncProgress {
        let stage: String
        let pages: Int
        let repos: Int
        let partial: [Repo]
    }

    private let token: String
    private let endpoint = URL(string: "https://api.github.com/graphql")!

    /// Last observed GraphQL quota, from response headers.
    private(set) var quota: RateLimitSnapshot?
    /// While in the future, every request fails fast with `.rateLimited`.
    private(set) var blockedUntil: Date?
    private(set) var requestCount = 0
    /// Optional progress sink, called after every fetched page.
    var onProgress: ((SyncProgress) -> Void)?

    init(token: String, seed quota: RateLimitSnapshot? = nil, seedCooldownUntil: Date? = nil) {
        self.token = token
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

    // MARK: - Response shapes

    private struct GraphQLResponse: Codable {
        struct Data: Codable {
            struct Viewer: Codable {
                let login: String
                // Each query fills in only its own connection; the other stays nil.
                let starredRepositories: RepoConnection?
                let repositories: RepoConnection?
            }
            let viewer: Viewer?
        }
        let data: Data?
        let errors: [GraphQLError]?
    }

    private struct GraphQLError: Codable {
        let message: String
        let type: String?
    }

    private struct RESTError: Codable {
        let message: String?
    }

    private struct RepoConnection: Codable {
        struct PageInfo: Codable {
            let hasNextPage: Bool
            let endCursor: String?
        }
        struct RepoNode: Codable {
            struct Language: Codable { let name: String }
            struct BranchRef: Codable { let name: String }
            struct TopicEdge: Codable {
                struct TopicNode: Codable { let name: String }
                let topic: TopicNode
            }
            struct TopicConnection: Codable { let nodes: [TopicEdge] }

            let id: String
            let nameWithOwner: String
            let description: String?
            let stargazerCount: Int
            let isPrivate: Bool
            let url: String
            let sshUrl: String
            let pushedAt: String?
            let primaryLanguage: Language?
            let defaultBranchRef: BranchRef?
            let repositoryTopics: TopicConnection
        }
        let pageInfo: PageInfo
        let nodes: [RepoNode]
    }

    // MARK: - Fetch

    func fetchRepos() async throws -> SyncResult {
        // Both lists in parallel — halves the wall time of a full sync.
        async let starred = fetchList(
            query: Self.starredQuery,
            connection: { $0.starredRepositories },
            source: .starred,
            stage: "starred"
        )
        async let owned = fetchList(
            query: Self.ownedQuery,
            connection: { $0.repositories },
            source: .owned,
            stage: "owned"
        )

        let starredResult = try await starred
        let ownedResult = try await owned

        // Dedupe: a repo can be both starred and owned.
        var byID: [String: Repo] = [:]
        for repo in starredResult.repos {
            byID[repo.id] = repo
        }
        for repo in ownedResult.repos {
            if var existing = byID[repo.id] {
                existing.source = .both
                byID[repo.id] = existing
            } else {
                byID[repo.id] = repo
            }
        }

        let login = starredResult.login.isEmpty ? ownedResult.login : starredResult.login
        return SyncResult(
            login: login,
            repos: Array(byID.values),
            requestCount: requestCount
        )
    }

    /// Pages through one connection end to end, reporting progress per page.
    private func fetchList(
        query: String,
        connection: (GraphQLResponse.Data.Viewer) -> RepoConnection?,
        source: Repo.Source,
        stage: String
    ) async throws -> (login: String, repos: [Repo]) {
        var login = ""
        var repos: [Repo] = []
        var cursor: String?
        var pages = 0

        // 100 pages × 100 nodes = 10k repos per list, far beyond any real account.
        for _ in 0..<100 {
            var variables: [String: String] = [:]
            if let cursor {
                variables["cursor"] = cursor
            }

            let response = try await run(query: query, variables: variables)
            guard let viewer = response.data?.viewer else {
                throw GitHubError.badResponse("missing viewer data")
            }
            login = viewer.login
            guard let list = connection(viewer) else {
                throw GitHubError.badResponse("missing connection data")
            }
            pages += 1
            repos += list.nodes.map { repo(from: $0, source: source) }
            onProgress?(SyncProgress(stage: stage, pages: pages, repos: repos.count, partial: repos))

            if list.pageInfo.hasNextPage, let next = list.pageInfo.endCursor {
                cursor = next
            } else {
                break
            }
        }
        return (login, repos)
    }

    private func repo(from node: RepoConnection.RepoNode, source: Repo.Source) -> Repo {
        Repo(
            id: node.id,
            nameWithOwner: node.nameWithOwner,
            description: node.description,
            stars: node.stargazerCount,
            language: node.primaryLanguage?.name,
            topics: node.repositoryTopics.nodes.map(\.topic.name),
            url: node.url,
            sshUrl: node.sshUrl,
            isPrivate: node.isPrivate,
            defaultBranch: node.defaultBranchRef?.name,
            pushedAt: node.pushedAt,
            source: source
        )
    }

    // MARK: - Transport

    /// Runs a request, retrying transient gateway failures (502/503/504).
    private func run(query: String, variables: [String: String]) async throws -> GraphQLResponse {
        var lastFailure: GitHubError?
        for attempt in 0..<3 {
            do {
                return try await request(query: query, variables: variables)
            } catch let error as GitHubError {
                guard case .server(let code) = error, code == 502 || code == 503 || code == 504 else {
                    throw error // Rate limits, auth and GraphQL errors fail fast.
                }
                lastFailure = error
            }
            if attempt < 2 {
                try? await Task.sleep(nanoseconds: UInt64(attempt + 1) * 500_000_000)
            }
        }
        throw lastFailure ?? GitHubError.badResponse("request failed")
    }

    private func request(query: String, variables: [String: String]) async throws -> GraphQLResponse {
        // Budget gate: refuse to spend network while a rate-limit cooldown runs.
        try checkBudget()
        requestCount += 1

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("oh-my-repos", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        let body: [String: Any] = ["query": query, "variables": variables]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, urlResponse) = try await URLSession.shared.data(for: request)
        guard let http = urlResponse as? HTTPURLResponse else {
            throw GitHubError.badResponse("no HTTP response")
        }

        // Track quota from every response's headers (RepoBar-style).
        if let snapshot = RateLimitSnapshot.from(response: http) {
            quota = snapshot
        }

        switch http.statusCode {
        case 200:
            let decoded = try JSONDecoder().decode(GraphQLResponse.self, from: data)
            if let error = decoded.errors?.first {
                // HTTP-200 error envelopes are never a success.
                if isRateLimit(error: error) {
                    let until = rateLimitDeadline(response: http)
                    applyCooldown(until)
                    throw GitHubError.rateLimited(until: until)
                }
                throw GitHubError.graphql(error.message)
            }
            return decoded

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

    private func isRateLimit(error: GraphQLError) -> Bool {
        error.type == "RATE_LIMITED" || error.message.localizedCaseInsensitiveContains("rate limit")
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

    // MARK: - Queries

    /// Shared node selection; both queries keep their fields in sync through it.
    private static let fragment = """
    fragment RepoFields on Repository {
      id
      nameWithOwner
      description
      stargazerCount
      isPrivate
      url
      sshUrl
      pushedAt
      primaryLanguage { name }
      defaultBranchRef { name }
      repositoryTopics(first: 20) { nodes { topic { name } } }
    }
    """

    private static let starredQuery = """
    query Starred($cursor: String) {
      viewer {
        login
        starredRepositories(first: 100, after: $cursor) {
          pageInfo { hasNextPage endCursor }
          nodes { ...RepoFields }
        }
      }
    }
    """ + "\n" + fragment

    private static let ownedQuery = """
    query Owned($cursor: String) {
      viewer {
        login
        repositories(first: 100, after: $cursor, affiliations: [OWNER, COLLABORATOR]) {
          pageInfo { hasNextPage endCursor }
          nodes { ...RepoFields }
        }
      }
    }
    """ + "\n" + fragment
}
