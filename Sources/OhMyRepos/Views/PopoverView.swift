import AppKit
import SwiftUI

/// Placeholder popover content for the Milestone 1 skeleton.
struct PopoverView: View {
    private let tokenURL = URL(string: "https://github.com/settings/personal-access-tokens/new")!
    private let githubURL = URL(string: "https://github.com")!
    private let projectURL = URL(string: "https://github.com/eug3ne/oh-my-git")!

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "star.circle.fill")
                .resizable()
                .frame(width: 48, height: 48)
                .foregroundStyle(.tint)

            Text("oh-my-repos")
                .font(.title2.weight(.semibold))

            Text("Skeleton • v0.1.0")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                NSWorkspace.shared.open(tokenURL)
            } label: {
                Label("Connect to GitHub", systemImage: "key")
                    .frame(minWidth: 200)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Text("Create a read-only token now —\nMilestone 2 will ask you to paste it here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer(minLength: 0)

            Divider()

            HStack(spacing: 12) {
                Button("GitHub") {
                    NSWorkspace.shared.open(githubURL)
                }
                Button("Project repo") {
                    NSWorkspace.shared.open(projectURL)
                }
                Button("Quit") {
                    NSApp.terminate(nil)
                }
            }
            .controlSize(.small)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
