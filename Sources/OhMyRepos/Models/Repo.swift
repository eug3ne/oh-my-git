import Foundation

/// A GitHub repository as shown in the app. Kept intentionally flat so it
/// encodes straight into the local cache file.
struct Repo: Codable, Identifiable, Hashable {
    enum Source: String, Codable {
        case starred
        case owned
        case both
    }

    let id: String
    let nameWithOwner: String
    let description: String?
    let stars: Int
    let language: String?
    let topics: [String]
    let url: String
    let sshUrl: String
    let isPrivate: Bool
    let defaultBranch: String?
    /// ISO-8601 string from GraphQL, kept raw; parsed for display in later milestones.
    let pushedAt: String?
    var source: Source
}
