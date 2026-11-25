import Foundation

/// Central state for the app: connection, synced repos, cache, search, pins.
@MainActor
public final class AppModel: ObservableObject {
    public enum SyncState {
        case idle
        case syncing
        case failed(String)
    }

    @Published public private(set) var hasToken: Bool
    @Published public private(set) var login: String?
    @Published public private(set) var repos: [Repo] = []
    @Published public private(set) var lastSync: Date?
    @Published public private(set) var syncState: SyncState = .idle
    @Published public private(set) var quota: RateLimitSnapshot?
    @Published public private(set) var cooldownUntil: Date?
    /// Live progress while a sync runs, e.g. "starred · page 5 · 500 repos".
    @Published public private(set) var syncProgress: String?
    /// Stats line for the last completed sync.
    @Published public private(set) var lastSyncStats: String?

    // Milestone 3: search, filter, selection, pins.
    @Published public var searchText = ""
    @Published public var filter: RepoFilter = .all
    @Published public var selectedRepoID: String?
    @Published public var pinnedIDs: Set<String> = []
    /// Bumped whenever the popover opens so the view can focus the search field.
    @Published public private(set) var focusSearchTick = 0

    public private(set) var lastError: (any Error)?
    private let store = RepoStore()
    private var client: GitHubClient?
    private var hasAttemptedQuotaBootstrap = false
    /// The last fully synced list — persisted to disk. Never a partial one.
    private var lastGoodRepos: [Repo] = []
    private static let pinnedDefaultsKey = "pinnedRepoIDs"

    public init() {
        hasToken = KeychainStore.loadToken() != nil
        pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: Self.pinnedDefaultsKey) ?? [])
        if let cache = store.load() {
            login = cache.login
            lastSync = Date(timeIntervalSince1970: cache.syncedAt)
            repos = cache.repos
            lastGoodRepos = cache.repos
            quota = cache.quota
            cooldownUntil = cache.cooldownUntil.flatMap {
                $0 > 0 ? Date(timeIntervalSince1970: $0) : nil
            }
        }
    }

    // MARK: - Derived

    /// Active rate-limit pause, if any.
    public var pausedUntil: Date? {
        guard let until = cooldownUntil, until > Date() else { return nil }
        return until
    }

    /// Compact API budget line for the connected view.
    public var apiStatusText: String? {
        guard let quota, let remaining = quota.remaining else { return nil }
        var text = "GraphQL "
        if let limit = quota.limit {
            text += "\(remaining)/\(limit) points"
        } else {
            text += "\(remaining) points left"
        }
        if let reset = quota.reset, reset > Date() {
            text += " · resets \(reset.formatted(date: .omitted, time: .shortened))"
        }
        return text
    }

    // MARK: - Search state

    /// Called whenever the popover opens: fresh search box, fresh selection.
    public func handlePopoverOpened() {
        searchText = ""
        selectedRepoID = nil
        focusSearchTick += 1
    }

    public func togglePin(_ repoID: String) {
        if pinnedIDs.contains(repoID) {
            pinnedIDs.remove(repoID)
        } else {
            pinnedIDs.insert(repoID)
        }
        UserDefaults.standard.set(Array(pinnedIDs), forKey: Self.pinnedDefaultsKey)
    }

    // MARK: - Actions

    public func connect(token: String) async {
        do {
            try KeychainStore.saveToken(token)
        } catch {
            syncState = .failed(error.localizedDescription)
            return
        }
        hasToken = true
        client = GitHubClient(token: token)
        quota = nil
        cooldownUntil = nil
        hasAttemptedQuotaBootstrap = false
        await sync()

        // A rejected token goes straight back to the connect screen with a hint.
        if let error = lastError as? GitHubError, case .invalidToken = error {
            disconnect()
            syncState = .failed("GitHub rejected that token (401) — create a new one and paste it again.")
        }
    }

    public func disconnect() {
        try? KeychainStore.deleteToken()
        store.clear()
        client = nil
        hasToken = false
        login = nil
        repos = []
        lastGoodRepos = []
        lastSync = nil
        quota = nil
        cooldownUntil = nil
        syncProgress = nil
        lastSyncStats = nil
        lastError = nil
        syncState = .idle
    }

    /// RepoBar-style auto refresh: only when stale, never while paused, and
    /// at most one bootstrap sync to establish the quota snapshot.
    public func refreshIfStale() async {
        guard hasToken else { return }
        guard !isSyncing else { return }
        if let until = cooldownUntil, until > Date() { return }
        let stale = lastSync.map { Date().timeIntervalSince($0) > 15 * 60 } ?? true
        let quotaMissing = quota == nil && !hasAttemptedQuotaBootstrap
        if stale || quotaMissing {
            hasAttemptedQuotaBootstrap = true
            await sync()
        }
    }

    public func sync() async {
        guard let token = KeychainStore.loadToken() else {
            hasToken = false
            return
        }
        let activeClient: GitHubClient
        if let client {
            activeClient = client
        } else {
            activeClient = GitHubClient(token: token, seed: quota, seedCooldownUntil: cooldownUntil)
            client = activeClient
        }

        // Stream partial results into the UI as pages land. The final,
        // deduped assignment below makes the list authoritative.
        activeClient.onProgress = { [weak self] progress in
            guard let self else { return }
            self.syncProgress = "Syncing \(progress.stage) · page \(progress.pages) · \(progress.repos) repos"
            if progress.stage == "starred" {
                self.repos = progress.partial
            }
        }

        let startedAt = Date()
        syncState = .syncing
        do {
            let result = try await activeClient.fetchRepos()
            let now = Date()
            repos = result.repos
            lastGoodRepos = result.repos
            login = result.login
            lastSync = now
            lastError = nil
            syncState = .idle
            syncProgress = nil
            quota = activeClient.quota
            cooldownUntil = activeClient.blockedUntil
            lastSyncStats = "\(result.repos.count) repos · \(result.requestCount) requests · \(String(format: "%.1f", now.timeIntervalSince(startedAt)))s"
            persist()
        } catch {
            // Stale-safe: the cached list stays; only state and errors update.
            lastError = error
            syncProgress = nil
            quota = activeClient.quota
            if let githubError = error as? GitHubError, case let .rateLimited(until) = githubError {
                cooldownUntil = until
            } else {
                cooldownUntil = activeClient.blockedUntil
            }
            syncState = .failed(briefMessage(for: error))
            persist()
        }
    }

    // MARK: - Helpers

    private var isSyncing: Bool {
        if case .syncing = syncState { return true }
        return false
    }

    /// Persists the last *good* list — never a partial streamed one — plus
    /// quota and cooldown state so they survive restarts.
    private func persist() {
        guard let login, let lastSync else { return }
        store.save(CacheFile(
            login: login,
            syncedAt: lastSync.timeIntervalSince1970,
            repos: lastGoodRepos,
            quota: quota,
            cooldownUntil: cooldownUntil.map { $0.timeIntervalSince1970 }
        ))
    }

    private func briefMessage(for error: any Error) -> String {
        if let githubError = error as? GitHubError {
            return githubError.errorDescription ?? "GitHub error"
        }
        return error.localizedDescription
    }
}
