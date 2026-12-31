import Foundation

// MARK: - Shift engine

/// Pure state transitions shared by the app and the Live Activity extension.
/// Keeping them here means a Live Activity action behaves exactly
/// like the same action inside the app.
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
        shift.odometerFilter = nil
        state.shifts.insert(shift, at: 0)
        state.activeShift = nil
        state.changeToken += 1
        return shift
    }

    /// Filter parameters for recording the route and the odometer from GPS
    /// fixes (#48). Walking to the restaurant/customer and GPS drift around
    /// the events used to add ~9% to the measured distance.
    private enum GPSFilter {
        /// Exponential smoothing time constant for dense fixes (seconds).
        static let smoothingTimeConstant: TimeInterval = 5
        /// Dense fixes are smoothed with at least this weight so the track
        /// still follows real turns.
        static let minimumSmoothingAlpha = 0.2
        /// Smaller displacements are GPS noise and do not move the odometer
        /// anchor.
        static let minimumAnchorDistance = 15.0
        /// Walking pace (~7.2 km/h) and slower is not counted as driving
        /// distance; it stays visible on the route.
        static let minimumCountingSpeed = 2.0
        static let maximumSpeed = 45.0
        static let minimumRouteStep = 4.0
        /// A slow or stationary anchor is rebased after this long, otherwise
        /// a walk or a stop keeps the anchor in the past and the average speed
        /// from it never reaches the counting threshold again. Must stay above
        /// minimumAnchorDistance / minimumCountingSpeed (7.5 s).
        static let anchorRebaseInterval: TimeInterval = 10
    }

    static func appendPoint(
        state: inout SharedState,
        coordinate: Coordinate,
        date: Date = Date()
    ) {
        let rawPoint = TrackPoint(coordinate: coordinate, timestamp: date)
        state.lastLocation = rawPoint

        guard var shift = state.activeShift else { return }

        if shift.startLatitude == nil {
            shift.startLatitude = coordinate.latitude
            shift.startLongitude = coordinate.longitude
        }

        var filter: OdometerFilterState
        if let stored = shift.odometerFilter {
            filter = stored
        } else if let last = shift.points.last {
            // Active shift saved by an older version: continue from its last
            // stored point instead of starting a new anchor.
            filter = OdometerFilterState(
                filtered: last.coordinate,
                filteredAt: last.timestamp,
                anchor: last.coordinate,
                anchorAt: last.timestamp
            )
        } else {
            // First fix after a start without a position.
            shift.points.append(rawPoint)
            shift.odometerFilter = OdometerFilterState(
                filtered: coordinate,
                filteredAt: date,
                anchor: coordinate,
                anchorAt: date
            )
            state.activeShift = shift
            return
        }

        let elapsedSinceFilter = max(date.timeIntervalSince(filter.filteredAt), 0.001)
        let jumpDistance = filter.filtered.distance(to: coordinate)

        // Reject impossible jumps before they can pollute the smoothed track.
        guard jumpDistance / elapsedSinceFilter <= GPSFilter.maximumSpeed else { return }

        // Dense fixes are smoothed strongly; sparse batch fixes catch up at once.
        let alpha = min(
            1,
            max(
                GPSFilter.minimumSmoothingAlpha,
                elapsedSinceFilter / GPSFilter.smoothingTimeConstant
            )
        )
        let smoothed = Coordinate(
            latitude: filter.filtered.latitude
                + alpha * (coordinate.latitude - filter.filtered.latitude),
            longitude: filter.filtered.longitude
                + alpha * (coordinate.longitude - filter.filtered.longitude)
        )
        filter.filtered = smoothed
        filter.filteredAt = date

        // Odometer: only count a segment that leaves the anchor at driving
        // speed. While the user walks or GPS drift wanders, the anchor is
        // rebased without counting so the old timestamp cannot keep the
        // average speed from the anchor below the threshold for the rest of
        // the shift (#38).
        let anchorDistance = filter.anchor.distance(to: smoothed)
        let elapsedSinceAnchor = max(date.timeIntervalSince(filter.anchorAt), 0.001)
        let speed = anchorDistance / elapsedSinceAnchor
        if anchorDistance >= GPSFilter.minimumAnchorDistance,
           speed >= GPSFilter.minimumCountingSpeed,
           speed <= GPSFilter.maximumSpeed {
            shift.distanceMeters += anchorDistance
            filter.anchor = smoothed
            filter.anchorAt = date
        } else if speed > GPSFilter.maximumSpeed
                    || elapsedSinceAnchor >= GPSFilter.anchorRebaseInterval
                    || (anchorDistance >= GPSFilter.minimumAnchorDistance
                        && speed < GPSFilter.minimumCountingSpeed) {
            filter.anchor = smoothed
            filter.anchorAt = date
        }

        // Route: keep the original ~4 m resolution, but on the smoothed track.
        if let last = shift.points.last {
            let routeDistance = last.coordinate.distance(to: smoothed)
            let routeElapsed = max(date.timeIntervalSince(last.timestamp), 0.001)
            if routeDistance >= GPSFilter.minimumRouteStep,
               routeDistance / routeElapsed <= GPSFilter.maximumSpeed {
                shift.points.append(TrackPoint(coordinate: smoothed, timestamp: date))
            }
        } else {
            shift.points.append(TrackPoint(coordinate: smoothed, timestamp: date))
        }

        shift.odometerFilter = filter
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

        // Simulated movement is trusted as-is: restart the odometer anchor so
        // a later real fix continues from the simulated position.
        shift.odometerFilter = OdometerFilterState(
            filtered: coordinate,
            filteredAt: date,
            anchor: coordinate,
            anchorAt: date
        )
        shift.points.append(point)
        state.activeShift = shift
    }

    enum OrderEventRejection: Error, Equatable {
        case noActiveShift
        case noPosition
        case noOpenPickup
    }

    enum EventDeletionRejection: Error, Equatable {
        case notFound
        case breaksOrderInvariant
    }

    enum EventAdditionRejection: Error, Equatable {
        case shiftNotFound
        case noOpenPickup
        case invalidTimestamp
        case invalidCoordinate
    }

    /// Adds a pickup or drop-off. A drop-off is rejected when there is no
    /// undelivered pickup: `pickupCount >= dropCount >= 0` holds for every
    /// recorded shift (app, Live Activity and DevMode alike).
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

    /// Adds a pickup or drop-off to a closed shift after the fact (#45). The
    /// timestamp must stay within the closed shift interval, the coordinate
    /// must be valid and a drop-off still needs an undelivered pickup
    /// (`pickupCount >= eventDropCount`). The event is inserted in chronological
    /// order and only the shift's events/updatedAt/changeToken change: the
    /// recorded route points, route file and distance stay untouched.
    static func addEventToClosedShift(
        shiftID: UUID,
        kind: OrderKind,
        coordinate: Coordinate,
        timestamp: Date,
        restaurant: String? = nil,
        state: inout SharedState,
        date: Date = Date()
    ) -> Result<OrderEvent, EventAdditionRejection> {
        guard let index = state.shifts.firstIndex(where: { $0.id == shiftID }) else {
            return .failure(.shiftNotFound)
        }

        guard coordinate.latitude.isFinite,
              coordinate.longitude.isFinite,
              abs(coordinate.latitude) <= 90,
              abs(coordinate.longitude) <= 180 else {
            return .failure(.invalidCoordinate)
        }

        let shift = state.shifts[index]
        guard let endDate = shift.endDate,
              timestamp >= shift.startDate,
              timestamp <= endDate else {
            return .failure(.invalidTimestamp)
        }

        if kind == .dropoff, !shift.canDropoff {
            return .failure(.noOpenPickup)
        }

        let event = OrderEvent(
            kind: kind,
            coordinate: coordinate,
            timestamp: timestamp,
            restaurantName: normalizedRestaurant(restaurant)
        )

        var events = shift.events
        events.append(event)
        events.sort { $0.timestamp < $1.timestamp }
        guard preservesOrderInvariant(events) else {
            return .failure(.noOpenPickup)
        }

        state.shifts[index].events = events
        state.shifts[index].updatedAt = date
        state.changeToken += 1
        return .success(event)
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

    /// Removes the most recently recorded order event from the active shift.
    /// Works for events recorded in the app or the Live Activity:
    /// callers only have to merge the shared store into memory first.
    /// Returns the removed event, or nil when there was nothing to undo or
    /// removing it would break `pickupCount >= eventDropCount`.
    @discardableResult
    static func undoLastEvent(
        state: inout SharedState,
        date: Date = Date()
    ) -> OrderEvent? {
        guard var shift = state.activeShift,
              let index = latestEventIndex(in: shift.events) else {
            return nil
        }

        var events = shift.events
        let removed = events.remove(at: index)
        guard preservesOrderInvariant(events) else { return nil }

        shift.events = events
        shift.updatedAt = date
        state.activeShift = shift
        state.changeToken += 1
        return removed
    }

    private static func latestEventIndex(in events: [OrderEvent]) -> Int? {
        events.indices.max { lhs, rhs in
            let left = events[lhs]
            let right = events[rhs]
            if left.timestamp == right.timestamp { return lhs < rhs }
            return left.timestamp < right.timestamp
        }
    }

    /// Removes a single recorded order event from the active or a closed shift.
    /// A removal that would leave fewer pickups than drop-offs is rejected and
    /// leaves the state (including `updatedAt` and `changeToken`) untouched.
    @discardableResult
    static func deleteEvent(
        eventID: UUID,
        state: inout SharedState,
        date: Date = Date()
    ) -> Result<OrderEvent, EventDeletionRejection> {
        if var active = state.activeShift,
           let index = active.events.firstIndex(where: { $0.id == eventID }) {
            switch removeEventKeepingInvariant(at: index, from: &active.events) {
            case .success(let removed):
                active.updatedAt = date
                state.activeShift = active
                state.changeToken += 1
                return .success(removed)
            case .failure(let rejection):
                return .failure(rejection)
            }
        }

        for shiftIndex in state.shifts.indices {
            guard let eventIndex = state.shifts[shiftIndex].events
                .firstIndex(where: { $0.id == eventID }) else {
                continue
            }
            var events = state.shifts[shiftIndex].events
            switch removeEventKeepingInvariant(at: eventIndex, from: &events) {
            case .success(let removed):
                state.shifts[shiftIndex].events = events
                state.shifts[shiftIndex].updatedAt = date
                state.changeToken += 1
                return .success(removed)
            case .failure(let rejection):
                return .failure(rejection)
            }
        }

        return .failure(.notFound)
    }

    /// Removes the event at `index` only when doing so keeps
    /// `pickupCount >= eventDropCount`; otherwise `events` is left untouched.
    private static func removeEventKeepingInvariant(
        at index: Int,
        from events: inout [OrderEvent]
    ) -> Result<OrderEvent, EventDeletionRejection> {
        var remaining = events
        let removed = remaining.remove(at: index)
        guard preservesOrderInvariant(remaining) else {
            return .failure(.breaksOrderInvariant)
        }
        events = remaining
        return .success(removed)
    }

    private static func preservesOrderInvariant(_ events: [OrderEvent]) -> Bool {
        var pickups = 0
        var dropoffs = 0
        for event in events {
            if event.kind == .pickup { pickups += 1 }
            if event.kind == .dropoff { dropoffs += 1 }
        }
        return pickups >= dropoffs
    }

    /// Edits the timestamp and/or coordinate of a recorded order event in an
    /// active or closed shift. The new timestamp must stay within the shift
    /// interval and the events are kept in chronological order afterwards.
    /// Returns false when the event is missing, a value is invalid or nothing
    /// changed (so an unchanged form does not bump `updatedAt` or the token).
    @discardableResult
    static func updateEvent(
        eventID: UUID,
        timestamp: Date? = nil,
        coordinate: Coordinate? = nil,
        state: inout SharedState
    ) -> Bool {
        if var active = state.activeShift,
           let index = active.events.firstIndex(where: { $0.id == eventID }) {
            var event = active.events[index]
            guard applyEventChanges(
                &event,
                timestamp: timestamp,
                coordinate: coordinate,
                shiftStart: active.startDate,
                shiftEnd: active.endDate
            ) else {
                return false
            }
            active.events[index] = event
            active.events.sort { $0.timestamp < $1.timestamp }
            active.updatedAt = Date()
            state.activeShift = active
            state.changeToken += 1
            return true
        }

        for shiftIndex in state.shifts.indices {
            guard let eventIndex = state.shifts[shiftIndex].events
                .firstIndex(where: { $0.id == eventID }) else {
                continue
            }

            var event = state.shifts[shiftIndex].events[eventIndex]
            guard applyEventChanges(
                &event,
                timestamp: timestamp,
                coordinate: coordinate,
                shiftStart: state.shifts[shiftIndex].startDate,
                shiftEnd: state.shifts[shiftIndex].endDate
            ) else {
                return false
            }
            state.shifts[shiftIndex].events[eventIndex] = event
            state.shifts[shiftIndex].events.sort { $0.timestamp < $1.timestamp }
            state.shifts[shiftIndex].updatedAt = Date()
            state.changeToken += 1
            return true
        }

        return false
    }

    private static func applyEventChanges(
        _ event: inout OrderEvent,
        timestamp: Date?,
        coordinate: Coordinate?,
        shiftStart: Date,
        shiftEnd: Date?
    ) -> Bool {
        var updated = event

        if let timestamp {
            let latestAllowed = shiftEnd ?? Date()
            guard timestamp >= shiftStart, timestamp <= latestAllowed else { return false }
            updated.timestamp = timestamp
        }

        if let coordinate {
            guard coordinate.latitude.isFinite,
                  coordinate.longitude.isFinite,
                  abs(coordinate.latitude) <= 90,
                  abs(coordinate.longitude) <= 180 else {
                return false
            }
            updated.latitude = coordinate.latitude
            updated.longitude = coordinate.longitude
        }

        guard updated.timestamp != event.timestamp
            || updated.latitude != event.latitude
            || updated.longitude != event.longitude else {
            return false
        }

        event = updated
        return true
    }

    /// Moves the start and/or end of a shift. Recorded events must stay inside
    /// the interval, and a closed shift cannot end before it starts. The active
    /// shift's end is never edited here (it is closed by `stopShift`).
    @discardableResult
    static func setShiftInterval(
        shiftID: UUID,
        start: Date,
        end: Date?,
        state: inout SharedState,
        date: Date = Date()
    ) -> Bool {
        if var active = state.activeShift, active.id == shiftID {
            guard start <= date else { return false }
            if let firstEvent = active.events.map(\.timestamp).min(), start > firstEvent {
                return false
            }
            guard start != active.startDate else { return false }
            active.startDate = start
            active.updatedAt = date
            state.activeShift = active
            state.changeToken += 1
            return true
        }

        guard let index = state.shifts.firstIndex(where: { $0.id == shiftID }) else {
            return false
        }
        guard let end else { return false }
        guard start < end, end <= date else { return false }

        let current = state.shifts[index]
        if let earliest = current.events.map(\.timestamp).min(), start > earliest {
            return false
        }
        if let latest = current.events.map(\.timestamp).max(), end < latest {
            return false
        }
        guard start != current.startDate || end != current.endDate else { return false }

        state.shifts[index].startDate = start
        state.shifts[index].endDate = end
        state.shifts[index].updatedAt = date
        state.changeToken += 1
        return true
    }

    static let maximumManualDropCount = 9_999

    /// Adds a closed shift that was not tracked (for example the app was not
    /// running). It has no route or events; the interval, payout, distance and
    /// drop-off count are entered by hand.
    @discardableResult
    static func addManualShift(
        start: Date,
        end: Date,
        payout: Int? = nil,
        distanceMeters: Double = 0,
        manualDropCount: Int? = nil,
        state: inout SharedState,
        date: Date = Date()
    ) -> Shift? {
        guard start < end, end <= date else { return nil }

        let clampedPayout = payout.map { min(max($0, 0), Payout.maximumValue) }
        let clampedDistance = distanceMeters.isFinite ? max(0, distanceMeters) : 0
        let drops = manualDropCount.map { min(max($0, 0), maximumManualDropCount) }
        let storedDrops = (drops ?? 0) > 0 ? drops : nil

        let shift = Shift(
            startDate: start,
            endDate: end,
            distanceMeters: clampedDistance,
            payout: clampedPayout,
            manualDropCount: storedDrops,
            updatedAt: date
        )

        state.shifts.append(shift)
        state.shifts.sort { $0.startDate > $1.startDate }
        state.changeToken += 1
        return shift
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
/// Live Activity extension so the displayed value and the stored value always agree.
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
    /// labels in the UI (#38). `ShiftEngine` is linked into the extension, which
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

/// Combines the in-memory state with the state another process wrote to the
/// App Group. The app and Live Activity actions write the whole state to one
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
    /// - Parameter locallyDeletedEventIDs: order events removed by an undo since
    ///   the last save. The stored active shift still contains them until the
    ///   save lands, so the merge must not union them back (#45).
    static func merge(
        memory: SharedState,
        stored: SharedState,
        locallyDeletedIDs: Set<UUID> = [],
        locallyDeletedEventIDs: Set<UUID> = []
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
                    var winner = shift
                    // Metadata-only copies carry no points (#47). Keep the
                    // in-memory points of the existing shift so a merge never
                    // drops a freshly recorded route before the save writes
                    // its route file. The route file itself is keyed by the
                    // shift id, which stays in the list, so it is never treated
                    // as an orphan and removed.
                    if winner.points.isEmpty, !existing.points.isEmpty {
                        winner.points = existing.points
                    }
                    closedByID[shift.id] = winner
                }
            } else if let active = memory.activeShift, active.id == shift.id {
                // A Live Activity action closed the active shift while the app was open.
                // The stored metadata has no route points, so keep the points and
                // events collected in memory instead of dropping them (#47).
                var closed = mergeActive(
                    shift,
                    active,
                    locallyDeletedEventIDs: locallyDeletedEventIDs
                )
                closed.odometerFilter = nil
                closedByID[shift.id] = closed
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
                    var winner = shift
                    if winner.points.isEmpty, !existing.points.isEmpty {
                        winner.points = existing.points
                    }
                    quarantinedByID[shift.id] = winner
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
                result.activeShift = mergeActive(
                    memoryActive,
                    storedActive,
                    locallyDeletedEventIDs: locallyDeletedEventIDs
                )
            }
        } else if memory.activeShift == nil,
                  let storedActive = stored.activeShift,
                  !locallyDeletedIDs.contains(storedActive.id),
                  stored.changeToken > memory.changeToken {
            // A Live Activity action started a shift while the app was not tracking it.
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

    private static func mergeActive(
        _ memory: Shift,
        _ stored: Shift,
        locallyDeletedEventIDs: Set<UUID> = []
    ) -> Shift {
        var merged = memory
        if !locallyDeletedEventIDs.isEmpty {
            // The base copy can also carry an event that was deleted here
            // (for example when another process closed the shift first).
            merged.events.removeAll { locallyDeletedEventIDs.contains($0.id) }
        }

        var knownPoints = Set(merged.points.map { $0.id })
        for point in stored.points where !knownPoints.contains(point.id) {
            merged.points.append(point)
            knownPoints.insert(point.id)
        }
        merged.points.sort { $0.timestamp < $1.timestamp }

        var knownEvents = Set(merged.events.map { $0.id })
        for event in stored.events
        where !knownEvents.contains(event.id) && !locallyDeletedEventIDs.contains(event.id) {
            merged.events.append(event)
            knownEvents.insert(event.id)
        }
        merged.events.sort { $0.timestamp < $1.timestamp }

        merged.distanceMeters = max(merged.distanceMeters, stored.distanceMeters)
        if let storedFilter = stored.odometerFilter {
            if let memoryFilter = merged.odometerFilter {
                if storedFilter.filteredAt > memoryFilter.filteredAt {
                    merged.odometerFilter = storedFilter
                }
            } else {
                merged.odometerFilter = storedFilter
            }
        }
        return merged
    }
}
