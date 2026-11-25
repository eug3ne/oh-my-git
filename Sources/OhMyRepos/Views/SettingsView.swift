import AppKit
import OhMyReposKit
import SwiftUI

/// Owns the single settings window instance.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    func show(model: AppModel) {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let host = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable]
        window.title = "oh-my-repos Settings"
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// Settings: refresh interval, launch at login, clone folder, shallow
/// clones, and the global hotkey recorder.
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var recordingHotkey = false
    @State private var recordMonitor: Any?

    var body: some View {
        Form {
            Section("General") {
                Picker("Auto-refresh when older than", selection: $model.refreshIntervalMinutes) {
                    Text("5 minutes").tag(5)
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                }
                Toggle("Launch at login", isOn: $model.launchAtLogin)
                if let error = model.launchAtLoginError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Cloning") {
                HStack {
                    Text(model.cloneFolderDisplay)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Choose…") {
                        chooseCloneFolder()
                    }
                }
                Toggle("Shallow clones (--depth 1)", isOn: $model.shallowClone)
            }

            Section("Global hotkey") {
                HStack {
                    Text("Show/hide the popover")
                    Spacer()
                    Text(model.hotKeyLabel)
                        .font(.body.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Color.primary.opacity(0.08))
                        )
                    Button(recordingHotkey ? "Press keys…" : "Record…") {
                        recordingHotkey = true
                    }
                }
                Text("Works from anywhere in macOS. Esc cancels recording.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 340)
        .onChange(of: recordingHotkey) { _, recording in
            if recording {
                installRecordMonitor()
            } else {
                removeRecordMonitor()
            }
        }
        .onDisappear {
            recordingHotkey = false
        }
    }

    // MARK: - Hotkey recorder

    /// Captures the next key combo while recording. Uses a local NSEvent
    /// monitor so it works regardless of which subview has focus.
    private func installRecordMonitor() {
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Esc cancels without changing anything.
            if event.keyCode == 53 {
                recordingHotkey = false
                return nil
            }

            let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard !modifiers.isEmpty else { return nil } // plain keys keep recording

            let carbon = HotKeyFormatter.carbonModifiers(from: modifiers)
            model.setHotkey(keyCode: UInt32(event.keyCode), modifiers: carbon)
            recordingHotkey = false
            return nil
        }
    }

    private func removeRecordMonitor() {
        if let monitor = recordMonitor {
            NSEvent.removeMonitor(monitor)
            recordMonitor = nil
        }
    }

    // MARK: - Clone folder

    private func chooseCloneFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.folder]
        panel.directoryURL = URL(fileURLWithPath: model.cloneFolder, isDirectory: true)
        if panel.runModal() == .OK, let url = panel.url {
            model.cloneFolder = url.path
        }
    }
}
