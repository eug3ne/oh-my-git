import SwiftUI
import WidgetKit

// MARK: - Snapshot of the host app's shared cache

private struct WidgetRepo: Codable {
    let id: String
    let nameWithOwner: String
    let stars: Int
    let source: String
    let url: String
}

private struct WidgetCache: Codable {
    let login: String
    let syncedAt: Double
    let repos: [WidgetRepo]
    let pinned: [String]?
}

private struct FeaturedRepo: Identifiable {
    let nameWithOwner: String
    let stars: Int
    var id: String { nameWithOwner }
}

private struct Snapshot {
    let login: String
    let total: Int
    let starred: Int
    let owned: Int
    let featured: [FeaturedRepo]
    let lastSync: Date

    /// Plausible demo data for the widget gallery placeholder.
    static let sample = Snapshot(
        login: "eug3ne",
        total: 1_239,
        starred: 1_216,
        owned: 23,
        featured: [
            FeaturedRepo(nameWithOwner: "steipete/RepoBar", stars: 2_200),
            FeaturedRepo(nameWithOwner: "eug3ne/oh-my-git", stars: 42),
            FeaturedRepo(nameWithOwner: "apple/swift-syntax", stars: 3_100),
            FeaturedRepo(nameWithOwner: "pointfreeco/swift-composable-architecture", stars: 12_500)
        ],
        lastSync: Date()
    )
}

/// Reads the host app's cache.json (same machine, no sandbox → plain file
/// read; no App Group needed for this distribution model).
private func loadSnapshot() -> Snapshot? {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory
    let file = base.appendingPathComponent("oh-my-repos/cache.json")
    guard let data = try? Data(contentsOf: file),
          let cache = try? JSONDecoder().decode(WidgetCache.self, from: data),
          !cache.repos.isEmpty else { return nil }

    let pinned = Set(cache.pinned ?? [])
    // Pinned repos first; fall back to the starriest repos until the user
    // pins something.
    let candidates = pinned.isEmpty
        ? cache.repos.sorted { $0.stars > $1.stars }
        : cache.repos.filter { pinned.contains($0.id) }.sorted { $0.stars > $1.stars }

    return Snapshot(
        login: cache.login,
        total: cache.repos.count,
        starred: cache.repos.filter { $0.source != "owned" }.count,
        owned: cache.repos.filter { $0.source != "starred" }.count,
        featured: candidates.prefix(4).map { FeaturedRepo(nameWithOwner: $0.nameWithOwner, stars: $0.stars) },
        lastSync: Date(timeIntervalSince1970: cache.syncedAt)
    )
}

// MARK: - Timeline

private struct RepoEntry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
}

private struct RepoProvider: TimelineProvider {
    func placeholder(in context: Context) -> RepoEntry {
        RepoEntry(date: .distantPast, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (RepoEntry) -> Void) {
        completion(RepoEntry(date: Date(), snapshot: loadSnapshot() ?? .sample))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<RepoEntry>) -> Void) {
        let entry = RepoEntry(date: Date(), snapshot: loadSnapshot())
        // The host app reloads on sync/pin changes; this is the fallback
        // cadence if it never runs.
        completion(Timeline(
            entries: [entry],
            policy: .after(Date().addingTimeInterval(30 * 60))
        ))
    }
}

// MARK: - Views

private var widgetBackground: some View {
    LinearGradient(
        colors: [Color.accentColor.opacity(0.10), Color.clear],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

private struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "star.circle")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("Open oh-my-repos\nand connect to sync")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SmallWidgetView: View {
    let entry: RepoEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                VStack(alignment: .leading, spacing: 2) {
                    Text("oh-my-repos")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("\(snapshot.total)")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.primary)
                    Text("repos synced")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text("★ \(snapshot.starred) · own \(snapshot.owned)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("updated \(snapshot.lastSync.formatted(.relative(presentation: .named)))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .widgetURL(URL(string: "https://github.com/\(snapshot.login)"))
            } else {
                EmptyStateView()
                    .widgetURL(URL(string: "https://github.com"))
            }
        }
        .containerBackground(for: .widget) { widgetBackground }
    }
}

private struct MediumWidgetView: View {
    let entry: RepoEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, !snapshot.featured.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("oh-my-repos")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("@\(snapshot.login) · \(snapshot.total) repos")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    ForEach(snapshot.featured) { repo in
                        HStack(spacing: 6) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 7))
                                .foregroundStyle(.orange)
                            Text(repo.nameWithOwner)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text("★ \(repo.stars)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Text("updated \(snapshot.lastSync.formatted(.relative(presentation: .named)))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .widgetURL(URL(string: "https://github.com/\(snapshot.login)"))
            } else if entry.snapshot != nil {
                VStack(alignment: .leading) {
                    Text("No repos synced yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Hit Refresh in oh-my-repos.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                EmptyStateView()
                    .widgetURL(URL(string: "https://github.com"))
            }
        }
        .containerBackground(for: .widget) { widgetBackground }
    }
}

private struct RepoWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    var entry: RepoEntry

    var body: some View {
        switch family {
        case .systemMedium:
            MediumWidgetView(entry: entry)
        default:
            SmallWidgetView(entry: entry)
        }
    }
}

// MARK: - Widget

struct OhMyReposWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OhMyReposRepoWidget", provider: RepoProvider()) { entry in
            RepoWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("oh-my-repos")
        .description("Your starred and owned GitHub repos at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct OhMyReposWidgetBundle: WidgetBundle {
    var body: some Widget {
        OhMyReposWidget()
    }
}
