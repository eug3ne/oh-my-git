import Foundation
import WidgetKit

/// Best-effort widget timeline reload from the host app. No-ops when the
/// app runs unbundled (`swift run` has no bundle id to own timelines).
enum WidgetReloader {
    static func reload() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        WidgetCenter.shared.reloadAllTimelines()
    }
}
