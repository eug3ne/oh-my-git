import Foundation

public extension Notification.Name {
    /// Posted when the global hotkey changes so the hotkey manager re-registers.
    static let hotkeySettingsChanged = Notification.Name("OhMyReposHotkeyChanged")
}
