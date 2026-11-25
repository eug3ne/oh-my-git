import AppKit
import OhMyReposKit
import SwiftUI

/// Root popover content: connect flow when no token, repo list when connected.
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
            FooterButtons(model: model)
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
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Text(model.login.map { "Connected as @\($0)" } ?? "Connected")
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                if isSyncing {
                    ProgressView()
                        .controlSize(.mini)
                }
                Button {
                    Task { await model.sync() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("r", modifiers: .command)
                .disabled(isSyncing)
                .help("Refresh (⌘R)")

                Button {
                    model.disconnect()
                } label: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Disconnect — removes the token and clears the cache")
            }

            if case .failed(let message) = model.syncState {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            RepoListView(model: model)

            if let activity = model.activity {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(activity)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let message = model.lastActionMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let actionError = model.lastActionError {
                Label(actionError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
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

            if let apiStatus = model.apiStatusText {
                Text(apiStatus)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let lastSync = model.lastSync {
                let base = "Last sync \(lastSync.formatted(.relative(presentation: .named)))"
                Text(model.lastSyncStats.map { base + " · " + $0 } ?? base)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Text("⏎ open · ⌥⏎ clone · ⌘C copy URL · ⇧⌘C SSH · ⌘P pin")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Divider()
            FooterButtons(model: model)
        }
        .padding(16)
    }
}

// MARK: - Shared footer

private struct FooterButtons: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            footerButton("GitHub", systemImage: "safari", help: "Open github.com") {
                NSWorkspace.shared.open(URL(string: "https://github.com")!)
            }
            footerButton("Project repo", systemImage: "chevron.left.forwardslash.chevron.right", help: "Open eug3ne/oh-my-git on GitHub") {
                NSWorkspace.shared.open(URL(string: "https://github.com/eug3ne/oh-my-git")!)
            }

            Spacer(minLength: 8)

            footerButton("Settings…", systemImage: "gearshape", help: "Open Settings (⌘,)") {
                SettingsWindowController.shared.show(model: model)
            }
            .keyboardShortcut(",", modifiers: .command)

            footerButton("Quit", systemImage: "power", help: "Quit oh-my-repos (⌘Q)") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .controlSize(.small)
    }

    /// Native macOS push button: small bordered style, symbol + title.
    private func footerButton(
        _ title: String,
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
        }
        .help(help)
    }
}
