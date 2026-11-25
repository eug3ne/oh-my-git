import Foundation

/// Central state for the app: connection, synced repos, cache.
@MainActor
final class AppModel: ObservableObject {
    enum SyncState {
        case idle
        case syncing
        case failed(String)
    }

    @Published private(set) var hasToken: Bool
    @Published private(set) var login: String?
    @Published private(set) var repos: [Repo] = []
    @Published private(set) var lastSync: Date?
    @Published private(set) var syncState: SyncState = .idle

    private(set) var lastError: (any Error)?
    private let store = RepoStore()

    init() {
        hasToken = KeychainStore.loadToken() != nil
        if let cache = store.load() {
            login = cache.login
            lastSync = Date(timeIntervalSince1970: cache.syncedAt)
            repos = cache.repos
        }
    }

    // MARK: - Derived

    var starredCount: Int {
        repos.filter { $0.source == .starred || $0.source == .both }.count
    }

    var ownedCount: Int {
        repos.filter { $0.source == .owned || $0.source == .both }.count
    }

    /// Small proof-of-life preview until Milestone 3 brings the searchable list.
    var topRepos: [Repo] {
        Array(repos.sorted { $0.stars > $1.stars }.prefix(5))
    }

    // MARK: - Actions

    func connect(token: String) async {
        do {
            try KeychainStore.saveToken(token)
        } catch {
            syncState = .failed(error.localizedDescription)
            return
        }
        hasToken = true
        await sync()

        // A rejected token goes straight back to the connect screen with a hint.
        if let error = lastError as? GitHubError, case .invalidToken = error {
            disconnect()
            syncState = .failed("GitHub rejected that token (401) — create a new one and paste it again.")
        }
    }

    func disconnect() {
        try? KeychainStore.deleteToken()
        store.clear()
        hasToken = false
        login = nil
        repos = []
        lastSync = nil
        lastError = nil
        syncState = .idle
    }

    func refreshIfStale() async {
        guard hasToken else { return }
        guard !isSyncing else { return }
        let stale = lastSync.map { Date().timeIntervalSince($0) > 15 * 60 } ?? true
        if stale {
            await sync()
        }
    }

    func sync() async {
        guard let token = KeychainStore.loadToken() else {
            hasToken = false
            return
        }
        syncState = .syncing
        do {
            let result = try await GitHubClient(token: token).fetchRepos()
            let now = Date()
            repos = result.repos
            login = result.login
            lastSync = now
            lastError = nil
            syncState = .idle
            store.save(CacheFile(login: result.login, syncedAt: now.timeIntervalSince1970, repos: result.repos))
        } catch {
            lastError = error
            syncState = .failed(briefMessage(for: error))
        }
    }

    private var isSyncing: Bool {
        if case .syncing = syncState { return true }
        return false
    }

    private func briefMessage(for error: any Error) -> String {
        if let githubError = error as? GitHubError {
            return githubError.errorDescription ?? "GitHub error"
        }
        return error.localizedDescription
    }
}
