import AppKit
import SwiftUI

/// Root popover content: connect flow when no token, repo view when connected.
struct PopoverView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            if model.hasToken {
                ConnectedView(model: model)
            } else {
                ConnectView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Connect (no token yet)

private struct ConnectView: View {
    @ObservedObject var model: AppModel
    @State private var token = ""
    @FocusState private var fieldFocused: Bool

    private var trimmedToken: String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "star.circle.fill")
                .resizable()
                .frame(width: 44, height: 44)
                .foregroundStyle(.tint)

            Text("oh-my-repos")
                .font(.title2.weight(.semibold))

            Text("Paste a read-only GitHub Personal Access Token.\nIt is stored in your macOS Keychain.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            SecureField("github_pat_… / ghp_…", text: $token)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .onAppear { fieldFocused = true }

            if case .failed(let message) = model.syncState {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }

            HStack {
                Button {
                    NSWorkspace.shared.open(URL(string: "https://github.com/settings/personal-access-tokens/new")!)
                } label: {
                    Text("Create a token ↗")
                }

                Spacer()

                Button("Connect") {
                    let value = trimmedToken
                    token = ""
                    Task { await model.connect(token: value) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedToken.isEmpty)
            }

            Spacer(minLength: 0)

            Divider()
            FooterButtons()
        }
        .padding(20)
    }
}

// MARK: - Connected

private struct ConnectedView: View {
    @ObservedObject var model: AppModel

    private var isSyncing: Bool {
        if case .syncing = model.syncState { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Text(model.login.map { "Connected as @\($0)" } ?? "Connected")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if isSyncing {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if case .failed(let message) = model.syncState {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if model.repos.isEmpty {
                Text(isSyncing
                     ? (model.syncProgress ?? "Syncing your repositories…")
                     : (model.lastSync == nil ? "Not synced yet — hit Refresh." : "No repositories found for this token."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                Text("\(model.repos.count) repos — \(model.starredCount) starred · \(model.ownedCount) owned")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 8) {
                    ForEach(model.topRepos) { repo in
                        HStack(spacing: 8) {
                            Text(repo.nameWithOwner)
                                .font(.callout.weight(.medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let language = repo.language {
                                Text(language)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Text("★ \(repo.stars)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            NSWorkspace.shared.open(URL(string: repo.url)!)
                        }
                    }
                }
                .padding(.vertical, 2)

                if isSyncing, let progress = model.syncProgress {
                    Text(progress)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if let lastSync = model.lastSync {
                let base = "Last sync \(lastSync.formatted(.relative(presentation: .named)))"
                Text(model.lastSyncStats.map { base + " · " + $0 } ?? base)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let apiStatus = model.apiStatusText {
                Text(apiStatus)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let pausedUntil = model.pausedUntil {
                Label(
                    "Paused until \(pausedUntil.formatted(date: .omitted, time: .shortened)) — rate limit",
                    systemImage: "pause.circle.fill"
                )
                .font(.caption2)
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            HStack(spacing: 12) {
                Button {
                    Task { await model.sync() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(isSyncing)

                Button(role: .destructive) {
                    model.disconnect()
                } label: {
                    Text("Disconnect")
                }

                Spacer()
            }
            .controlSize(.small)

            Divider()
            FooterButtons()
        }
        .padding(20)
    }
}

// MARK: - Shared footer

private struct FooterButtons: View {
    var body: some View {
        HStack(spacing: 12) {
            Button("GitHub") {
                NSWorkspace.shared.open(URL(string: "https://github.com")!)
            }
            Button("Project repo") {
                NSWorkspace.shared.open(URL(string: "https://github.com/eug3ne/oh-my-git")!)
            }
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
        .controlSize(.small)
    }
}
