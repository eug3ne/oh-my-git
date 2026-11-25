import AppKit
import OhMyReposKit

@main
struct OhMyReposApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // Menu-bar-only app: no Dock icon, no main window.
        // (Also covered by LSUIElement in the .app bundle's Info.plist.)
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel()
    private var controller: MenuBarController?
    private var hotKeyManager: HotKeyManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        controller = MenuBarController(model: model)

        // Global hotkey toggles the popover from anywhere in macOS.
        let hotKeys = HotKeyManager()
        hotKeys.updateHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.controller?.togglePopover(nil)
            }
        }
        hotKeys.refresh()
        hotKeyManager = hotKeys
    }

    /// Accessory apps have no visible menu bar, so ⌘C/⌘V/⌘A key equivalents
    /// are never dispatched and text fields can't paste. A hidden main menu
    /// with the standard Edit items restores all clipboard shortcuts.
    private func installEditMenu() {
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))

        let mainMenu = NSMenu()
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }
}
