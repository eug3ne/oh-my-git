import Foundation
@preconcurrency import UserNotifications

/// Best-effort local notifications. Silently no-ops when the app runs
/// unbundled (`swift run` has no bundle id) or when the permission prompt
/// is denied, so it can never break a flow.
enum Notifier {
    /// Fire-and-forget; authorization is requested on first use.
    static func send(title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            center.add(request)
        }
    }
}
