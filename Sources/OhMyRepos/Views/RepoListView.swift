import AppKit
import OhMyReposKit
import SwiftUI

/// The full repo list: fuzzy search, scope filter, pinned section,
/// keyboard-first navigation (↑↓ select, ⏎ open, ⌘P pin, Esc reset).
struct RepoListView: View {
    @ObservedObject var model: AppModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        let sections = SearchEngine.sections(
            query: model.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            filter: model.filter,
            repos: model.repos,
            pinned: model.pinnedIDs
        )
        VStack(spacing: 8) {
            searchField
            filterRow(matchCount: sections.total)
            listContent(sections)
        }
    }

    private var flatRepos: [Repo] {
        let sections = SearchEngine.sections(
            query: model.searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            filter: model.filter,
            repos: model.repos,
            pinned: model.pinnedIDs
        )
        return sections.pinned + sections.rest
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
            }
            .onKeyPress(.downArrow) {
                moveSelection(1)
                return .handled
            }
            .onKeyPress(.upArrow) {
                moveSelection(-1)
                return .handled
            }
            .onKeyPress(.return) {
                openSelected()
                return .handled
            }
            .onKeyPress(.escape) {
                handleEscape()
                return .handled
            }
            .onKeyPress { press in
                if press.characters == "p", press.modifiers.contains(.command) {
                    togglePinSelected()
                    return .handled
                }
                return .ignored
            }
    }

    // MARK: - Filter row

    private func filterRow(matchCount: Int) -> some View {
        HStack(spacing: 8) {
            Picker("Filter", selection: $model.filter) {
                ForEach(RepoFilter.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(model.searchText.isEmpty && matchCount == model.repos.count
                 ? "\(model.repos.count) repos"
                 : "\(matchCount) of \(model.repos.count)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    // MARK: - List

    @ViewBuilder
    private func listContent(_ sections: SearchEngine.Sections) -> some View {
        if sections.total == 0 {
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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !sections.pinned.isEmpty {
                        sectionHeader("PINNED · \(sections.pinned.count)")
                        ForEach(sections.pinned) { repo in
                            row(repo, pinned: true)
                        }
                    }
                    if !sections.rest.isEmpty {
                        sectionHeader(model.searchText.isEmpty
                                      ? "ALL · \(sections.rest.count)"
                                      : "RESULTS · \(sections.rest.count)")
                        ForEach(sections.rest) { repo in
                            row(repo, pinned: model.pinnedIDs.contains(repo.id))
                        }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func row(_ repo: Repo, pinned: Bool) -> some View {
        RepoRow(
            repo: repo,
            pinned: pinned,
            isSelected: model.selectedRepoID == repo.id,
            onOpen: { open(repo) },
            onTogglePin: { model.togglePin(repo.id) }
        )
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }

    // MARK: - Keyboard actions

    private func moveSelection(_ step: Int) {
        let repos = flatRepos
        guard !repos.isEmpty else { return }
        if let current = model.selectedRepoID,
           let index = repos.firstIndex(where: { $0.id == current }) {
            let next = repos.indices.contains(index + step) ? index + step : index
            model.selectedRepoID = repos[next].id
        } else {
            model.selectedRepoID = step > 0 ? repos.first?.id : repos.last?.id
        }
    }

    private func openSelected() {
        guard let id = model.selectedRepoID,
              let repo = flatRepos.first(where: { $0.id == id }) else { return }
        open(repo)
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

// MARK: - Row

private struct RepoRow: View {
    let repo: Repo
    let pinned: Bool
    let isSelected: Bool
    let onOpen: () -> Void
    let onTogglePin: () -> Void

    @State private var hovered = false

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
                    }
                    if let description = repo.description, !description.isEmpty {
                        Text(description)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Text("★ \(repo.stars)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let language = repo.language {
                    Text(language)
                        .font(.caption2)
                        .foregroundStyle(.tint)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)

            if hovered || pinned {
                Button(action: onTogglePin) {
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
            Button(pinned ? "Unpin" : "Pin") {
                onTogglePin()
            }
            Divider()
            Button("Open on GitHub") {
                onOpen()
            }
        }
    }
}
