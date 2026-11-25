import Foundation

enum GitHubError: LocalizedError, Equatable {
    case invalidToken
    case rateLimited
    case server(Int)
    case graphql(String)
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .invalidToken:
            return "GitHub rejected this token (401) — check it or create a new one."
        case .rateLimited:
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
/// Starred and owned run as separate, lighter queries — each paginates on its
/// own and retries automatically when GitHub's gateway hiccups (502/503/504).
struct GitHubClient {
    struct SyncResult {
        let login: String
        let repos: [Repo]
    }

    let token: String
    private let endpoint = URL(string: "https://api.github.com/graphql")!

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
        let starred = try await fetchList(
            query: Self.starredQuery,
            connection: { $0.starredRepositories },
            source: .starred
        )
        let owned = try await fetchList(
            query: Self.ownedQuery,
            connection: { $0.repositories },
            source: .owned
        )

        // Dedupe: a repo can be both starred and owned.
        var byID: [String: Repo] = [:]
        for repo in starred.repos {
            byID[repo.id] = repo
        }
        for repo in owned.repos {
            if var existing = byID[repo.id] {
                existing.source = .both
                byID[repo.id] = existing
            } else {
                byID[repo.id] = repo
            }
        }

        let login = starred.login.isEmpty ? owned.login : starred.login
        return SyncResult(login: login, repos: Array(byID.values))
    }

    /// Pages through one connection end to end, returning the login and every repo.
    private func fetchList(
        query: String,
        connection: (GraphQLResponse.Data.Viewer) -> RepoConnection?,
        source: Repo.Source
    ) async throws -> (login: String, repos: [Repo]) {
        var login = ""
        var repos: [Repo] = []
        var cursor: String?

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
            repos += list.nodes.map { repo(from: $0, source: source) }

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
                    throw error // 401/403/GraphQL errors are not transient — fail fast.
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
        switch http.statusCode {
        case 200:
            break
        case 401:
            throw GitHubError.invalidToken
        case 403:
            // Rate limits and missing fine-grained PAT scopes both answer 403.
            if let message = try? JSONDecoder().decode(RESTError.self, from: data).message {
                if message.localizedCaseInsensitiveContains("rate limit") {
                    throw GitHubError.rateLimited
                }
                throw GitHubError.graphql(message)
            }
            throw GitHubError.rateLimited
        default:
            throw GitHubError.server(http.statusCode)
        }

        let decoded = try JSONDecoder().decode(GraphQLResponse.self, from: data)
        if let message = decoded.errors?.first?.message {
            throw GitHubError.graphql(message)
        }
        return decoded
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
