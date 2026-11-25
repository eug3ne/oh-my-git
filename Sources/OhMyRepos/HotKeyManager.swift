import AppKit
import Carbon.HIToolbox
import OhMyReposKit

// The hotkey handler, bridged from Carbon's C callback world. Set and read
// only on the main thread; `nonisolated(unsafe)` is the sanctioned bridge
// for exactly this kind of C-to-Swift global state.
private nonisolated(unsafe) var hotKeyHandler: (() -> Void)?

/// File-scope so the Carbon callback never touches any actor-isolated state.
private func fireHotKeyHandler() {
    hotKeyHandler?()
}

/// The file-scope signature used to recognize our hotkey events ('OMR!').
private let hotKeySignature: FourCharCode = 0x4F4D5221

/// Registers a system-wide hotkey via Carbon — the standard no-dependency
/// way on macOS. The handler fires on the main thread.
@MainActor
final class HotKeyManager {
    private nonisolated(unsafe) static var eventHandlerInstalled = false
    private var hotKeyRef: EventHotKeyRef?

    init() {
        // Re-register when the user records a new combo in Settings.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsChanged),
            name: .hotkeySettingsChanged,
            object: nil
        )
        Self.installEventHandlerIfNeeded()
    }

    func updateHandler(_ handler: @escaping () -> Void) {
        hotKeyHandler = handler
    }

    func refresh() {
        unregister()

        let defaults = UserDefaults.standard
        let keyCode = UInt32(max(defaults.integer(forKey: "hotKeyCode"), 1))
        let modifiers = UInt32(max(defaults.integer(forKey: "hotKeyModifiers"), 0))

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: hotKeySignature, id: 1)
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr {
            hotKeyRef = ref
        }
    }

    private func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        hotKeyRef = nil
    }

    @objc private func settingsChanged() {
        refresh()
    }

    /// Installs the shared Carbon event handler exactly once. The callback
    /// does only C work: parse, match, then dispatch to the main queue.
    private static func installEventHandlerIfNeeded() {
        guard !eventHandlerInstalled else { return }
        eventHandlerInstalled = true

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let callback: @convention(c) (EventHandlerCallRef?, EventRef?, UnsafeMutableRawPointer?) -> OSStatus = { _, event, _ in
            var pressed = EventHotKeyID()
            let status = GetEventParameter(
                event,
                UInt32(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &pressed
            )
            guard status == noErr, pressed.signature == hotKeySignature else { return noErr }
            // Application event handlers run on the main event loop; hop to
            // the main queue explicitly and fire the Swift-side handler there.
            DispatchQueue.main.async {
                fireHotKeyHandler()
            }
            return noErr
        }

        // InstallApplicationEventHandler is a C macro (invisible to Swift);
        // InstallEventHandler with the application target is the expansion.
        var outHandler: EventHandlerRef?
        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            nil,
            &outHandler
        )
    }
}
