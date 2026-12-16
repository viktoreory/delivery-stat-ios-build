import ActivityKit
import Foundation

// MARK: - Live Activity attributes

/// Attributes and content state of the Live Activity shown while a shift runs.
///
/// This file is compiled into both the app and the widget extension. The card
/// itself runs in the extension, which cannot read the app's store when the App
/// Group is not provisioned (free Apple ID sideload) - so everything the UI needs
/// arrives through `Activity.update(...)` from the app process. A Live Activity
/// therefore needs no shared container and no entitlement, only the
/// `NSSupportsLiveActivities` Info.plist key.
struct ShiftActivityAttributes: ActivityAttributes {
    /// Dynamic part of the activity, refreshed by the app while it tracks.
    struct ContentState: Codable, Hashable {
        /// Shift start. `Text(startedAt, style: .timer)` renders the running
        /// clock without any update from the app.
        var startedAt: Date
        /// Set when the shift is closed: the card then shows a static length
        /// instead of a running clock.
        var endedAt: Date?
        var distanceMeters: Double
        var pickups: Int
        var dropoffs: Int
        /// Short description of the last recorded order event, e.g.
        /// "Felvétel · Diófa utca 18.".
        var lastEvent: String?
    }

    /// The shift this activity belongs to.
    var shiftID: UUID
}
