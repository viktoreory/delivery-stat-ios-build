import ActivityKit
import AppIntents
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

extension ShiftActivityAttributes.ContentState {
    /// Snapshot of a shift for the Live Activity card.
    init(shift: Shift, endedAt: Date? = nil) {
        self.init(
            startedAt: shift.startDate,
            endedAt: endedAt,
            distanceMeters: shift.distanceMeters,
            pickups: shift.events.filter { $0.kind == .pickup }.count,
            dropoffs: shift.events.filter { $0.kind == .dropoff }.count,
            lastEvent: Self.lastEventText(in: shift)
        )
    }

    static func activityContent(
        for shift: Shift,
        endedAt: Date? = nil
    ) -> ActivityContent<ShiftActivityAttributes.ContentState> {
        ActivityContent(state: ContentState(shift: shift, endedAt: endedAt), staleDate: nil)
    }

    private static func lastEventText(in shift: Shift) -> String? {
        guard let event = shift.events.last else { return nil }
        let kind = event.kind == .pickup ? "Felvétel" : "Leadás"
        let name = event.restaurantName?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? kind : "\(kind) · \(name)"
    }
}

// MARK: - Live Activity actions

/// Implementation of the Live Activity buttons.
///
/// A `LiveActivityIntent` is performed in the app's process (the system
/// launches the app in the background when needed), so - unlike a widget
/// intent, which runs in the extension - it can reach the app's own store
/// without an App Group. `SharedStore` is the source of truth, exactly like for
/// the widget intents: the running app merges the change into its memory on the
/// next save (the change token changed) and on the next foreground.
enum ShiftActivityActions {
    static func record(kind: OrderKind) {
        var state = SharedStore.load()
        guard state.activeShift != nil else { return }
        guard ShiftEngine.addEvent(state: &state, kind: kind, at: nil) != nil else { return }

        SharedStore.save(state)
        push(state)
    }

    static func stopShift() {
        var state = SharedStore.load()
        guard let finished = ShiftEngine.stopShift(state: &state) else { return }

        SharedStore.save(state)
        end(finished: finished)
    }

    private static func push(_ state: SharedState) {
        guard let shift = state.activeShift else { return }
        let content = ShiftActivityAttributes.ContentState.activityContent(for: shift)

        Task {
            for activity in Activity<ShiftActivityAttributes>.activities
            where activity.activityState == .active {
                await activity.update(content)
            }
        }
    }

    private static func end(finished: Shift) {
        let content = ShiftActivityAttributes.ContentState.activityContent(
            for: finished,
            endedAt: finished.endDate ?? Date()
        )

        Task {
            for activity in Activity<ShiftActivityAttributes>.activities {
                await activity.end(
                    content,
                    dismissalPolicy: .after(Date().addingTimeInterval(120))
                )
            }
        }
    }
}

// MARK: - Live Activity intents

/// Buttons of the Live Activity card. They run in the app process, so they
/// work with a free provisioning profile (no App Group is involved).
struct PickupLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Rendelés felvétele"

    func perform() async throws -> some IntentResult {
        ShiftActivityActions.record(kind: .pickup)
        return .result()
    }
}

struct DropoffLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Rendelés leadása"

    func perform() async throws -> some IntentResult {
        ShiftActivityActions.record(kind: .dropoff)
        return .result()
    }
}

struct StopShiftLiveActivityIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Műszak leállítása"

    func perform() async throws -> some IntentResult {
        ShiftActivityActions.stopShift()
        return .result()
    }
}
