import Foundation

/// A GitHub repository as shown in the app. Kept intentionally flat so it
/// encodes straight into the local cache file.
public struct Repo: Codable, Identifiable, Hashable, Sendable {
    public enum Source: String, Codable, Sendable {
        case starred
        case owned
        case both
    }

    public let id: String
    public let nameWithOwner: String
    public let description: String?
    public let stars: Int
    public let language: String?
    public let topics: [String]
    public let url: String
    public let sshUrl: String
    public let isPrivate: Bool
    public let defaultBranch: String?
    /// ISO-8601 string from GraphQL, kept raw; parsed for display in later milestones.
    public let pushedAt: String?
    public var source: Source

    public init(
        id: String,
        nameWithOwner: String,
        description: String?,
        stars: Int,
        language: String?,
        topics: [String],
        url: String,
        sshUrl: String,
        isPrivate: Bool,
        defaultBranch: String?,
        pushedAt: String?,
        source: Source
    ) {
        self.id = id
        self.nameWithOwner = nameWithOwner
        self.description = description
        self.stars = stars
        self.language = language
        self.topics = topics
        self.url = url
        self.sshUrl = sshUrl
        self.isPrivate = isPrivate
        self.defaultBranch = defaultBranch
        self.pushedAt = pushedAt
        self.source = source
    }
}
