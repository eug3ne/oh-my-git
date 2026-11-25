import Foundation

/// Scope filter for the repo list.
public enum RepoFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case starred
    case owned
    case pinned

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "All"
        case .starred: return "Starred"
        case .owned: return "Owned"
        case .pinned: return "Pinned"
        }
    }
}

/// Fuzzy search + filtering for the repo list.
/// Case-insensitive subsequence matching with bonuses for word boundaries,
/// camelCase splits, and consecutive runs — fzf-style, zero dependencies.
public enum SearchEngine {

    public struct Sections: Sendable {
        public let pinned: [Repo]
        public let rest: [Repo]
        public var total: Int { pinned.count + rest.count }
    }

    /// The list state for a given query/filter. Empty query → full list with
    /// pinned separated, ordered by stars (or natural sync order when
    /// `sortByStars` is false); searching → relevance-ranked matches with
    /// pinned matches in their own section. An optional `language` narrows
    /// candidates to one primary language.
    public static func sections(
        query: String,
        filter: RepoFilter,
        repos: [Repo],
        pinned: Set<String>,
        language: String? = nil,
        sortByStars: Bool = true
    ) -> Sections {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidates = repos.filter { passes($0, filter: filter, pinned: pinned) }
        if let language {
            candidates = candidates.filter { $0.language == language }
        }

        guard !trimmed.isEmpty else {
            let ordered = sortByStars ? candidates.sorted { $0.stars > $1.stars } : candidates
            return Sections(
                pinned: ordered.filter { pinned.contains($0.id) },
                rest: ordered.filter { !pinned.contains($0.id) }
            )
        }

        let ranked = candidates
            .compactMap { repo -> (Repo, Int)? in
                guard let score = repoScore(query: trimmed, repo: repo) else { return nil }
                return (repo, score)
            }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.stars > rhs.0.stars
            }
            .map(\.0)

        return Sections(
            pinned: ranked.filter { pinned.contains($0.id) },
            rest: ranked.filter { !pinned.contains($0.id) }
        )
    }

    /// True if the repo passes the scope filter.
    static func passes(_ repo: Repo, filter: RepoFilter, pinned: Set<String>) -> Bool {
        switch filter {
        case .all:
            return true
        case .starred:
            return repo.source == .starred || repo.source == .both
        case .owned:
            return repo.source == .owned || repo.source == .both
        case .pinned:
            return pinned.contains(repo.id)
        }
    }

    /// Score of a multi-word query against one repo; nil when any word fails
    /// to match. Every word must match somewhere (AND semantics). Fields are
    /// weighted: name/owner 4×, language and topics 2×, description 1×.
    public static func repoScore(query: String, repo: Repo) -> Int? {
        let words = query.lowercased()
            .split(separator: " ")
            .map(String.init)
        guard !words.isEmpty else { return 0 }

        var total = 0
        for word in words {
            var wordScore = 0
            var matched = false

            if let score = fuzzyScore(query: word, text: repo.nameWithOwner) {
                wordScore += score * 4
                matched = true
            }
            if let language = repo.language,
               let score = fuzzyScore(query: word, text: language) {
                wordScore += score * 2
                matched = true
            }
            let topics = repo.topics.joined(separator: " ")
            if let score = fuzzyScore(query: word, text: topics) {
                wordScore += score * 2
                matched = true
            }
            if let description = repo.description,
               let score = fuzzyScore(query: word, text: description) {
                wordScore += score
                matched = true
            }

            guard matched else { return nil }
            total += wordScore
        }
        return total
    }

    /// Case-insensitive subsequence score of a single word in a text.
    /// Returns nil when not every query character appears in order.
    public static func fuzzyScore(query: String, text: String) -> Int? {
        guard !query.isEmpty else { return 0 }
        let lowered = Array(text.lowercased())
        let original = Array(text)
        let separators: Set<Character> = ["-", "_", "/", ".", " ", "+", "&"]

        var searchFrom = 0
        var lastMatch: Int?
        var score = 0

        for queryChar in query.lowercased() {
            var found: Int?
            var index = searchFrom
            while index < lowered.count {
                if lowered[index] == queryChar {
                    found = index
                    break
                }
                index += 1
            }
            guard let matchIndex = found else { return nil }

            if matchIndex == 0 {
                score += 60 // start of text
            } else {
                let previous = original[matchIndex - 1]
                if separators.contains(previous) {
                    score += 40 // word boundary (e.g. "steipete/RepoBar")
                } else if previous.isLowercase && original[matchIndex].isUppercase {
                    score += 25 // camelCase split (e.g. "Repo|Bar")
                }
            }
            if let last = lastMatch, matchIndex == last + 1 {
                score += 30 // consecutive run
            }
            if let last = lastMatch {
                score -= min(matchIndex - last - 1, 10) // gap penalty
            }

            lastMatch = matchIndex
            searchFrom = matchIndex + 1
        }
        return score
    }
}
