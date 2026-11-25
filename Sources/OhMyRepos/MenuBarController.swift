import AppKit
import SwiftUI

/// Owns the menu bar status item and the popover it shows.
@MainActor
final class MenuBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()

    override init() {
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "star.circle",
                accessibilityDescription: "oh-my-repos"
            )
            button.action = #selector(statusItemClicked(_:))
            button.target = self
        }

        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: PopoverView())
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            // Bring the app forward so the popover can take keyboard focus.
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
