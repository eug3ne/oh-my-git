import AppKit
import SwiftUI

/// Owns the menu bar status item and the popover it shows.
@MainActor
final class MenuBarController: NSObject {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()

    /// Preferred popover size; the height is clamped to the screen before showing.
    private let popoverSize = NSSize(width: 380, height: 420)

    init(model: AppModel) {
        self.model = model
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "star.circle",
                accessibilityDescription: "oh-my-repos"
            )
            button.action = #selector(statusItemClicked(_:))
            button.target = self
        }

        let host = NSHostingController(rootView: PopoverView(model: model))
        // Authoritative sizing comes from `preferredContentSize`. Without
        // this, SwiftUI re-negotiates the popover window's size during and
        // after presentation, which breaks the popover chrome (arrow,
        // border, rounded corners).
        host.sizingOptions = [.preferredContentSize]
        host.preferredContentSize = popoverSize

        popover.behavior = .transient
        popover.contentSize = popoverSize
        popover.contentViewController = host
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
            return
        }

        // Never overflow the screen: clamp the height to the visible frame
        // of the screen the status item lives on.
        var size = popoverSize
        if let screen = sender.window?.screen ?? NSScreen.main {
            size.height = min(size.height, screen.visibleFrame.height - 16)
        }
        popover.contentViewController?.preferredContentSize = size
        popover.contentSize = size

        // Refresh data in the background if the cache is stale.
        Task { await model.refreshIfStale() }

        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        // Bring the app forward so the popover can take keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
    }
}
