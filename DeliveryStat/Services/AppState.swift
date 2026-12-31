import ActivityKit
import Combine
import CoreLocation
import Foundation
import SwiftUI
import UIKit

// MARK: - Dev control

/// Hidden developer tooling used to test tracking, pickups and drop-offs
/// without moving in the real world.
enum DevControl {
    /// Per-user opt-in: the UUID string of the tester account that enabled
    /// Developer Mode. Keeps the setting across sign-out and restarts only for
    /// the same tester account.
    static let enabledForUserKey = "deliveryStat.devMode.enabledForUserID"
    /// Old boolean switch from the password-protected DevMode. Only removed on
    /// launch so an old install cannot silently enable Developer Mode.
    static let legacyEnabledDefaultsKey = "deliveryStat.devMode.enabled"

    /// Fallback position when no location is available yet.
    static let fallbackLocation = Coordinate(latitude: 47.4979, longitude: 19.0402)
}

// MARK: - Live Activity support

/// A Live Activity has no UI of its own: the card and Dynamic Island layout
/// live in the embedded Live Activity extension. Builds without that extension
/// (`LiveActivitySupport.isAvailable == false`) end leftover activities instead
/// of showing an empty (black) Dynamic Island and no Lock Screen card.
enum LiveActivitySupport {
    static var isAvailable: Bool {
        let plugInsURL = Bundle.main.bundleURL.appendingPathComponent("PlugIns", isDirectory: true)
        let plugIns = try? FileManager.default.contentsOfDirectory(
            at: plugInsURL,
            includingPropertiesForKeys: nil
        )
        return isSupported(
            plugInURLs: plugIns,
            activitiesEnabled: ActivityAuthorizationInfo().areActivitiesEnabled
        )
    }

    static func isSupported(plugInURLs: [URL]?, activitiesEnabled: Bool) -> Bool {
        guard activitiesEnabled, let plugInURLs else { return false }
        return plugInURLs.contains { $0.pathExtension.lowercased() == "appex" }
    }
}

enum DevMoveDirection {
    case north
    case south
    case east
    case west
}

// MARK: - App state

/// Owns the live shift, the Core Location stream and all persisted state.
final class AppState: NSObject, ObservableObject {
    @Published private(set) var state: SharedState
    @Published private(set) var currentLocation: CLLocation?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var isDevMode: Bool
    /// True only while a signed-in user whose `app_metadata.dev_mode == true`
    /// is present. Guests and regular accounts never see Developer Mode.
    @Published private(set) var isDevModeEligible = false
    /// Simulated position while `isDevMode` is on. Replaces the real GPS
    /// stream for tracking, pickups and drop-offs.
    @Published private(set) var devLocation: Coordinate?
    @Published var toast: String?
    /// Non-nil when the state file could not be read; the UI shows a warning and
    /// saving is paused so a transient read error cannot wipe the shifts.
    @Published private(set) var stateLoadError: String?

    // Sync hooks. `SyncCoordinator` fills these in; AppState stays free of
    // Supabase types so the extension target can keep using the shared code.
    var syncShiftChanged: ((UUID) -> Void)?
    var syncShiftDeleted: ((UUID) -> Void)?
    var syncShiftsReset: ((Set<UUID>) -> Void)?

    /// User id of the signed-in session as last reported by the app entry point.
    private var devModeUserID: UUID?

    /// Stored owner of the enabled Developer Mode, kept per user in
    /// `UserDefaults.standard`.
    private(set) var enabledForUserID: UUID? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: DevControl.enabledForUserKey) else {
                return nil
            }
            return UUID(uuidString: raw)
        }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.uuidString, forKey: DevControl.enabledForUserKey)
            } else {
                UserDefaults.standard.removeObject(forKey: DevControl.enabledForUserKey)
            }
        }
    }

    private let manager = CLLocationManager()
    private var lastSavedAt = Date.distantPast
    private var didRequestAlways = false
    /// Serial background queue for state persistence (#37). The main thread
    /// only takes a snapshot and applies the completion; JSON encoding and the
    /// coordinated file I/O run here.
    private let persistQueue = DispatchQueue(
        label: "com.negahadan.deliverystat.persist",
        qos: .utility
    )
    /// True while a background read/merge/write cycle is running.
    private var isPersisting = false
    /// Set when another persist request arrives during a running cycle. The
    /// cycle re-runs with a fresh snapshot after it finishes.
    private var needsPersist = false
    /// Keeps the process alive long enough to finish the background write
    /// when the save is triggered by entering the background.
    private var persistBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    /// True when the stored state could not be decoded at launch. The app keeps
    /// working in memory but must not save, otherwise the (recoverable) file
    /// would be replaced by an empty state.
    private var storeIsReadOnly = false
    /// Ids deleted in this session. The store merge uses this set so a stale
    /// copy written by another process cannot resurrect a deleted shift.
    private var locallyDeletedShiftIDs: Set<UUID> = []
    /// Order events removed by undo since the last successful save. Without
    /// this the stored active shift would bring the undone event back on the
    /// next merge (#45).
    private var locallyDeletedEventIDs: Set<UUID> = []
    /// Change token of the shared store as last loaded or saved by this app
    /// process. Local mutations also bump `state.changeToken`, so comparing
    /// the store token directly with the memory token made every local save
    /// look like a foreign (Live Activity) change and triggered a merge (#45).
    private var lastObservedStoreToken = 0
    /// Guards background store reads against an older reload overwriting a
    /// newer one (#47).
    private var storeReloadGeneration = 0
    /// The Live Activity of the running shift (nil outside a shift).
    private var liveActivity: Activity<ShiftActivityAttributes>?
    /// GPS fixes arrive every second; the card is refreshed at most this often.
    private var lastLiveActivityUpdate = Date.distantPast

    override init() {
        var loadFailed = false
        let loadedState: SharedState

        switch SharedStore.loadMetadataResult() {
        case .success(let stored):
            loadedState = Self.withActiveRouteLoaded(stored ?? SharedState())
        case .failure(let error):
            // The retries inside `loadResult()` already failed. Keep the broken
            // copies instead of overwriting them, then carry on with a fresh
            // state: a single unreadable file must not cost the whole session
            // its saves (#26).
            NSLog("[AppState] state unreadable: \(error.localizedDescription)")
            loadedState = SharedState()
            storeIsReadOnly = !SharedStore.preserveUnreadableStore()
            loadFailed = true
        }
        state = loadedState
        lastObservedStoreToken = loadedState.changeToken

        authorizationStatus = .notDetermined
        // Developer Mode always starts disabled; it can only be enabled by an
        // eligible signed-in tester account after launch.
        isDevMode = false
        UserDefaults.standard.removeObject(forKey: DevControl.legacyEnabledDefaultsKey)
        super.init()

        if loadFailed {
            stateLoadError = storeIsReadOnly
                ? "A mentett állapot nem olvasható, és a fájlt sem sikerült félretenni. A mentés szünetel, hogy ne vesszen el adat; indítsd újra az appot."
                : "A mentett állapot sérült volt. A sérült fájlt félretettük (…corrupt-…), az app tiszta állapotról indul, a mentés működik."
        }

        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 4
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = false

        authorizationStatus = manager.authorizationStatus
        currentLocation = manager.location

        if isDevMode {
            devLocation = seedDevLocation()
        }
    }

    // MARK: Derived values

    var activeShift: Shift? { state.activeShift }

    var isShiftActive: Bool { state.activeShift != nil }

    var settings: AppSettings { state.settings }

    var allShifts: [Shift] {
        state.allShifts.sorted { $0.startDate > $1.startDate }
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
    }

    var permissionTitle: String {
        switch authorizationStatus {
        case .authorizedAlways: return "Mindig engedélyezve"
        case .authorizedWhenInUse: return "Használat közben"
        case .denied: return "Letiltva"
        case .restricted: return "Korlátozva"
        case .notDetermined: return "Nincs megadva"
        @unknown default: return "Ismeretlen"
        }
    }

    /// Coordinate the map and the UI should treat as the current position.
    /// In developer mode this is the simulated position instead of GPS.
    var displayCoordinate: Coordinate? {
        if isDevMode {
            return devLocation
        }

        guard let location = currentLocation else { return nil }
        return Coordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
    }

    // MARK: Lifecycle

    func activate() {
        authorizationStatus = manager.authorizationStatus
        if currentLocation == nil {
            currentLocation = manager.location
        }

        if LiveActivitySupport.isAvailable {
            if state.activeShift != nil {
                // Adopt a Live Activity that outlived the previous app process,
                // or create one if the app was launched while a shift runs.
                startLiveActivityIfNeeded()
            }
        } else {
            endUnsupportedLiveActivitiesIfNeeded()
        }

        if isDevMode {
            if devLocation == nil {
                devLocation = seedDevLocation()
            }
            manager.stopUpdatingLocation()
            return
        }

        if state.activeShift != nil, isAuthorized {
            startTracking()
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            // The metadata read/merge runs off the main thread; when the store
            // token did not change there is no decode at all (#47).
            reloadFromStoreInBackground { [weak self] in
                self?.handleActiveScene()
            }
        case .inactive, .background:
            persist(force: true)
        @unknown default:
            break
        }
    }

    private func handleActiveScene() {
        if isDevMode {
            manager.stopUpdatingLocation()
        } else if state.activeShift != nil, isAuthorized {
            startTracking()
        } else {
            manager.stopUpdatingLocation()
        }
        if LiveActivitySupport.isAvailable {
            if state.activeShift != nil {
                startLiveActivityIfNeeded()
            }
        } else {
            endUnsupportedLiveActivitiesIfNeeded()
        }
    }

    // MARK: Live Activity

    private var activeLiveActivity: Activity<ShiftActivityAttributes>? {
        if let liveActivity, liveActivity.activityState == .active {
            return liveActivity
        }
        return Activity<ShiftActivityAttributes>.activities.first { $0.activityState == .active }
    }

    /// Starts the Live Activity for the running shift, or adopts one left over
    /// from an earlier app process. Must be called while the app is in the
    /// foreground, which is the case when a shift is started or the app opens.
    private func startLiveActivityIfNeeded() {
        guard LiveActivitySupport.isAvailable else {
            endUnsupportedLiveActivitiesIfNeeded()
            return
        }
        guard let shift = state.activeShift else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let content = ShiftActivityAttributes.ContentState.activityContent(for: shift)

        if let existing = activeLiveActivity {
            liveActivity = existing
            Task { await existing.update(content) }
            return
        }

        do {
            liveActivity = try Activity.request(
                attributes: ShiftActivityAttributes(shiftID: shift.id),
                content: content,
                pushType: nil
            )
        } catch {
            NSLog("[AppState] Live Activity could not start: \(error.localizedDescription)")
        }
    }

    /// Pushes the current shift into the Live Activity. Throttled: route points
    /// arrive every second and the card does not need each of them.
    private func updateLiveActivity(force: Bool = false) {
        guard LiveActivitySupport.isAvailable else { return }
        guard let shift = state.activeShift else { return }
        guard let activity = activeLiveActivity else { return }
        liveActivity = activity

        let now = Date()
        guard force || now.timeIntervalSince(lastLiveActivityUpdate) >= 3 else { return }
        lastLiveActivityUpdate = now

        let content = ShiftActivityAttributes.ContentState.activityContent(for: shift)
        Task { await activity.update(content) }
    }

    /// Removes any Live Activity left over from a build without the embedded
    /// Live Activity extension, where there is no UI to show it.
    private func endUnsupportedLiveActivitiesIfNeeded() {
        let activities = Activity<ShiftActivityAttributes>.activities
        liveActivity = nil
        guard !activities.isEmpty else { return }

        Task {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    /// Shows the final summary for a couple of minutes, then the card goes away.
    private func endLiveActivity() {
        let activities = Activity<ShiftActivityAttributes>.activities
        liveActivity = nil
        guard !activities.isEmpty else { return }

        let finished = state.shifts.first
        let content = finished.map { shift in
            ShiftActivityAttributes.ContentState.activityContent(
                for: shift,
                endedAt: shift.endDate ?? Date()
            )
        }

        Task {
            for activity in activities {
                if let content {
                    await activity.end(
                        content,
                        dismissalPolicy: .after(Date().addingTimeInterval(120))
                    )
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    // MARK: Shift actions

    func startShift() {
        guard state.activeShift == nil else { return }

        if !isDevMode {
            requestPermissionIfNeeded()
        }

        let coordinate = currentCoordinate() ?? state.lastLocation?.coordinate
        ShiftEngine.startShift(state: &state, at: coordinate)
        persist(force: true)
        startLiveActivityIfNeeded()
        haptic(.medium)
        showToast("Műszak elindítva")

        if !isDevMode, isAuthorized {
            startTracking()
        }
    }

    func stopShift() {
        guard state.activeShift != nil else { return }

        let finishedShift = ShiftEngine.stopShift(state: &state)
        persist(force: true)
        endLiveActivity()
        manager.stopUpdatingLocation()
        haptic(.heavy)

        if let finishedShift {
            syncShiftChanged?(finishedShift.id)
        }

        if let finished = state.shifts.first, finished.hasPayout {
            showToast("Műszak lezárva · \(AppFormat.money(finished.earnings))")
        } else {
            showToast("Műszak lezárva · bevétel megadható az előzményekben")
        }
    }

    func addOrder(_ kind: OrderKind) {
        guard state.activeShift != nil else {
            showToast("Először indíts műszakot")
            return
        }

        let coordinate = currentCoordinate() ?? state.lastLocation?.coordinate

        switch ShiftEngine.recordEvent(state: &state, kind: kind, at: coordinate) {
        case .success(let event):
            persist(force: true)
            updateLiveActivity(force: true)
            haptic(kind == .pickup ? .medium : .heavy)
            showToast(kind == .pickup ? "Felvétel rögzítve" : "Leadás rögzítve")
            resolveRestaurantName(for: event)

        case .failure(.noOpenPickup):
            haptic(.light)
            showToast("Nincs felvett rendelés – előbb vidd fel a rendelést")

        case .failure(.noPosition):
            showToast("Nincs GPS pozíció – nyisd meg a térképet")

        case .failure(.noActiveShift):
            showToast("Először indíts műszakot")
        }
    }

    // MARK: Settings

    func setEventRestaurant(_ restaurant: String?, eventID: UUID) {
        let closedShiftID = shiftID(containingEvent: eventID)

        // No-op when the value did not change: an `onAppear` refresh must not
        // touch `updatedAt` or trigger a pull+push sync.
        guard ShiftEngine.setEventRestaurant(eventID: eventID, restaurant: restaurant, state: &state) else {
            return
        }
        persist(force: true)

        if let closedShiftID {
            syncShiftChanged?(closedShiftID)
        }
    }

    func setPayout(_ payout: Int?, shiftID: UUID) {
        let wasClosed = state.shifts.contains { $0.id == shiftID }
        guard ShiftEngine.setPayout(payout, for: shiftID, state: &state) else { return }
        persist(force: true)

        if wasClosed {
            syncShiftChanged?(shiftID)
        }
    }

    /// Undoes the last recorded order event of the active shift. The shared
    /// store is merged first so an event recorded from the Live Activity is in
    /// memory and can be undone too.
    func undoLastEvent() {
        guard state.activeShift != nil else { return }

        reloadFromStore()
        guard state.activeShift != nil else { return }

        guard let removed = ShiftEngine.undoLastEvent(state: &state) else {
            haptic(.light)
            showToast("Nincs visszavonható esemény")
            return
        }

        locallyDeletedEventIDs.insert(removed.id)
        persist(force: true)
        updateLiveActivity(force: true)
        haptic(.medium)
        showToast(removed.kind == .pickup ? "Felvétel visszavonva" : "Leadás visszavonva")
    }

    /// Deletes one recorded order event from the active or a closed shift.
    /// The shared store is merged first so events recorded by the Live Activity
    /// are in memory too. Returns the rejection when the event is missing or
    /// its removal would break `pickupCount >= eventDropCount`; nothing changes
    /// in that case.
    @discardableResult
    func deleteEvent(eventID: UUID) -> Result<OrderEvent, ShiftEngine.EventDeletionRejection> {
        // The event may have been recorded by the Live Activity and not be in
        // memory yet; a stale stored copy must not resurrect a deleted event.
        reloadFromStore()
        guard containsEvent(eventID) else { return .failure(.notFound) }

        let closedShiftID = shiftID(containingEvent: eventID)
        let result = ShiftEngine.deleteEvent(eventID: eventID, state: &state)
        guard case .success(let removed) = result else { return result }

        persist(force: true)

        if let closedShiftID {
            syncShiftChanged?(closedShiftID)
        } else {
            locallyDeletedEventIDs.insert(removed.id)
            updateLiveActivity(force: true)
        }

        haptic(.light)
        showToast(removed.kind == .pickup ? "Felvétel törölve" : "Leadás törölve")
        return .success(removed)
    }

    private func containsEvent(_ eventID: UUID) -> Bool {
        if state.activeShift?.events.contains(where: { $0.id == eventID }) == true {
            return true
        }
        return shiftID(containingEvent: eventID) != nil
    }

    private func shiftID(containingEvent eventID: UUID) -> UUID? {
        state.shifts.first { $0.events.contains { $0.id == eventID } }?.id
    }

    /// Edits the time and/or position of a recorded order event. Returns false
    /// when the event is missing, the values are invalid or nothing changed.
    @discardableResult
    func updateEvent(
        eventID: UUID,
        timestamp: Date? = nil,
        coordinate: Coordinate? = nil
    ) -> Bool {
        let closedShiftID = shiftID(containingEvent: eventID)

        guard ShiftEngine.updateEvent(
            eventID: eventID,
            timestamp: timestamp,
            coordinate: coordinate,
            state: &state
        ) else {
            return false
        }

        persist(force: true)
        if let closedShiftID {
            syncShiftChanged?(closedShiftID)
        } else {
            updateLiveActivity(force: true)
        }
        showToast("Esemény módosítva")
        return true
    }

    /// Adds a pickup or drop-off to a closed shift after the fact (#45). On
    /// success the change is persisted and queued for sync; on rejection the
    /// state is left untouched.
    func addEventToClosedShift(
        shiftID: UUID,
        kind: OrderKind,
        coordinate: Coordinate,
        timestamp: Date,
        restaurant: String? = nil
    ) -> Result<OrderEvent, ShiftEngine.EventAdditionRejection> {
        let result = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: kind,
            coordinate: coordinate,
            timestamp: timestamp,
            restaurant: restaurant,
            state: &state
        )

        guard case .success = result else { return result }

        persist(force: true)
        syncShiftChanged?(shiftID)
        haptic(.medium)
        showToast(kind == .pickup ? "Felvétel hozzáadva" : "Leadás hozzáadva")
        return result
    }

    /// Edits the start and/or end of a shift. Returns false when the new
    /// interval is invalid, would leave recorded events outside of it, or
    /// nothing changed.
    @discardableResult
    func updateShiftInterval(shiftID: UUID, start: Date, end: Date?) -> Bool {
        let wasClosed = state.shifts.contains { $0.id == shiftID }
        guard ShiftEngine.setShiftInterval(
            shiftID: shiftID,
            start: start,
            end: end,
            state: &state
        ) else {
            return false
        }

        persist(force: true)
        if wasClosed {
            syncShiftChanged?(shiftID)
            showToast("Műszak ideje módosítva")
        } else {
            showToast("Műszak kezdete módosítva")
        }
        return true
    }

    /// Adds a missed, closed shift with manually entered values. It joins the
    /// usual sync queue like any other closed shift.
    @discardableResult
    func addManualShift(
        start: Date,
        end: Date,
        payout: Int?,
        distanceMeters: Double,
        manualDropCount: Int?
    ) -> Shift? {
        guard let shift = ShiftEngine.addManualShift(
            start: start,
            end: end,
            payout: payout,
            distanceMeters: distanceMeters,
            manualDropCount: manualDropCount,
            state: &state
        ) else {
            showToast("Ellenőrizd a műszak kezdetét és végét")
            return nil
        }

        persist(force: true)
        syncShiftChanged?(shift.id)
        haptic(.medium)
        showToast("Kimaradt műszak hozzáadva")
        return shift
    }

    private func resolveRestaurantName(for event: OrderEvent) {
        let location = CLLocation(
            latitude: event.coordinate.latitude,
            longitude: event.coordinate.longitude
        )

        CLGeocoder().reverseGeocodeLocation(location, preferredLocale: AppFormat.locale) { [weak self] placemarks, _ in
            guard let self, let placemark = placemarks?.first else { return }
            guard let name = PlacemarkName.restaurant(from: placemark) else { return }

            Task { @MainActor in
                let current = self.state.allShifts
                    .flatMap(\.events)
                    .first { $0.id == event.id }

                // Never overwrite a name the user already typed.
                guard current?.restaurant == nil else { return }

                ShiftEngine.setEventRestaurant(
                    eventID: event.id,
                    restaurant: name,
                    state: &self.state
                )
                self.persist(force: true)
                self.updateLiveActivity(force: true)
            }
        }
    }

    func setHaptics(_ enabled: Bool) {
        state.settings.hapticsEnabled = enabled
        state.changeToken += 1
        persist(force: true)
    }

    // MARK: DevMode

    /// Single entry point that maps the current auth session to DevMode access.
    /// Only a signed-in tester account (`app_metadata.dev_mode == true`) is
    /// eligible; the enabled state is remembered per user id.
    func applySessionDevModeAccess(userID: UUID?, isTester: Bool) {
        devModeUserID = userID
        let eligible = DevModePolicy.isEligible(userID: userID, isTester: isTester)
        isDevModeEligible = eligible

        if DevModePolicy.shouldRestoreEnabled(
            currentUserID: userID,
            eligible: eligible,
            enabledForUserID: enabledForUserID
        ) {
            if !isDevMode {
                activateDevMode(persistOwner: false, notify: false)
            }
            return
        }

        if isDevMode {
            // Session change: do not start real GPS tracking or ask for
            // location permission (unlike the manual quit).
            deactivateDevMode(restartTracking: false, notify: false)
        }

        // If the stored owner is the current user and they are no longer
        // eligible (e.g. the flag was removed on the Dashboard), forget them.
        if let userID, !eligible, enabledForUserID == userID {
            enabledForUserID = nil
        }
    }

    func enableDevMode() {
        guard isDevModeEligible, let userID = devModeUserID, !isDevMode else { return }

        enabledForUserID = userID
        activateDevMode(persistOwner: false, notify: true)
    }

    func quitDevMode() {
        guard isDevMode else { return }

        enabledForUserID = nil
        haptic(.medium)
        deactivateDevMode(restartTracking: true, notify: true)
    }

    private func activateDevMode(persistOwner: Bool, notify: Bool) {
        isDevMode = true
        if devLocation == nil {
            devLocation = seedDevLocation()
        }
        // An auto-restore may run after `activate()` already started real
        // tracking for an active shift; DevMode must stop it.
        manager.stopUpdatingLocation()
        if persistOwner {
            enabledForUserID = devModeUserID
        }
        if notify {
            haptic(.medium)
            showToast("DevMode aktiválva")
        }
    }

    private func deactivateDevMode(restartTracking: Bool, notify: Bool) {
        isDevMode = false
        devLocation = nil

        if restartTracking, state.activeShift != nil {
            if isAuthorized {
                startTracking()
            } else {
                requestPermissionIfNeeded()
            }
        }

        if notify {
            showToast("DevMode kikapcsolva")
        }
    }

    /// Moves the simulated position in one compass direction. The step is
    /// recorded on the active shift exactly like a real GPS point.
    func devMove(_ direction: DevMoveDirection, stepMeters: Double) {
        guard isDevMode else { return }

        let current = devLocation ?? seedDevLocation()
        var next = current

        let latitudePerMeter = 1.0 / 111_320.0
        let longitudePerMeter = 1.0 / max(111_320.0 * cos(current.latitude * .pi / 180), 1)

        switch direction {
        case .north: next.latitude += stepMeters * latitudePerMeter
        case .south: next.latitude -= stepMeters * latitudePerMeter
        case .east: next.longitude += stepMeters * longitudePerMeter
        case .west: next.longitude -= stepMeters * longitudePerMeter
        }

        applyDevLocation(next, countsDistance: true, isJump: false, persistNow: false)
    }

    /// Jumps the simulated position to an arbitrary coordinate. The jump is
    /// not counted toward the measured distance and is marked so the map can
    /// render it as a separate, road-snapped segment.
    func devTeleport(to coordinate: Coordinate) {
        guard isDevMode else { return }
        applyDevLocation(coordinate, countsDistance: false, isJump: true, persistNow: true)
        showToast("Teleportálva · \(AppFormat.coordinate(coordinate))")
    }

    private func applyDevLocation(
        _ coordinate: Coordinate,
        countsDistance: Bool,
        isJump: Bool,
        persistNow: Bool
    ) {
        devLocation = coordinate
        ShiftEngine.appendSimulatedPoint(
            state: &state,
            coordinate: coordinate,
            date: Date(),
            countsDistance: countsDistance,
            isJump: isJump
        )
        persist(force: persistNow)
        updateLiveActivity(force: true)
        haptic(countsDistance ? .light : .medium)
    }

    private func seedDevLocation() -> Coordinate {
        if let location = manager.location {
            return Coordinate(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude
            )
        }

        return state.lastLocation?.coordinate
            ?? state.activeShift?.startCoordinate
            ?? DevControl.fallbackLocation
    }

    func deleteShift(id: UUID) {
        let wasActive = state.activeShift?.id == id
        let wasClosed = state.shifts.contains { $0.id == id }
        ShiftEngine.deleteShift(id: id, state: &state)
        locallyDeletedShiftIDs.insert(id)

        if wasActive {
            endLiveActivity()
            manager.stopUpdatingLocation()
        }

        persist(force: true)

        if wasClosed {
            syncShiftDeleted?(id)
        }

        showToast("Műszak törölve")
    }

    func resetShifts() {
        let closedIDs = Set(state.shifts.map(\.id))
        locallyDeletedShiftIDs.formUnion(closedIDs)
        if let activeID = state.activeShift?.id {
            locallyDeletedShiftIDs.insert(activeID)
        }
        ShiftEngine.resetShifts(state: &state)
        endLiveActivity()
        manager.stopUpdatingLocation()
        persist(force: true)

        if !closedIDs.isEmpty {
            syncShiftsReset?(closedIDs)
        }

        showToast("Minden műszak törölve")
    }

    /// Clears the device-local shifts without creating cloud tombstones. Used
    /// when the account is deleted: the rows belonged to that account and must
    /// not survive to be migrated into the next account on this device.
    func clearLocalShifts() {
        locallyDeletedShiftIDs.formUnion(state.shifts.map(\.id))
        if let activeID = state.activeShift?.id {
            locallyDeletedShiftIDs.insert(activeID)
        }
        // The quarantined rows also belonged to that account: after deleting the
        // account nothing may be left behind for the next one.
        locallyDeletedShiftIDs.formUnion(state.quarantinedShifts.map(\.id))
        ShiftEngine.resetShifts(state: &state)
        state.quarantinedShifts = []
        endLiveActivity()
        manager.stopUpdatingLocation()
        persist(force: true)
        showToast("A fiók helyi műszakjai törölve")
    }

    /// Removes locally quarantined shifts (left behind by another account).
    func discardLocalShifts(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }

        locallyDeletedShiftIDs.formUnion(ids)
        if let active = state.activeShift, ids.contains(active.id) {
            state.activeShift = nil
            manager.stopUpdatingLocation()
        }
        state.shifts.removeAll { ids.contains($0.id) }
        state.quarantinedShifts.removeAll { ids.contains($0.id) }
        state.changeToken += 1
        persist(force: true)
    }

    // MARK: Quarantine (#23)

    /// Moves the given closed shifts into the quarantine. They stay on the
    /// device but are not part of `allShifts` (so the history, the statistics
    /// and the map do not show them) and the sync never uploads them.
    @discardableResult
    func quarantineShifts(ids: Set<UUID>) -> Set<UUID> {
        guard !ids.isEmpty else { return [] }

        let moved = state.shifts.filter { ids.contains($0.id) }
        guard !moved.isEmpty else { return [] }

        state.shifts.removeAll { ids.contains($0.id) }
        state.quarantinedShifts.append(contentsOf: moved)
        state.quarantinedShifts.sort { $0.startDate > $1.startDate }
        state.changeToken += 1
        persist(force: true)

        return Set(moved.map(\.id))
    }

    /// Moves every local shift into the quarantine, closing a shift that is
    /// still running: it belongs to the account being left behind, so its route
    /// must not end up in the next account's cloud.
    @discardableResult
    func quarantineAllLocalShifts() -> Set<UUID> {
        if state.activeShift != nil {
            ShiftEngine.stopShift(state: &state)
            endLiveActivity()
            manager.stopUpdatingLocation()
        }

        return quarantineShifts(ids: Set(state.shifts.map(\.id)))
    }

    /// Hands quarantined shifts back to the regular list. With an empty set
    /// every quarantined shift is restored.
    @discardableResult
    func restoreQuarantinedShifts(ids: Set<UUID> = []) -> Set<UUID> {
        let restored = ids.isEmpty
            ? state.quarantinedShifts
            : state.quarantinedShifts.filter { ids.contains($0.id) }
        guard !restored.isEmpty else { return [] }

        let restoredIDs = Set(restored.map(\.id))
        state.quarantinedShifts.removeAll { restoredIDs.contains($0.id) }
        state.shifts.append(contentsOf: restored)
        state.shifts.sort { $0.startDate > $1.startDate }
        state.changeToken += 1
        persist(force: true)

        return restoredIDs
    }

    func requestPermissionIfNeeded() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            requestAlwaysIfNeeded()
        case .authorizedAlways:
            break
        case .denied, .restricted:
            showToast("Engedélyezd a helyhozzáférést a Beállításokban")
        @unknown default:
            break
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: Persistence

    private func persist(force: Bool) {
        let now = Date()
        guard force || now.timeIntervalSince(lastSavedAt) > 6 else { return }

        // A state file we could not read must never be overwritten.
        guard !storeIsReadOnly else { return }

        if isPersisting {
            needsPersist = true
            return
        }
        beginPersistCycle()
    }

    /// Starts one persistence cycle. The expensive part (decoding the stored
    /// state for a merge, encoding and writing the snapshot) runs on
    /// `persistQueue`; only the snapshot capture and the small metadata merge
    /// stay on the main thread (#37).
    private func beginPersistCycle() {
        isPersisting = true
        needsPersist = false
        lastSavedAt = Date()
        beginPersistBackgroundTask()

        let observedToken = lastObservedStoreToken
        guard SharedStore.currentChangeToken() != observedToken else {
            startPersistWrite()
            return
        }

        // A Live Activity action (or another process) changed the store: read
        // its metadata off the main thread, then merge it into the current
        // memory state and save the result.
        let activeID = state.activeShift?.id
        let activeHasPoints = !(state.activeShift?.points.isEmpty ?? true)

        persistQueue.async { [weak self] in
            var loadedState: SharedState?
            switch SharedStore.loadMetadataResult() {
            case .success(let loaded):
                loadedState = loaded
            case .failure(let error):
                NSLog("[AppState] state reload before save failed: \(error.localizedDescription)")
            }

            // The active route is usually already in memory. Only read it when
            // the stored copy could be adopted without memory points.
            if let loaded = loadedState,
               let active = loaded.activeShift,
               active.points.isEmpty,
               active.id != activeID || !activeHasPoints {
                loadedState = Self.withActiveRouteLoaded(loaded)
            }

            DispatchQueue.main.async { [weak self] in
                self?.continuePersistAfterLoad(loadedState: loadedState)
            }
        }
    }

    private func continuePersistAfterLoad(loadedState: SharedState?) {
        if let stored = loadedState {
            state = SharedStateMerge.merge(
                memory: state,
                stored: stored,
                locallyDeletedIDs: locallyDeletedShiftIDs,
                locallyDeletedEventIDs: locallyDeletedEventIDs
            )
        }
        startPersistWrite()
    }

    private func startPersistWrite() {
        // A change that arrived during the metadata read is already part of
        // this snapshot, so the pending request is satisfied now.
        needsPersist = false
        handleActiveShiftStoppedByLiveActivity()

        let snapshot = state
        let deletedShifts = locallyDeletedShiftIDs
        let deletedEvents = locallyDeletedEventIDs
        let persistedRoutes = Self.closedRoutes(in: snapshot)

        persistQueue.async { [weak self] in
            let saved = SharedStore.save(snapshot)
            DispatchQueue.main.async { [weak self] in
                self?.finishPersistWrite(
                    saved: saved,
                    savedState: snapshot,
                    deletedShifts: deletedShifts,
                    deletedEvents: deletedEvents,
                    persistedRoutes: persistedRoutes
                )
            }
        }
    }

    private func finishPersistWrite(
        saved: Bool,
        savedState: SharedState,
        deletedShifts: Set<UUID>,
        deletedEvents: Set<UUID>,
        persistedRoutes: [UUID: [TrackPoint]]
    ) {
        isPersisting = false

        if saved {
            // Only the deletions and routes that were part of this snapshot
            // are settled; changes made while the write was running stay
            // pending for the next cycle.
            locallyDeletedShiftIDs.subtract(deletedShifts)
            locallyDeletedEventIDs.subtract(deletedEvents)
            lastObservedStoreToken = max(lastObservedStoreToken, savedState.changeToken)
            stripPersistedRoutePointsFromMemory(persistedRoutes)
        } else {
            NSLog("[AppState] save failed")
        }

        if needsPersist {
            beginPersistCycle()
        } else {
            endPersistBackgroundTask()
        }
    }

    private func handleActiveShiftStoppedByLiveActivity() {
        // The Live Activity may have stopped the shift while the app kept
        // tracking in the background. Stop the GPS and finish the card,
        // otherwise the tracker would run until the app is opened.
        if state.activeShift == nil, liveActivity != nil {
            endLiveActivity()
            manager.stopUpdatingLocation()
        } else if state.activeShift == nil, !isDevMode {
            manager.stopUpdatingLocation()
        }
    }

    /// Closed routes that carry points in this snapshot. Only these exact
    /// routes were written by the save, so only these can be stripped from
    /// memory afterwards without dropping newer points (#37).
    private static func closedRoutes(in state: SharedState) -> [UUID: [TrackPoint]] {
        var routes: [UUID: [TrackPoint]] = [:]
        for shift in state.shifts where !shift.points.isEmpty {
            routes[shift.id] = shift.points
        }
        for shift in state.quarantinedShifts where !shift.points.isEmpty {
            routes[shift.id] = shift.points
        }
        return routes
    }

    private func stripPersistedRoutePointsFromMemory(_ persistedRoutes: [UUID: [TrackPoint]]) {
        // Only strip when the route files are actually available and the save
        // succeeded. Without a route store the points live inline in the
        // metadata/UserDefaults fallback, so dropping them from memory would
        // hide the route from the map and the upload.
        guard SharedStore.usesRouteFiles, !persistedRoutes.isEmpty else { return }

        for index in state.shifts.indices {
            let shift = state.shifts[index]
            if let saved = persistedRoutes[shift.id], shift.points == saved {
                state.shifts[index].points = []
            }
        }
        for index in state.quarantinedShifts.indices {
            let shift = state.quarantinedShifts[index]
            if let saved = persistedRoutes[shift.id], shift.points == saved {
                state.quarantinedShifts[index].points = []
            }
        }
    }

    private func beginPersistBackgroundTask() {
        guard persistBackgroundTask == .invalid else { return }
        persistBackgroundTask = UIApplication.shared.beginBackgroundTask(
            withName: "DeliveryStat.Persist"
        ) { [weak self] in
            DispatchQueue.main.async {
                self?.endPersistBackgroundTask()
            }
        }
    }

    private func endPersistBackgroundTask() {
        guard persistBackgroundTask != .invalid else { return }
        let task = persistBackgroundTask
        persistBackgroundTask = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }

    /// Waits until every queued background save has finished. Used by tests
    /// that assert on the stored state right after an AppState mutation.
    @MainActor
    func flushPendingPersistence() async {
        while isPersisting || needsPersist {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// Re-reads the metadata store after the Live Activity (or another process)
    /// changed it. Route points collected in memory are merged back into the
    /// same shift. A failed read never replaces the in-memory state.
    ///
    /// The cheap change-token check runs first: when nothing changed the store
    /// is not decoded at all (#47). Closed routes stay in their own files and
    /// are loaded only by the shift detail view.
    func reloadFromStore() {
        guard shouldReloadFromStore() else { return }
        storeReloadGeneration += 1
        applyReloadResult(SharedStore.loadMetadataResult())
    }

    private func shouldReloadFromStore() -> Bool {
        stateLoadError != nil || SharedStore.currentChangeToken() != lastObservedStoreToken
    }

    /// Background variant used on foreground entry (#47): only the small
    /// metadata file is read off the main thread; the merge is applied on the
    /// main thread once the result is ready.
    private func reloadFromStoreInBackground(completion: @escaping () -> Void) {
        guard shouldReloadFromStore() else {
            completion()
            return
        }

        storeReloadGeneration += 1
        let generation = storeReloadGeneration
        let memory = state
        let deletedShifts = locallyDeletedShiftIDs
        let deletedEvents = locallyDeletedEventIDs

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = SharedStore.loadMetadataResult()
            switch result {
            case .failure(let error):
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.storeReloadGeneration == generation {
                        self.applyReloadFailure(error)
                    }
                    completion()
                }

            case .success(let loaded):
                guard let stored = loaded else {
                    DispatchQueue.main.async { completion() }
                    return
                }

                let previousClosed = Dictionary(
                    memory.shifts.map { ($0.id, $0.syncTimestamp) },
                    uniquingKeysWith: { _, newest in newest }
                )
                let merged = Self.withActiveRouteLoaded(
                    SharedStateMerge.merge(
                        memory: memory,
                        stored: stored,
                        locallyDeletedIDs: deletedShifts,
                        locallyDeletedEventIDs: deletedEvents
                    )
                )

                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.storeReloadGeneration == generation {
                        self.applyReloadedState(
                            stored: stored,
                            merged: merged,
                            previousClosed: previousClosed
                        )
                    }
                    completion()
                }
            }
        }
    }

    private func applyReloadResult(_ result: Result<SharedState?, Error>) {
        switch result {
        case .success(let loaded):
            guard let loaded else { return }
            let previousClosed = Dictionary(
                state.shifts.map { ($0.id, $0.syncTimestamp) },
                uniquingKeysWith: { _, newest in newest }
            )
            let merged = Self.withActiveRouteLoaded(
                SharedStateMerge.merge(
                    memory: state,
                    stored: loaded,
                    locallyDeletedIDs: locallyDeletedShiftIDs,
                    locallyDeletedEventIDs: locallyDeletedEventIDs
                )
            )
            applyReloadedState(stored: loaded, merged: merged, previousClosed: previousClosed)

        case .failure(let error):
            applyReloadFailure(error)
        }
    }

    private func applyReloadFailure(_ error: Error) {
        // Do not switch the whole session to read-only here: the store is
        // often only locked for a moment by another process. The memory state is
        // kept, `persist` keeps writing, and the next successful read heals
        // this warning.
        NSLog("[AppState] reload failed: \(error.localizedDescription)")
        stateLoadError = "A mentett állapot most nem olvasható. A munkamenet adatai a memóriában megvannak, a mentés továbbra is működik."
    }

    private func applyReloadedState(
        stored: SharedState,
        merged: SharedState,
        previousClosed: [UUID: Date]
    ) {
        // A previous read failure is no longer relevant.
        stateLoadError = nil
        lastObservedStoreToken = stored.changeToken
        state = merged

        // Closed shifts created or edited by a Live Activity action must join the sync
        // queue. The combined callback marks the row dirty and starts a sync.
        for shift in state.shifts {
            if let previous = previousClosed[shift.id],
               abs(previous.timeIntervalSince(shift.syncTimestamp)) < 0.001 {
                continue
            }
            syncShiftChanged?(shift.id)
        }

        if state.activeShift == nil {
            manager.stopUpdatingLocation()
        }
    }

    /// Replaces the closed shifts with a merged local/remote list. The active
    /// shift is preserved and is never overwritten by a remote row.
    ///
    /// Closed route points live in the route store (#47), never in the
    /// in-memory metadata: a pulled shift is stripped before it enters
    /// `state.shifts`, and its remote route is written to the route file only
    /// when the local route is missing or shorter.
    func applySyncedShifts(_ remoteShifts: [Shift], deletedIDs: Set<UUID>) {
        var kept = state.shifts.filter { !deletedIDs.contains($0.id) }
        let activeID = state.activeShift?.id

        for rawShift in remoteShifts where rawShift.id != activeID {
            let incomingRoute = rawShift.points
            let incoming = rawShift.withoutRoutePoints()

            // A freshly closed shift can still carry its points in memory
            // until the background save finishes. Persist them before newer
            // metadata could replace the in-memory copy.
            if let existing = kept.first(where: { $0.id == incoming.id }),
               !existing.points.isEmpty {
                let localCount = SharedStore.loadRoute(for: existing.id).count
                if existing.points.count > localCount {
                    SharedStore.saveRoute(existing.points, for: existing.id)
                }
            }

            // Adopt the remote route only when it is complete enough; a pull
            // with an older/smaller route must not shorten the local one.
            if !incomingRoute.isEmpty {
                let localCount = SharedStore.loadRoute(for: incoming.id).count
                if SharedStore.shouldAdoptRemoteRoute(
                    localPointCount: localCount,
                    remotePointCount: incomingRoute.count
                ) {
                    SharedStore.saveRoute(incomingRoute, for: incoming.id)
                }
            }

            if let index = kept.firstIndex(where: { $0.id == incoming.id }) {
                let existing = kept[index]
                // Route points are stored in separate files and may not be in
                // memory: compare metadata only. An unchanged pull must not
                // rewrite the store on each foreground entry (#36, #47).
                if existing.withoutRoutePoints() == incoming {
                    continue
                }
                kept[index] = incoming
            } else {
                kept.append(incoming)
            }
        }

        let merged = kept.sorted { $0.startDate > $1.startDate }

        // A pull re-returns every row (`gte since`), so an unchanged result is
        // the normal case. Bumping the token and forcing a save here would
        // rewrite the store on each foreground entry (#36).
        guard merged.map({ $0.withoutRoutePoints() })
            != state.shifts.map({ $0.withoutRoutePoints() }) else {
            return
        }

        state.shifts = merged
        state.changeToken += 1
        persist(force: true)
    }

    /// Makes sure the running shift has its route points in memory for
    /// tracking. Closed shift routes are loaded lazily by the detail view (#47).
    private static func withActiveRouteLoaded(_ state: SharedState) -> SharedState {
        guard var active = state.activeShift, active.points.isEmpty else { return state }
        let points = SharedStore.loadRoute(for: active.id)
        guard !points.isEmpty else { return state }
        active.points = points
        var copy = state
        copy.activeShift = active
        return copy
    }

    // MARK: Location handling

    private func requestAlwaysIfNeeded() {
        guard !didRequestAlways else { return }
        didRequestAlways = true
        manager.requestAlwaysAuthorization()
    }

    private func startTracking() {
        guard !isDevMode else { return }

        guard CLLocationManager.locationServicesEnabled() else {
            showToast("A helymeghatározás ki van kapcsolva")
            return
        }

        // Setting this without the location background mode raises an
        // exception, so verify the generated Info.plist first.
        manager.allowsBackgroundLocationUpdates = supportsBackgroundLocation
        manager.showsBackgroundLocationIndicator = supportsBackgroundLocation
        manager.pausesLocationUpdatesAutomatically = false
        manager.startUpdatingLocation()
    }

    private var supportsBackgroundLocation: Bool {
        let value = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes")

        if let modes = value as? [String] {
            return modes.contains("location")
        }

        if let mode = value as? String {
            return mode.contains("location")
        }

        return false
    }

    private func currentCoordinate() -> Coordinate? {
        if isDevMode {
            return devLocation
        }

        guard let location = currentLocation,
              location.horizontalAccuracy >= 0,
              location.horizontalAccuracy < 100 else {
            return nil
        }

        return Coordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
    }

    private func handle(locations: [CLLocation]) {
        guard !isDevMode else { return }
        guard !locations.isEmpty else { return }

        // iOS delivers a batch after the app was in the background (or when
        // updates were deferred). Handling only `locations.last` drops the
        // intermediate samples: the map shows one straight jump and the
        // distance is under-measured, because `appendPoint` sums the distance
        // between consecutive points.
        let usable = locations
            .filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }
            // A fix from the future means the device clock is off; a small
            // slack keeps a slightly ahead clock working.
            .filter { $0.timestamp.timeIntervalSinceNow < 5 }
            // The batch is not guaranteed to be ordered.
            .sorted { $0.timestamp < $1.timestamp }

        guard let newest = usable.last else { return }
        let newestIsFresh = abs(newest.timestamp.timeIntervalSinceNow) < 45

        if state.activeShift != nil {
            ShiftEngine.appendPoints(
                state: &state,
                samples: usable.map { location in
                    (
                        coordinate: Coordinate(
                            latitude: location.coordinate.latitude,
                            longitude: location.coordinate.longitude
                        ),
                        date: location.timestamp
                    )
                }
            )
        } else if newestIsFresh {
            // Only a fresh fix may become the "current position": a cached
            // replay from hours ago would put the marker in the wrong place.
            state.lastLocation = TrackPoint(
                coordinate: Coordinate(
                    latitude: newest.coordinate.latitude,
                    longitude: newest.coordinate.longitude
                ),
                timestamp: newest.timestamp
            )
        }

        if newestIsFresh {
            currentLocation = newest
        }

        persist(force: false)
        updateLiveActivity()
    }

    private func authorizationChanged(to status: CLAuthorizationStatus) {
        authorizationStatus = status

        switch status {
        case .authorizedAlways:
            if state.activeShift != nil, !isDevMode {
                startTracking()
            }
        case .authorizedWhenInUse:
            if state.activeShift != nil, !isDevMode {
                startTracking()
                requestAlwaysIfNeeded()
            }
        case .denied, .restricted:
            manager.stopUpdatingLocation()
        case .notDetermined:
            break
        @unknown default:
            break
        }
    }

    // MARK: Feedback

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard state.settings.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private func showToast(_ message: String) {
        toast = message

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, self.toast == message else { return }
            self.toast = nil
        }
    }
}

// MARK: - CLLocationManagerDelegate

extension AppState: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationChanged(to: manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        handle(locations: locations)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .denied {
            showToast("A helyhozzáférés le van tiltva")
        }
    }
}
