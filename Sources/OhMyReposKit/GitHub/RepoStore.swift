import Foundation

/// Snapshot written to Application Support; loaded on launch so the popover
/// renders instantly and works offline. Quota and cooldown state survive
/// restarts, RepoBar-style; pinned ids ride along so the widget can show
/// the same pins.
struct CacheFile: Codable {
    let login: String
    let syncedAt: Double // timeIntervalSince1970
    let repos: [Repo]
    var quota: RateLimitSnapshot?
    var cooldownUntil: Double? // timeIntervalSince1970
    var pinned: [String]?
}

final class RepoStore {
    private let directory: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        directory = (base ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("oh-my-repos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private var fileURL: URL {
        directory.appendingPathComponent("cache.json")
    }

    func load() -> CacheFile? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(CacheFile.self, from: data)
    }

    func save(_ cache: CacheFile) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(cache) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
