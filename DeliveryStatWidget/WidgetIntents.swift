import AppIntents
import Foundation

// MARK: - Widget intents

/// Interactive widget buttons run in the widget extension process. They use
/// the last location persisted by the app, because a widget cannot reliably
/// request a fresh GPS fix.

struct ToggleShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Műszak indítása vagy leállítása"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        var state = SharedStore.load()

        if state.activeShift != nil {
            ShiftEngine.stopShift(state: &state)
        } else {
            ShiftEngine.startShift(state: &state, at: state.lastLocation?.coordinate)
        }

        SharedStore.save(state)
        return .result()
    }
}

struct PickupIntent: AppIntent {
    static var title: LocalizedStringResource = "Rendelés felvétele"
    static var isDiscoverable: Bool = false

    // `some IntentResult & ProvidesDialog`: both branches must return the same
    // concrete IntentResultContainer, so every path carries a dialog. A bare
    // `.result()` is a different underlying type and breaks the opaque return.
    func perform() async throws -> some IntentResult & ProvidesDialog {
        var state = SharedStore.load()

        guard ShiftEngine.addEvent(state: &state, kind: .pickup, at: nil) != nil else {
            // Do not pretend the button worked: explain how to get a position.
            return .result(dialog: "Nyisd meg az appot, hogy legyen GPS-pozíció a rendelés rögzítéséhez.")
        }

        SharedStore.save(state)
        return .result(dialog: "Rendelés felvéve.")
    }
}

struct DropoffIntent: AppIntent {
    static var title: LocalizedStringResource = "Rendelés leadása"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var state = SharedStore.load()

        guard ShiftEngine.addEvent(state: &state, kind: .dropoff, at: nil) != nil else {
            return .result(dialog: "Nyisd meg az appot, hogy legyen GPS-pozíció a rendelés rögzítéséhez.")
        }

        SharedStore.save(state)
        return .result(dialog: "Rendelés leadva.")
    }
}
