import Foundation

/// One cached REST response: the ETag to revalidate and the body GitHub
/// sends no body on 304, so we must keep our copy.
struct EtagEntry: Codable {
    let etag: String
    let body: String
    let fetchedAt: Double // timeIntervalSince1970
}

/// Per-page ETag/body cache for the GitHub REST endpoints. Serves
/// `304 Not Modified` responses from disk, which GitHub answers without
/// deducting rate-limit budget.
final class EtagStore {
    private var entries: [String: EtagEntry] = [:]
    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let directory = (base ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("oh-my-repos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("etag-cache.json")

        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([String: EtagEntry].self, from: data) {
            entries = stored
        }
    }

    func etag(for key: String) -> String? {
        entries[key]?.etag
    }

    func body(for key: String) -> String? {
        entries[key]?.body
    }

    func save(key: String, etag: String, body: String) {
        entries[key] = EtagEntry(
            etag: etag,
            body: body,
            fetchedAt: Date().timeIntervalSince1970
        )
    }

    /// Writes the in-memory entries to disk; called once per sync.
    func flush() {
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func clear() {
        entries = [:]
        try? FileManager.default.removeItem(at: fileURL)
    }
}
