import AppKit
import SwiftUI

/// Placeholder popover content for the Milestone 1 skeleton.
struct PopoverView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "star.circle.fill")
                .resizable()
                .frame(width: 56, height: 56)
                .foregroundStyle(.tint)

            Text("oh-my-repos")
                .font(.title2.weight(.semibold))

            Text(
                "Skeleton is live.\n"
                    + "Search, pins, and quick actions\n"
                    + "arrive in the next milestones."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)

            Divider()
                .frame(width: 160)

            Button("Quit oh-my-repos") {
                NSApp.terminate(nil)
            }
            .controlSize(.regular)
        }
        .padding(24)
        .frame(width: 380, height: 460)
    }
}
