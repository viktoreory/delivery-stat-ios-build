import AppIntents
import Foundation

// MARK: - Widget intents

/// Interactive widget buttons run in the widget extension process. They use
/// the last location persisted by the app, because a widget cannot reliably
/// request a fresh GPS fix.

struct ToggleShiftIntent: AppIntent {
    static var title: LocalizedStringResource = "Műszak indítása vagy leállítása"
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var state = SharedStore.load()

        if state.activeShift != nil {
            ShiftEngine.stopShift(state: &state)
            SharedStore.save(state)
            return .result(dialog: "Műszak lezárva.")
        }

        guard let coordinate = state.lastLocation?.coordinate else {
            // Starting without a position would give the shift no anchor at all
            // (#40). Ask the user to open the app once for a GPS fix.
            return .result(dialog: "Nyisd meg egyszer az appot, hogy legyen GPS-pozíció, utána innen is indíthatod a műszakot.")
        }

        ShiftEngine.startShift(state: &state, at: coordinate)
        SharedStore.save(state)
        return .result(dialog: "Műszak elindítva.")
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
