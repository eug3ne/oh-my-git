import AppKit
import OhMyReposKit
import SwiftUI

extension Notification.Name {
    static let dismissRepoPopover = Notification.Name("OhMyReposDismissPopover")
}

/// Owns the menu bar status item and the popover it shows.
@MainActor
final class MenuBarController: NSObject {
    private let model: AppModel
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()

    /// Preferred popover size; the height is clamped to the screen before showing.
    private let popoverSize = NSSize(width: 420, height: 520)

    init(model: AppModel) {
        self.model = model
        super.init()

        if let button = statusItem.button {
            // Bundled art when running from the .app bundle; star symbol
            // fallback for bare `swift run` (no Resources directory there).
            button.image = Self.menuBarIcon()
                ?? NSImage(systemSymbolName: "star.circle", accessibilityDescription: "oh-my-repos")
            button.action = #selector(statusItemClicked(_:))
            button.target = self
        }

        let host = NSHostingController(rootView: PopoverView(model: model))
        // The popover's contentSize is authoritative. With no sizing
        // options, the hosting view adopts the bounds AppKit gives it, so
        // SwiftUI content can never push the window around — tall rows
        // once made the popover resize itself mid-flight, breaking both
        // the chrome (arrow/border) and the window size.
        host.sizingOptions = []

        popover.behavior = .transient
        popover.contentSize = popoverSize
        popover.contentViewController = host

        // Views (repo open, Esc) ask to close the popover through this.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDismissRequest),
            name: .dismissRepoPopover,
            object: nil
        )
    }

    /// Bundled menu bar art (Contents/Resources/MenuBarIcon.png), aspect-fit
    /// into an 18×18 pt status-item box. nil when the art is missing (plain
    /// `swift run`) so the star symbol is used instead.
    private static func menuBarIcon() -> NSImage? {
        guard let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png"),
              let icon = NSImage(contentsOf: url) else { return nil }
        let box: CGFloat = 18
        let ratio = min(box / max(icon.size.width, 1), box / max(icon.size.height, 1))
        icon.size = NSSize(width: icon.size.width * ratio, height: icon.size.height * ratio)
        icon.accessibilityDescription = "oh-my-repos"
        return icon
    }

    @objc private func handleDismissRequest() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        togglePopover(sender)
    }

    /// Shared toggle used by both the status item click and the global hotkey.
    /// Pass nil to anchor on the status item button.
    func togglePopover(_ sender: NSStatusBarButton?) {
        let button: NSStatusBarButton
        if let sender {
            button = sender
        } else if let itemButton = statusItem.button {
            button = itemButton
        } else {
            return
        }

        if popover.isShown {
            popover.performClose(nil)
            return
        }

        // Never overflow the screen: clamp the height to the visible frame
        // of the screen the status item lives on.
        var size = popoverSize
        if let screen = button.window?.screen ?? NSScreen.main {
            size.height = min(size.height, screen.visibleFrame.height - 16)
        }
        popover.contentViewController?.preferredContentSize = size
        popover.contentSize = size

        // Fresh search state on every open, plus background refresh if stale.
        model.handlePopoverOpened()
        Task { await model.refreshIfStale() }

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Bring the app forward so the popover can take keyboard focus.
        NSApp.activate(ignoringOtherApps: true)
    }
}
