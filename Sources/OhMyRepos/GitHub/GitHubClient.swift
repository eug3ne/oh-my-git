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
            return "GitHub server error (HTTP \(code))."
        case .graphql(let message):
            return "GitHub API: \(message)"
        case .badResponse(let message):
            return "Unexpected response: \(message)"
        }
    }
}

/// Fetches the viewer's starred + owned repositories from the GitHub GraphQL API.
/// One query covers both lists; cursors paginate each connection independently.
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
                let starredRepositories: RepoConnection
                let repositories: RepoConnection
            }
            let viewer: Viewer?
        }
        let data: Data?
        let errors: [GraphQLError]?
    }

    private struct GraphQLError: Codable {
        let message: String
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
        var starredCursor: String?
        var ownedCursor: String?
        var starredActive = true
        var ownedActive = true
        var starredNodes: [RepoConnection.RepoNode] = []
        var ownedNodes: [RepoConnection.RepoNode] = []
        var login = ""

        // 100 pages × 100 nodes = 10k repos per list, far beyond any real account.
        for _ in 0..<100 {
            guard starredActive || ownedActive else { break }

            var variables: [String: String] = [:]
            if starredActive, let cursor = starredCursor {
                variables["starredCursor"] = cursor
            }
            if ownedActive, let cursor = ownedCursor {
                variables["reposCursor"] = cursor
            }

            let response = try await run(variables: variables)
            guard let viewer = response.data?.viewer else {
                throw GitHubError.badResponse("missing viewer data")
            }
            login = viewer.login
            starredNodes += viewer.starredRepositories.nodes
            ownedNodes += viewer.repositories.nodes

            if viewer.starredRepositories.pageInfo.hasNextPage,
               let cursor = viewer.starredRepositories.pageInfo.endCursor {
                starredCursor = cursor
            } else {
                starredActive = false
            }
            if viewer.repositories.pageInfo.hasNextPage,
               let cursor = viewer.repositories.pageInfo.endCursor {
                ownedCursor = cursor
            } else {
                ownedActive = false
            }
        }

        // Dedupe: a repo can be both starred and owned.
        var byID: [String: Repo] = [:]
        for node in starredNodes {
            byID[node.id] = repo(from: node, source: .starred)
        }
        for node in ownedNodes {
            if var existing = byID[node.id] {
                existing.source = .both
                byID[node.id] = existing
            } else {
                byID[node.id] = repo(from: node, source: .owned)
            }
        }

        return SyncResult(login: login, repos: Array(byID.values))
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

    private func run(variables: [String: String]) async throws -> GraphQLResponse {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("oh-my-repos", forHTTPHeaderField: "User-Agent")
        let body: [String: Any] = ["query": Self.query, "variables": variables]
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

    // Both node selections are identical; the fragment keeps them in sync.
    private static let query = """
    query RepoSync($starredCursor: String, $reposCursor: String) {
      viewer {
        login
        starredRepositories(first: 100, after: $starredCursor) {
          pageInfo { hasNextPage endCursor }
          nodes { ...RepoFields }
        }
        repositories(first: 100, after: $reposCursor, affiliations: [OWNER, COLLABORATOR]) {
          pageInfo { hasNextPage endCursor }
          nodes { ...RepoFields }
        }
      }
    }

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
}
