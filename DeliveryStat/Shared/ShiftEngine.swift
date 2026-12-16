import Foundation

// MARK: - Shift engine

/// Pure state transitions shared by the app and the widget extension.
/// Keeping them here means an interactive widget button behaves exactly
/// like the same button inside the app.
enum ShiftEngine {
    @discardableResult
    static func startShift(
        state: inout SharedState,
        at coordinate: Coordinate?,
        date: Date = Date()
    ) -> Shift {
        if let active = state.activeShift {
            return active
        }

        var shift = Shift(
            startDate: date,
            startLatitude: coordinate?.latitude,
            startLongitude: coordinate?.longitude,
            updatedAt: date
        )

        if let coordinate {
            shift.points = [TrackPoint(coordinate: coordinate, timestamp: date)]
            state.lastLocation = TrackPoint(coordinate: coordinate, timestamp: date)
        }

        state.activeShift = shift
        state.changeToken += 1
        return shift
    }

    @discardableResult
    static func stopShift(state: inout SharedState, at date: Date = Date()) -> Shift? {
        guard var shift = state.activeShift else { return nil }

        shift.endDate = date
        shift.updatedAt = date
        state.shifts.insert(shift, at: 0)
        state.activeShift = nil
        state.changeToken += 1
        return shift
    }

    static func appendPoint(
        state: inout SharedState,
        coordinate: Coordinate,
        date: Date = Date()
    ) {
        let point = TrackPoint(coordinate: coordinate, timestamp: date)
        state.lastLocation = point

        guard var shift = state.activeShift else { return }

        if let last = shift.points.last {
            let distance = last.coordinate.distance(to: coordinate)
            let elapsed = max(date.timeIntervalSince(last.timestamp), 0.001)

            // Ignore tiny GPS noise and impossible jumps.
            if distance < 4 { return }
            if distance / elapsed > 45 { return }

            shift.distanceMeters += distance
        }

        if shift.startLatitude == nil {
            shift.startLatitude = coordinate.latitude
            shift.startLongitude = coordinate.longitude
        }

        shift.points.append(point)
        state.activeShift = shift
    }

    /// Appends a whole batch of fixes. iOS hands over everything it buffered
    /// while the app was in the background (or when updates were deferred), so
    /// dropping all but the last sample both shortens the drawn route and
    /// under-measures `distanceMeters`. Samples that predate the active shift,
    /// GPS noise and impossible jumps are still rejected by `appendPoint`.
    static func appendPoints(
        state: inout SharedState,
        samples: [(coordinate: Coordinate, date: Date)]
    ) {
        guard let shiftStart = state.activeShift?.startDate else { return }

        for sample in samples.sorted(by: { $0.date < $1.date }) where sample.date >= shiftStart {
            appendPoint(state: &state, coordinate: sample.coordinate, date: sample.date)
        }
    }

    /// Appends a simulated point from DevMode. Unlike `appendPoint`, this
    /// skips the GPS-noise and speed filters so arrow taps and teleports are
    /// always recorded. A teleport can opt out of distance accumulation so
    /// the jump does not inflate the measured route.
    static func appendSimulatedPoint(
        state: inout SharedState,
        coordinate: Coordinate,
        date: Date = Date(),
        countsDistance: Bool = true,
        isJump: Bool = false
    ) {
        let point = TrackPoint(coordinate: coordinate, timestamp: date, isJump: isJump ? true : nil)
        state.lastLocation = point

        guard var shift = state.activeShift else { return }

        if countsDistance, let last = shift.points.last {
            let distance = last.coordinate.distance(to: coordinate)
            if distance >= 0.5 {
                shift.distanceMeters += distance
            }
        }

        if shift.startLatitude == nil {
            shift.startLatitude = coordinate.latitude
            shift.startLongitude = coordinate.longitude
        }

        shift.points.append(point)
        state.activeShift = shift
    }

    enum OrderEventRejection: Error, Equatable {
        case noActiveShift
        case noPosition
        case noOpenPickup
    }

    /// Adds a pickup or drop-off. A drop-off is rejected when there is no
    /// undelivered pickup: `pickupCount >= dropCount >= 0` holds for every
    /// recorded shift (app, widget, Live Activity and DevMode alike).
    static func recordEvent(
        state: inout SharedState,
        kind: OrderKind,
        at coordinate: Coordinate?,
        date: Date = Date()
    ) -> Result<OrderEvent, OrderEventRejection> {
        guard var shift = state.activeShift else { return .failure(.noActiveShift) }

        if kind == .dropoff, !shift.canDropoff {
            return .failure(.noOpenPickup)
        }

        let resolved = coordinate
            ?? shift.points.last?.coordinate
            ?? state.lastLocation?.coordinate
            ?? shift.startCoordinate

        guard let resolved else { return .failure(.noPosition) }

        let event = OrderEvent(kind: kind, coordinate: resolved, timestamp: date)
        shift.events.append(event)
        shift.updatedAt = date
        state.activeShift = shift
        state.lastLocation = TrackPoint(coordinate: resolved, timestamp: date)
        state.changeToken += 1
        return .success(event)
    }

    @discardableResult
    static func addEvent(
        state: inout SharedState,
        kind: OrderKind,
        at coordinate: Coordinate?,
        date: Date = Date()
    ) -> OrderEvent? {
        switch recordEvent(state: &state, kind: kind, at: coordinate, date: date) {
        case .success(let event):
            return event
        case .failure:
            return nil
        }
    }

    /// Stores the amount the user actually earned during a shift.
    /// Passing `nil` clears it (the shift then does not count toward earnings).
    /// Returns false when the value was already the same, so an unrelated
    /// `onAppear` cannot bump `updatedAt` and trigger a sync.
    @discardableResult
    static func setPayout(_ payout: Int?, for id: UUID, state: inout SharedState) -> Bool {
        let clamped = payout.map { min(max($0, 0), Payout.maximumValue) }
        let now = Date()

        if var shift = state.activeShift, shift.id == id {
            guard shift.payout != clamped else { return false }
            shift.payout = clamped
            shift.updatedAt = now
            state.activeShift = shift
            state.changeToken += 1
            return true
        }

        if let index = state.shifts.firstIndex(where: { $0.id == id }) {
            guard state.shifts[index].payout != clamped else { return false }
            state.shifts[index].payout = clamped
            state.shifts[index].updatedAt = now
            state.changeToken += 1
            return true
        }

        return false
    }

    /// Updates the restaurant label attached to a recorded order event.
    /// Returns false when nothing changed (same trimmed value).
    @discardableResult
    static func setEventRestaurant(
        eventID: UUID,
        restaurant: String?,
        state: inout SharedState
    ) -> Bool {
        let value = normalizedRestaurant(restaurant)

        if var active = state.activeShift,
           let index = active.events.firstIndex(where: { $0.id == eventID }) {
            guard normalizedRestaurant(active.events[index].restaurantName) != value else {
                return false
            }
            active.events[index].restaurantName = value
            active.updatedAt = Date()
            state.activeShift = active
            state.changeToken += 1
            return true
        }

        for shiftIndex in state.shifts.indices {
            if let eventIndex = state.shifts[shiftIndex].events.firstIndex(where: { $0.id == eventID }) {
                guard normalizedRestaurant(state.shifts[shiftIndex].events[eventIndex].restaurantName) != value else {
                    return false
                }
                state.shifts[shiftIndex].events[eventIndex].restaurantName = value
                state.shifts[shiftIndex].updatedAt = Date()
                state.changeToken += 1
                return true
            }
        }

        return false
    }

    /// Trimmed restaurant label, or nil when the field is blank.
    static func normalizedRestaurant(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func deleteShift(id: UUID, state: inout SharedState) {
        if state.activeShift?.id == id {
            state.activeShift = nil
        }
        state.shifts.removeAll { $0.id == id }
        state.changeToken += 1
    }

    static func resetShifts(state: inout SharedState) {
        state.activeShift = nil
        state.shifts = []
        state.lastLocation = nil
        state.changeToken += 1
    }
}

// MARK: - Payout

/// Parsing and formatting for the payout field. Shared by the app and the
/// widget so the displayed value and the stored value always agree.
enum Payout {
    static let maximumDigits = 8
    static let maximumValue = 99_999_999

    /// Parses user input: grouping separators and every other non-digit are
    /// ignored, the value is truncated to `maximumDigits` digits and clamped.
    /// An empty field returns nil, which clears the payout.
    ///
    /// `Int(digits)` alone used to return nil on overflow, and the UI turned
    /// that into "delete the payout".
    static func parse(_ raw: String) -> Int? {
        let digits = String(raw.filter { "0123456789".contains($0) }.prefix(maximumDigits))
        guard !digits.isEmpty, let value = Int(digits) else { return nil }
        return min(max(value, 0), maximumValue)
    }

    static func format(_ value: Int?) -> String {
        guard let value else { return "" }
        return format(value)
    }

    /// One cached formatter so the payout field groups exactly like the money
    /// labels in the UI (#38). `ShiftEngine` is linked into the widget, which
    /// cannot see the app's `AppFormat`, hence the locale duplicated here.
    private static let groupingFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    static func format(_ value: Int) -> String {
        groupingFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

// MARK: - Account switch policy

/// Decides what happens to the device-local shifts when a session appears.
///
/// The guest -> account migration must happen exactly once on a device. Any
/// later account on the same device must not receive the previous account's
/// rows, otherwise private shift data leaks into the new user's cloud.
enum AccountSwitchPolicy {
    enum Decision: Equatable {
        /// First account on this device: local (guest) shifts may be uploaded.
        case migrateGuestData
        /// Same account signing in again: the existing queue stays valid.
        case reuseCurrentAccount
        /// A different account: local rows must never be uploaded into it.
        case quarantineLocalData
    }

    static func decision(
        signedInUserID: UUID,
        previousUserID: UUID?,
        hasMigratedBefore: Bool
    ) -> Decision {
        if previousUserID == signedInUserID {
            return .reuseCurrentAccount
        }
        if previousUserID == nil && !hasMigratedBefore {
            return .migrateGuestData
        }
        return .quarantineLocalData
    }
}

// MARK: - Merge decisions

/// Which side wins when a pulled row meets a local one.
///
/// The server stamps `updated_at` with its own clock (the DB trigger overwrites
/// whatever the client sends), so comparing it with a device-clock stamp picks
/// the wrong winner whenever the clocks disagree. Instead the journal remembers
/// the local stamp the cloud already holds for each row:
///
/// - local stamp == uploaded stamp: nothing changed locally, the remote wins;
/// - local stamp newer: the user edited the row after the last sync, it wins.
///
/// The server value is only used as a fallback before the first sync.
enum ShiftMerge {
    /// - Parameters:
    ///   - localUpdatedAt: the local `Shift.syncTimestamp`.
    ///   - uploadedUpdatedAt: local stamp that matched the cloud at the end of
    ///     the last sync (nil while the row has never been synced).
    ///   - remoteUpdatedAt: server timestamp of the incoming row.
    static func shouldTakeRemote(
        localUpdatedAt: Date,
        uploadedUpdatedAt: Date?,
        remoteUpdatedAt: Date
    ) -> Bool {
        if let uploadedUpdatedAt {
            return localUpdatedAt <= uploadedUpdatedAt
        }
        return localUpdatedAt <= remoteUpdatedAt
    }
}

// MARK: - State merge

/// Combines the in-memory state with the state another process (the widget)
/// wrote to the App Group. The app and the widget write the whole state to one
/// file, so a plain overwrite would drop whichever side wrote last.
enum SharedStateMerge {
    /// - Closed shifts are unioned by id; the newer `syncTimestamp` wins.
    /// - A locally deleted shift is never resurrected from a stale file.
    /// - The active shift survives: if both sides tracked the same shift, route
    ///   points and order events are unioned.
    /// - Settings come from memory (the UI is the writer); `lastLocation` comes
    ///   from whichever side is newer; the change token is the higher one.
    ///
    /// - Parameter locallyDeletedIDs: ids this app instance deleted since the
    ///   last save. Without them a stale stored copy would bring the shift back.
    static func merge(
        memory: SharedState,
        stored: SharedState,
        locallyDeletedIDs: Set<UUID> = []
    ) -> SharedState {
        var result = memory

        var closedByID = Dictionary(
            memory.shifts.map { ($0.id, $0) },
            uniquingKeysWith: { first, second in
                first.syncTimestamp >= second.syncTimestamp ? first : second
            }
        )
        for shift in stored.shifts where !locallyDeletedIDs.contains(shift.id) {
            if let existing = closedByID[shift.id] {
                if shift.syncTimestamp > existing.syncTimestamp {
                    closedByID[shift.id] = shift
                }
            } else if memory.activeShift?.id == shift.id {
                // The widget closed the active shift while the app was open.
                closedByID[shift.id] = shift
                result.activeShift = nil
            } else if stored.changeToken > memory.changeToken {
                // The other process wrote after our last save.
                closedByID[shift.id] = shift
            }
        }
        result.shifts = closedByID.values.sorted { $0.startDate > $1.startDate }

        // Quarantined rows follow the same rules (newer stamp wins, locally
        // deleted stays deleted), but they never join the regular list.
        var quarantinedByID = Dictionary(
            memory.quarantinedShifts.map { ($0.id, $0) },
            uniquingKeysWith: { first, second in
                first.syncTimestamp >= second.syncTimestamp ? first : second
            }
        )
        for shift in stored.quarantinedShifts where !locallyDeletedIDs.contains(shift.id) {
            if let existing = quarantinedByID[shift.id] {
                if shift.syncTimestamp > existing.syncTimestamp {
                    quarantinedByID[shift.id] = shift
                }
            } else {
                quarantinedByID[shift.id] = shift
            }
        }
        result.quarantinedShifts = quarantinedByID.values
            .filter { closedByID[$0.id] == nil }
            .sorted { $0.startDate > $1.startDate }

        if let memoryActive = result.activeShift {
            if let storedActive = stored.activeShift, storedActive.id == memoryActive.id {
                result.activeShift = mergeActive(memoryActive, storedActive)
            }
        } else if memory.activeShift == nil,
                  let storedActive = stored.activeShift,
                  !locallyDeletedIDs.contains(storedActive.id),
                  stored.changeToken > memory.changeToken {
            // The widget started a shift while the app was not tracking it.
            result.activeShift = storedActive
        }

        if let storedLocation = stored.lastLocation {
            let memoryDate = memory.lastLocation?.timestamp ?? .distantPast
            if storedLocation.timestamp > memoryDate {
                result.lastLocation = storedLocation
            }
        }

        result.changeToken = max(memory.changeToken, stored.changeToken)
        return result
    }

    private static func mergeActive(_ memory: Shift, _ stored: Shift) -> Shift {
        var merged = memory

        var knownPoints = Set(merged.points.map { $0.id })
        for point in stored.points where !knownPoints.contains(point.id) {
            merged.points.append(point)
            knownPoints.insert(point.id)
        }
        merged.points.sort { $0.timestamp < $1.timestamp }

        var knownEvents = Set(merged.events.map { $0.id })
        for event in stored.events where !knownEvents.contains(event.id) {
            merged.events.append(event)
            knownEvents.insert(event.id)
        }
        merged.events.sort { $0.timestamp < $1.timestamp }

        merged.distanceMeters = max(merged.distanceMeters, stored.distanceMeters)
        return merged
    }
}
