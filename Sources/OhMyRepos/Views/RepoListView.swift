import AppKit
import OhMyReposKit
import SwiftUI

/// The repo list: fuzzy search, scope filter, **paginated 5 rows at a
/// time**, keyboard-first navigation (↑↓ select and flip pages, ⏎ open,
/// ⌥⏎ clone, ⌘C copy URL, ⇧⌘C copy SSH, ⌘P pin, Esc reset).
struct RepoListView: View {
    @ObservedObject var model: AppModel
    @FocusState private var searchFocused: Bool
    @State private var page = 1

    /// Rows per page (user-requested).
    private let pageSize = 5

    var body: some View {
        let sections = SearchEngine.sections(
            query: model.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            filter: model.filter,
            repos: model.repos,
            pinned: model.pinnedIDs,
            language: model.languageFilter,
            sortByStars: model.sortByStars
        )
        let flat = sections.pinned + sections.rest
        let pageCount = max(1, (flat.count + pageSize - 1) / pageSize)
        let safePage = min(page, pageCount)
        let start = (safePage - 1) * pageSize
        let rows = Array(flat[start..<min(start + pageSize, flat.count)])

        VStack(spacing: 8) {
            searchField
            filterRow(matchCount: sections.total)
            listContent(rows: rows, safePage: safePage, pageCount: pageCount, total: flat.count)
        }
        .onChange(of: model.searchText) { _, _ in
            page = 1
        }
        .onChange(of: model.filter) { _, _ in
            page = 1
        }
        .onChange(of: model.languageFilter) { _, _ in
            page = 1
        }
        .onChange(of: model.sortByStars) { _, _ in
            page = 1
        }
    }

    private var flatRepos: [Repo] {
        let sections = SearchEngine.sections(
            query: model.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            filter: model.filter,
            repos: model.repos,
            pinned: model.pinnedIDs,
            language: model.languageFilter,
            sortByStars: model.sortByStars
        )
        return sections.pinned + sections.rest
    }

    private var selectedRepo: Repo? {
        guard let id = model.selectedRepoID else { return nil }
        return flatRepos.first { $0.id == id }
    }

    private var isSyncing: Bool {
        if case .syncing = model.syncState { return true }
        return false
    }

    // MARK: - Search field

    private var searchField: some View {
        TextField("Search \(model.repos.count) repos…", text: $model.searchText)
            .textFieldStyle(.roundedBorder)
            .focused($searchFocused)
            .onAppear { searchFocused = true }
            .onChange(of: model.focusSearchTick) { _, _ in
                searchFocused = true
                page = 1
            }
            .onKeyPress(.downArrow) {
                moveSelection(1)
                return .handled
            }
            .onKeyPress(.upArrow) {
                moveSelection(-1)
                return .handled
            }
            .onKeyPress(.escape) {
                handleEscape()
                return .handled
            }
            .onKeyPress { press in
                if press.key == .return {
                    if press.modifiers.contains(.option) {
                        cloneSelected()
                    } else {
                        openSelected()
                    }
                    return .handled
                }
                if press.characters == "c", press.modifiers.contains(.command) {
                    // No row selected → let ⌘C copy the search text as usual.
                    guard let repo = selectedRepo else { return .ignored }
                    model.copyURL(repo, ssh: press.modifiers.contains(.shift))
                    return .handled
                }
                if press.characters == "p", press.modifiers.contains(.command) {
                    togglePinSelected()
                    return .handled
                }
                return .ignored
            }
    }

    // MARK: - Quick filters (click-activated chips + language dropdown)

    private func filterRow(matchCount: Int) -> some View {
        HStack(spacing: 6) {
            filterChip("All", active: model.filter == .all) {
                model.filter = .all
            }
            filterChip("Star", systemImage: "star.fill", active: model.filter == .starred) {
                model.filter = .starred
            }

            languageMenu

            filterChip("Sort by Stars", systemImage: "star", active: model.sortByStars) {
                model.sortByStars.toggle()
            }

            Spacer(minLength: 4)

            Text(matchCount == model.repos.count && model.searchText.isEmpty && model.languageFilter == nil
                 ? "\(model.repos.count) repos"
                 : "\(matchCount) of \(model.repos.count)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func filterChip(
        _ title: String,
        systemImage: String? = nil,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .font(.caption)
            .foregroundStyle(active ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(active ? Color.accentColor : Color.primary.opacity(0.08))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// "Framework ▾": dropdown of every primary language present in the
    /// synced repos; picking one filters the list, checkmark marks the
    /// active selection, "All Languages" clears it.
    private var languageMenu: some View {
        Menu {
            Button {
                model.languageFilter = nil
            } label: {
                if model.languageFilter == nil {
                    Label("All Languages", systemImage: "checkmark")
                } else {
                    Text("All Languages")
                }
            }
            Divider()
            ForEach(model.availableLanguages, id: \.self) { language in
                Button {
                    model.languageFilter = language
                } label: {
                    if model.languageFilter == language {
                        Label(language, systemImage: "checkmark")
                    } else {
                        Text(language)
                    }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Text(model.languageFilter ?? "Framework")
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(model.languageFilter != nil ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(model.languageFilter != nil ? Color.accentColor : Color.primary.opacity(0.08))
            )
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(maxWidth: 130)
    }

    // MARK: - Paginated list

    @ViewBuilder
    private func listContent(rows: [Repo], safePage: Int, pageCount: Int, total: Int) -> some View {
        if total == 0 {
            VStack(spacing: 4) {
                if model.repos.isEmpty {
                    if isSyncing {
                        Text(model.syncProgress ?? "Syncing your repositories…")
                    } else {
                        Text("Not synced yet — hit Refresh.")
                    }
                } else {
                    Text("No matches")
                    Text("Try another search or filter.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            VStack(spacing: 2) {
                ForEach(rows) { repo in
                    row(repo, pinned: model.pinnedIDs.contains(repo.id))
                }
                pageBar(
                    safePage: safePage,
                    pageCount: pageCount,
                    total: total,
                    start: (safePage - 1) * pageSize + 1,
                    end: (safePage - 1) * pageSize + rows.count
                )
            }
            // Absorb remaining vertical space (keeps the footer pinned to
            // the bottom) and clip overflow so tall rows can never bleed
            // into the rest of the popover.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }

    private func pageBar(safePage: Int, pageCount: Int, total: Int, start: Int, end: Int) -> some View {
        HStack(spacing: 10) {
            Button {
                goToPage(safePage - 1)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            .disabled(safePage <= 1)
            .help("Previous page")

            Spacer()

            Text("Page \(safePage) / \(pageCount) · \(start)–\(end) of \(total)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer()

            Button {
                goToPage(safePage + 1)
            } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.borderless)
            .disabled(safePage >= pageCount)
            .help("Next page")
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
    }

    private func row(_ repo: Repo, pinned: Bool) -> some View {
        RepoRow(
            repo: repo,
            pinned: pinned,
            isSelected: model.selectedRepoID == repo.id,
            isCloned: model.clonedIDs.contains(repo.id),
            cloneLabel: model.cloneFolderDisplay,
            actions: RepoRowActions(
                open: { open($0) },
                togglePin: { model.togglePin($0.id) },
                copyURL: { model.copyURL($0, ssh: $1) },
                clone: { repo in Task { await model.cloneRepo(repo) } },
                downloadZIP: { model.downloadZIP($0) },
                reveal: { model.revealCloned($0) }
            )
        )
    }

    // MARK: - Keyboard actions

    /// Moves the selection within the current page; crossing a page edge
    /// flips to the neighbor page.
    private func moveSelection(_ step: Int) {
        let flat = flatRepos
        guard !flat.isEmpty else { return }
        let pageCount = max(1, (flat.count + pageSize - 1) / pageSize)
        let safePage = min(page, pageCount)
        let start = (safePage - 1) * pageSize
        let end = min(start + pageSize, flat.count)
        let pageRows = Array(flat[start..<end])

        if let current = model.selectedRepoID,
           let index = pageRows.firstIndex(where: { $0.id == current }) {
            let next = index + step
            if pageRows.indices.contains(next) {
                model.selectedRepoID = pageRows[next].id
            } else if next >= pageRows.count, safePage < pageCount {
                page = safePage + 1
                model.selectedRepoID = flat[end].id
            } else if next < 0, safePage > 1 {
                page = safePage - 1
                model.selectedRepoID = flat[start - 1].id
            } else {
                model.selectedRepoID = step > 0 ? pageRows.last?.id : pageRows.first?.id
            }
        } else {
            model.selectedRepoID = step > 0 ? pageRows.first?.id : pageRows.last?.id
        }
    }

    private func goToPage(_ target: Int) {
        let flat = flatRepos
        let pageCount = max(1, (flat.count + pageSize - 1) / pageSize)
        let clamped = max(1, min(target, pageCount))
        page = clamped
        let start = (clamped - 1) * pageSize
        if start < flat.count {
            model.selectedRepoID = flat[start].id
        }
    }

    private func openSelected() {
        guard let repo = selectedRepo else { return }
        open(repo)
    }

    private func cloneSelected() {
        guard let repo = selectedRepo else { return }
        Task { await model.cloneRepo(repo) }
    }

    private func togglePinSelected() {
        guard let id = model.selectedRepoID else { return }
        model.togglePin(id)
    }

    private func handleEscape() {
        if model.searchText.isEmpty {
            NotificationCenter.default.post(name: .dismissRepoPopover, object: nil)
        } else {
            model.searchText = ""
        }
    }

    private func open(_ repo: Repo) {
        if let url = URL(string: repo.url) {
            NSWorkspace.shared.open(url)
            NotificationCenter.default.post(name: .dismissRepoPopover, object: nil)
        }
    }
}

// MARK: - Row actions

struct RepoRowActions {
    let open: (Repo) -> Void
    let togglePin: (Repo) -> Void
    /// `Bool` selects SSH over HTTPS.
    let copyURL: (Repo, Bool) -> Void
    let clone: (Repo) -> Void
    let downloadZIP: (Repo) -> Void
    let reveal: (Repo) -> Void
}

// MARK: - Row

private struct RepoRow: View {
    let repo: Repo
    let pinned: Bool
    let isSelected: Bool
    let isCloned: Bool
    let cloneLabel: String
    let actions: RepoRowActions

    @State private var hovered = false

    /// Description cleaned for display: trimmed with newlines collapsed,
    /// so wrapping stays predictable and never breaks the row layout.
    private var cleanDescription: String? {
        guard let raw = repo.description?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let collapsed = raw.split(whereSeparator: \.isNewline)
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    var body: some View {
        HStack(spacing: 8) {
            // Everything except the pin button counts as the click target,
            // so the button never triggers an open.
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(repo.nameWithOwner)
                            .font(.callout.weight(isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if repo.isPrivate {
                            Image(systemName: "lock.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if pinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        if isCloned {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        }
                    }
                    if let summary = cleanDescription {
                        Text(summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Spacer(minLength: 4)
                Text("★ \(repo.stars)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                if let language = repo.language {
                    Text(language)
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: { actions.open(repo) })

            if hovered || pinned {
                Button {
                    actions.togglePin(repo)
                } label: {
                    Image(systemName: pinned ? "pin.slash" : "pin")
                        .font(.caption)
                        .foregroundStyle(pinned ? .orange : .secondary)
                }
                .buttonStyle(.borderless)
                .help(pinned ? "Unpin (⌘P)" : "Pin (⌘P)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(isSelected ? Color.accentColor.opacity(0.25) : Color.clear)
        )
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(hovered && !isSelected ? Color.primary.opacity(0.05) : Color.clear)
        )
        .onHover { hovered = $0 }
        .contextMenu {
            Button("Open on GitHub") {
                actions.open(repo)
            }
            Divider()
            Button("Copy HTTPS URL") {
                actions.copyURL(repo, false)
            }
            Button("Copy SSH URL") {
                actions.copyURL(repo, true)
            }
            Divider()
            Button("Clone to \(cloneLabel)…") {
                actions.clone(repo)
            }
            if isCloned {
                Button("Reveal in Finder") {
                    actions.reveal(repo)
                }
            }
            Button("Download ZIP") {
                actions.downloadZIP(repo)
            }
        }
    }
}
