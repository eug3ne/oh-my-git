import Testing
@testable import OhMyReposKit

struct SearchEngineTests {

    private func repo(
        _ name: String,
        id: String? = nil,
        stars: Int = 0,
        language: String? = nil,
        description: String? = nil,
        topics: [String] = [],
        source: Repo.Source = .starred
    ) -> Repo {
        Repo(
            id: id ?? name,
            nameWithOwner: name,
            description: description,
            stars: stars,
            language: language,
            topics: topics,
            url: "https://github.com/\(name)",
            sshUrl: "git@github.com:\(name).git",
            isPrivate: false,
            defaultBranch: "main",
            pushedAt: nil,
            source: source
        )
    }

    // MARK: - Sections

    @Test func emptyQueryShowsAllSortedByStars() {
        let sections = SearchEngine.sections(
            query: "   ",
            filter: .all,
            repos: [repo("a", stars: 1), repo("b", stars: 50)],
            pinned: []
        )
        #expect(sections.rest.map(\.nameWithOwner) == ["b", "a"])
        #expect(sections.pinned.isEmpty)
    }

    @Test func pinnedSectionSeparation() {
        let sections = SearchEngine.sections(
            query: "",
            filter: .all,
            repos: [repo("a"), repo("b")],
            pinned: ["a"]
        )
        #expect(sections.pinned.map(\.nameWithOwner) == ["a"])
        #expect(sections.rest.map(\.nameWithOwner) == ["b"])
    }

    @Test func pinnedFilter() {
        let sections = SearchEngine.sections(
            query: "",
            filter: .pinned,
            repos: [repo("a"), repo("b")],
            pinned: ["b"]
        )
        #expect(sections.pinned.map(\.nameWithOwner) == ["b"])
        #expect(sections.rest.isEmpty)
    }

    @Test func ownedFilterKeepsOwnedAndBoth() {
        let owned = repo("mine/app", source: .owned)
        let both = repo("shared/lib", source: .both)
        let starred = repo("other/tool", source: .starred)
        let sections = SearchEngine.sections(
            query: "",
            filter: .owned,
            repos: [owned, both, starred],
            pinned: []
        )
        #expect(Set(sections.rest.map(\.nameWithOwner)) == ["mine/app", "shared/lib"])
    }

    @Test func starredFilterKeepsStarredAndBoth() {
        let starred = repo("other/tool", source: .starred)
        let both = repo("shared/lib", source: .both)
        let owned = repo("mine/app", source: .owned)
        let sections = SearchEngine.sections(
            query: "",
            filter: .starred,
            repos: [starred, both, owned],
            pinned: []
        )
        #expect(Set(sections.rest.map(\.nameWithOwner)) == ["other/tool", "shared/lib"])
    }

    // MARK: - Ranking

    @Test func searchRanksNameMatchesAboveDescriptionMatches() {
        let exact = repo("steipete/RepoBar", stars: 100)
        let descOnly = repo("foo/bar", stars: 9_000, description: "a repobar-like clone")
        let none = repo("x/y", description: "unrelated")
        let sections = SearchEngine.sections(
            query: "repobar",
            filter: .all,
            repos: [none, descOnly, exact],
            pinned: []
        )
        #expect(sections.total == 2)
        #expect(sections.rest.first?.nameWithOwner == "steipete/RepoBar")
    }

    @Test func multiWordRequiresAllWords() {
        let target = repo("steipete/RepoBar", description: "Menu bar app", topics: ["macos"])
        #expect(SearchEngine.repoScore(query: "repobar menu", repo: target) != nil)
        #expect(SearchEngine.repoScore(query: "repobar zoom", repo: target) == nil)
    }

    @Test func searchMatchesLanguageAndTopics() {
        let target = repo("a/b", language: "Swift", description: "unrelated text", topics: ["menubar"])
        #expect(SearchEngine.repoScore(query: "sw", repo: target) != nil)
        #expect(SearchEngine.repoScore(query: "mb", repo: target) != nil)
    }

    @Test func pinnedMatchesStayInPinnedSectionWhileSearching() {
        let sections = SearchEngine.sections(
            query: "repobar",
            filter: .all,
            repos: [repo("steipete/RepoBar"), repo("x/y", description: "nothing")],
            pinned: ["steipete/RepoBar"]
        )
        #expect(sections.pinned.map(\.nameWithOwner) == ["steipete/RepoBar"])
        #expect(sections.rest.isEmpty)
    }

    // MARK: - Fuzzy scoring

    @Test func caseInsensitiveSubsequence() {
        let score = SearchEngine.fuzzyScore(query: "rb", text: "RepoBar")
        #expect(score != nil)
        #expect((score ?? 0) > 0)
    }

    @Test func noMatchReturnsNil() {
        #expect(SearchEngine.fuzzyScore(query: "zzz", text: "RepoBar") == nil)
    }

    @Test func prefixBeatsLaterMatch() {
        let prefix = SearchEngine.fuzzyScore(query: "re", text: "RepoBar")
        let later = SearchEngine.fuzzyScore(query: "re", text: "garden")
        #expect(prefix != nil)
        #expect(later != nil)
        #expect(prefix! > later!)
    }

    @Test func camelCaseBoundaryBeatsMidWord() {
        let camel = SearchEngine.fuzzyScore(query: "bar", text: "RepoBar")
        let midWord = SearchEngine.fuzzyScore(query: "bar", text: "abracadabra")
        #expect(camel != nil)
        #expect(midWord != nil)
        #expect(camel! > midWord!)
    }

    @Test func emptyQueryScoresZero() {
        #expect(SearchEngine.fuzzyScore(query: "", text: "anything") == 0)
    }

    @Test func consecutiveRunBeatsScattered() {
        let consecutive = SearchEngine.fuzzyScore(query: "ab", text: "abzz")
        let scattered = SearchEngine.fuzzyScore(query: "ab", text: "azb")
        #expect(consecutive != nil)
        #expect(scattered != nil)
        #expect(consecutive! > scattered!)
    }

    // MARK: - Language filter & sort

    @Test func languageFilterNarrowsResults() {
        let swiftRepo = repo("a/swift", language: "Swift")
        let pythonRepo = repo("b/python", language: "Python")
        let noneRepo = repo("c/none", language: nil)
        let sections = SearchEngine.sections(
            query: "",
            filter: .all,
            repos: [swiftRepo, pythonRepo, noneRepo],
            pinned: [],
            language: "Swift"
        )
        #expect(sections.rest.map(\.nameWithOwner) == ["a/swift"])
    }

    @Test func languageFilterCombinesWithSearch() {
        let swiftRepo = repo("app/swiftui", language: "Swift", description: "app")
        let pythonRepo = repo("app/flask", language: "Python", description: "app")
        let sections = SearchEngine.sections(
            query: "app",
            filter: .all,
            repos: [swiftRepo, pythonRepo],
            pinned: [],
            language: "Swift"
        )
        #expect(sections.rest.map(\.nameWithOwner) == ["app/swiftui"])
    }

    @Test func sortByStarsFalseKeepsNaturalOrder() {
        let sections = SearchEngine.sections(
            query: "",
            filter: .all,
            repos: [repo("a", stars: 1), repo("b", stars: 50)],
            pinned: [],
            sortByStars: false
        )
        #expect(sections.rest.map(\.nameWithOwner) == ["a", "b"])
    }

    @Test func sortByStarsDefaultSortsByStars() {
        let sections = SearchEngine.sections(
            query: "",
            filter: .all,
            repos: [repo("a", stars: 1), repo("b", stars: 50)],
            pinned: []
        )
        #expect(sections.rest.map(\.nameWithOwner) == ["b", "a"])
    }
}
