import AppKit
import Foundation
import ServiceManagement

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

    // Milestone 4: quick actions.
    /// Foreground action in flight (e.g. "Cloning steipete/RepoBar…"); nil when idle.
    @Published public private(set) var activity: String?
    /// Feedback for the last completed action, shown in the footer.
    @Published public private(set) var lastActionMessage: String?
    @Published public private(set) var lastActionError: String?
    @Published public var clonedIDs: Set<String> = []

    // Milestone 5: settings (persisted in UserDefaults via didSet).
    @Published public var cloneFolder: String {
        didSet { UserDefaults.standard.set(cloneFolder, forKey: Self.cloneFolderKey) }
    }
    @Published public var shallowClone: Bool {
        didSet { UserDefaults.standard.set(shallowClone, forKey: Self.shallowCloneKey) }
    }
    @Published public var refreshIntervalMinutes: Int {
        didSet { UserDefaults.standard.set(refreshIntervalMinutes, forKey: Self.refreshIntervalKey) }
    }
    @Published public var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do {
                if launchAtLogin {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                launchAtLoginError = nil
            } catch {
                launchAtLogin = !launchAtLogin // revert; didSet guard breaks the loop
                launchAtLoginError = error.localizedDescription
            }
        }
    }
    @Published public private(set) var hotKeyCode: UInt32
    @Published public private(set) var hotKeyModifiers: UInt32
    @Published public private(set) var launchAtLoginError: String?

    // Milestone 3: search, filter, selection, pins.
    @Published public var searchText = ""
    @Published public var filter: RepoFilter = .all
    /// Primary-language quick filter (nil = all languages).
    @Published public var languageFilter: String?
    /// Idle-list ordering: stars descending when true, natural sync order otherwise.
    @Published public var sortByStars: Bool {
        didSet { UserDefaults.standard.set(sortByStars, forKey: Self.sortByStarsKey) }
    }
    @Published public var selectedRepoID: String?
    @Published public var pinnedIDs: Set<String> = []
    /// Bumped whenever the popover opens so the view can focus the search field.
    @Published public private(set) var focusSearchTick = 0

    public private(set) var lastError: (any Error)?
    private let store = RepoStore()
    private let etagStore = EtagStore()
    private var client: GitHubClient?
    private var hasAttemptedQuotaBootstrap = false
    /// The last fully synced list — persisted to disk. Never a partial one.
    private var lastGoodRepos: [Repo] = []
    private static let pinnedDefaultsKey = "pinnedRepoIDs"
    private static let clonedDefaultsKey = "clonedRepoIDs"
    private static let cloneFolderKey = "cloneFolder"
    private static let shallowCloneKey = "shallowClone"
    private static let refreshIntervalKey = "refreshIntervalMinutes"
    private static let hotKeyCodeKey = "hotKeyCode"
    private static let hotKeyModifiersKey = "hotKeyModifiers"
    private static let sortByStarsKey = "sortByStars"

    public init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Self.cloneFolderKey: CloneService.defaultRoot.path,
            Self.shallowCloneKey: false,
            Self.refreshIntervalKey: 15,
            Self.hotKeyCodeKey: 49, // kVK_ANSI_Space
            Self.hotKeyModifiersKey: Int(HotKeyModifier.command | HotKeyModifier.shift),
            Self.sortByStarsKey: true,
        ])

        cloneFolder = defaults.string(forKey: Self.cloneFolderKey) ?? CloneService.defaultRoot.path
        shallowClone = defaults.bool(forKey: Self.shallowCloneKey)
        refreshIntervalMinutes = defaults.integer(forKey: Self.refreshIntervalKey)
        hotKeyCode = UInt32(max(defaults.integer(forKey: Self.hotKeyCodeKey), 1))
        hotKeyModifiers = UInt32(max(defaults.integer(forKey: Self.hotKeyModifiersKey), 0))
        sortByStars = defaults.bool(forKey: Self.sortByStarsKey)
        launchAtLogin = SMAppService.mainApp.status == .enabled

        hasToken = KeychainStore.loadToken() != nil
        pinnedIDs = Set(UserDefaults.standard.stringArray(forKey: Self.pinnedDefaultsKey) ?? [])
        clonedIDs = Set(UserDefaults.standard.stringArray(forKey: Self.clonedDefaultsKey) ?? [])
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
        startAutoRefreshLoop()
    }

    // MARK: - Derived

    /// Distinct primary languages across the synced repos, for the
    /// Framework dropdown.
    public var availableLanguages: [String] {
        var seen = Set<String>()
        var languages: [String] = []
        for repo in repos {
            if let language = repo.language, !language.isEmpty, !seen.contains(language) {
                seen.insert(language)
                languages.append(language)
            }
        }
        return languages.sorted()
    }

    /// Active rate-limit pause, if any.
    public var pausedUntil: Date? {
        guard let until = cooldownUntil, until > Date() else { return nil }
        return until
    }

    /// Compact API budget line for the connected view.
    public var apiStatusText: String? {
        guard let quota, let remaining = quota.remaining else { return nil }
        let resource = (quota.resource ?? "api").capitalized
        var text = "\(resource) \(remaining)"
        if let limit = quota.limit {
            text += "/\(limit) requests"
        } else {
            text += " requests left"
        }
        if let reset = quota.reset, reset > Date() {
            text += " · resets \(reset.formatted(date: .omitted, time: .shortened))"
        }
        return text
    }

    /// Clone folder with ~ abbreviation for display.
    public var cloneFolderDisplay: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return cloneFolder.hasPrefix(home)
            ? "~" + cloneFolder.dropFirst(home.count)
            : cloneFolder
    }

    /// Human-readable global hotkey, e.g. "⌘⇧Space".
    public var hotKeyLabel: String {
        HotKeyFormatter.label(keyCode: hotKeyCode, modifiers: hotKeyModifiers)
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
        // Keep the shared cache (and the widget) in sync with pins.
        persist()
        WidgetReloader.reload()
    }

    // MARK: - Hotkey (Milestone 5)

    /// Called by the settings hotkey recorder.
    public func setHotkey(keyCode: UInt32, modifiers: UInt32) {
        hotKeyCode = keyCode
        hotKeyModifiers = modifiers
        UserDefaults.standard.set(Int(keyCode), forKey: Self.hotKeyCodeKey)
        UserDefaults.standard.set(Int(modifiers), forKey: Self.hotKeyModifiersKey)
        NotificationCenter.default.post(name: .hotkeySettingsChanged, object: nil)
    }

    // MARK: - Quick actions (Milestone 4)

    /// Copies the repo's HTTPS (or SSH) clone URL to the pasteboard.
    public func copyURL(_ repo: Repo, ssh: Bool) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(ssh ? repo.sshUrl : repo.url, forType: .string)
        lastActionMessage = "Copied \(ssh ? "SSH" : "HTTPS") URL — \(repo.nameWithOwner)"
        lastActionError = nil
    }

    /// Opens the repo's default-branch archive in the browser (logged-in
    /// GitHub session handles private repos too).
    public func downloadZIP(_ repo: Repo) {
        guard let zipURL = URL(string: "\(repo.url)/archive/HEAD.zip") else { return }
        NSWorkspace.shared.open(zipURL)
        lastActionMessage = "Downloading \(repo.nameWithOwner) ZIP…"
        lastActionError = nil
    }

    /// Clones into the configured folder; reveals in Finder and notifies on
    /// completion. Already-cloned repos are just revealed.
    public func cloneRepo(_ repo: Repo) async {
        do {
            let root = URL(fileURLWithPath: cloneFolder, isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let destination = CloneService.destination(for: repo, root: root)

            if FileManager.default.fileExists(atPath: destination.path) {
                markCloned(repo.id)
                NSWorkspace.shared.activateFileViewerSelecting([destination])
                lastActionMessage = "\(repo.nameWithOwner) is already cloned — revealed in Finder"
                lastActionError = nil
                return
            }

            activity = "Cloning \(repo.nameWithOwner)…"
            let cloned = try await CloneService.clone(repo, into: destination, shallow: shallowClone)
            activity = nil
            markCloned(repo.id)

            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let displayPath = destination.path.hasPrefix(home)
                ? "~" + destination.path.dropFirst(home.count)
                : destination.path

            lastActionMessage = "Cloned \(repo.nameWithOwner) → \(displayPath)"
            lastActionError = nil
            NSWorkspace.shared.activateFileViewerSelecting([cloned])
            Notifier.send(title: "Cloned \(repo.nameWithOwner)", body: displayPath)
        } catch {
            activity = nil
            lastActionError = "Clone failed: \(error.localizedDescription)"
        }
    }

    /// Reveals the cloned folder in Finder, if it exists locally.
    public func revealCloned(_ repo: Repo) {
        let root = URL(fileURLWithPath: cloneFolder, isDirectory: true)
        let destination = CloneService.destination(for: repo, root: root)
        if FileManager.default.fileExists(atPath: destination.path) {
            markCloned(repo.id)
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        }
    }

    private func markCloned(_ repoID: String) {
        guard !clonedIDs.contains(repoID) else { return }
        clonedIDs.insert(repoID)
        UserDefaults.standard.set(Array(clonedIDs), forKey: Self.clonedDefaultsKey)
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
        etagStore.clear() // a new token can mean a different account
        client = GitHubClient(token: token, etagStore: etagStore)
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
        etagStore.clear()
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
        activity = nil
        lastActionMessage = nil
        lastActionError = nil
        lastError = nil
        syncState = .idle
        WidgetReloader.reload()
    }

    /// RepoBar-style auto refresh: only when stale, never while paused, and
    /// at most one bootstrap sync to establish the quota snapshot.
    public func refreshIfStale() async {
        guard hasToken else { return }
        guard !isSyncing else { return }
        if let until = cooldownUntil, until > Date() { return }
        let interval = TimeInterval(max(refreshIntervalMinutes, 5)) * 60
        let stale = lastSync.map { Date().timeIntervalSince($0) > interval } ?? true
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
            activeClient = GitHubClient(token: token, etagStore: etagStore, seed: quota, seedCooldownUntil: cooldownUntil)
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
            lastSyncStats = "\(result.repos.count) repos · \(result.requestCount) requests · \(result.unchangedCount) unchanged · \(String(format: "%.1f", now.timeIntervalSince(startedAt)))s"
            persist()
            WidgetReloader.reload()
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

    /// Keeps data fresh even when the popover is never opened: ticks every
    /// 5 minutes and re-syncs when the cache is older than the interval.
    private func startAutoRefreshLoop() {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard let self, self.hasToken else { continue }
                await self.refreshIfStale()
            }
        }
    }

    private var isSyncing: Bool {
        if case .syncing = syncState { return true }
        return false
    }

    /// Persists the last *good* list — never a partial streamed one — plus
    /// quota, cooldown, and pinned state so they survive restarts and the
    /// widget can read them.
    private func persist() {
        guard let login, let lastSync else { return }
        store.save(CacheFile(
            login: login,
            syncedAt: lastSync.timeIntervalSince1970,
            repos: lastGoodRepos,
            quota: quota,
            cooldownUntil: cooldownUntil.map { $0.timeIntervalSince1970 },
            pinned: Array(pinnedIDs)
        ))
    }

    private func briefMessage(for error: any Error) -> String {
        if let githubError = error as? GitHubError {
            return githubError.errorDescription ?? "GitHub error"
        }
        return error.localizedDescription
    }
}
