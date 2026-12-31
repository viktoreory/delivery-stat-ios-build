import XCTest
@testable import DeliveryStat

final class ShiftEngineTests: XCTestCase {
    func testStartAndStopMovesTheShiftIntoTheClosedList() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)

        let shift = ShiftEngine.startShift(
            state: &state,
            at: Coordinate(latitude: 47.4979, longitude: 19.0402),
            date: start
        )
        XCTAssertEqual(state.activeShift?.id, shift.id)
        XCTAssertEqual(state.changeToken, 1)

        let closed = ShiftEngine.stopShift(state: &state, at: start.addingTimeInterval(3600))
        XCTAssertEqual(closed?.id, shift.id)
        XCTAssertNil(state.activeShift)
        XCTAssertEqual(state.shifts.count, 1)
        XCTAssertEqual(state.changeToken, 2)
    }

    func testAddEventWithoutAnyLocationReturnsNil() {
        var state = SharedState()
        ShiftEngine.startShift(state: &state, at: nil)

        // No GPS fix yet: the UI must be able to tell this apart from
        // "an event was recorded".
        XCTAssertNil(ShiftEngine.addEvent(state: &state, kind: .pickup, at: nil))
    }

    // MARK: Batched fixes (#24)

    func testBatchAppendsEverySampleNotJustTheLastOne() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-120)
        ShiftEngine.startShift(
            state: &state,
            at: Coordinate(latitude: 47.4979, longitude: 19.0402),
            date: start
        )

        // A background batch: all three samples must land in the route, not
        // only the last one.
        let samples: [(coordinate: Coordinate, date: Date)] = [
            (Coordinate(latitude: 47.4984, longitude: 19.0407), start.addingTimeInterval(10)),
            (Coordinate(latitude: 47.4989, longitude: 19.0412), start.addingTimeInterval(20)),
            (Coordinate(latitude: 47.4994, longitude: 19.0417), start.addingTimeInterval(30)),
        ]
        ShiftEngine.appendPoints(state: &state, samples: samples)

        // startShift(at:) seeds the route with the starting fix, so the shift
        // holds 1 + 3 points and three ~67 m steps.
        XCTAssertEqual(state.activeShift?.points.count, 4)
        let distance = state.activeShift?.distanceMeters ?? 0
        XCTAssertGreaterThan(distance, 190)
        XCTAssertLessThan(distance, 215)
    }

    func testBatchIgnoresSamplesFromBeforeTheShiftStarted() {
        var state = SharedState()
        let start = Date()
        ShiftEngine.startShift(state: &state, at: nil, date: start)

        let samples: [(coordinate: Coordinate, date: Date)] = [
            // Replayed cached fix from before the shift: must not become the
            // first point of the route.
            (Coordinate(latitude: 47.4000, longitude: 19.0000), start.addingTimeInterval(-90)),
            (Coordinate(latitude: 47.4984, longitude: 19.0407), start.addingTimeInterval(10)),
        ]
        ShiftEngine.appendPoints(state: &state, samples: samples)

        XCTAssertEqual(state.activeShift?.points.count, 1)
        XCTAssertEqual(state.activeShift?.points.first?.latitude ?? 0, 47.4984, accuracy: 0.0001)
    }

    // MARK: Distance filter (#48)

    private func metersInLatitude(_ meters: Double) -> Double {
        meters / 111_195.0
    }

    func testWalkingTempoGPSJitterDoesNotInflateDistance() {
        var state = SharedState()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let origin = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: origin, date: start)

        // Alternating ~8 m GPS drift every 2 s around the same spot. The old
        // per-step sum added every ~16 m jump; it must not grow the odometer.
        let jitter = metersInLatitude(8)
        for index in 1...120 {
            let offset = index.isMultiple(of: 2) ? jitter : -jitter
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: origin.latitude + offset,
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(Double(index) * 2)
            )
        }

        let distance = state.activeShift?.distanceMeters ?? 0
        XCTAssertLessThan(distance, 25, "a gyaloglás tempójú GPS-sodródás nem növelheti a távot")
    }

    func testWalkingPaceMovementIsNotCountedAsDrivingDistance() {
        var state = SharedState()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let origin = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: origin, date: start)

        // ~1.4 m/s walking forward with a few metres of side-to-side noise,
        // one fix every 3 s: 252 m of real walking.
        let step = metersInLatitude(1.4 * 3)
        let sway = metersInLatitude(4)
        for index in 1...60 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: origin.latitude + step * Double(index),
                    longitude: origin.longitude + (index.isMultiple(of: 2) ? sway : -sway)
                ),
                date: start.addingTimeInterval(Double(index) * 3)
            )
        }

        let distance = state.activeShift?.distanceMeters ?? 0
        XCTAssertLessThan(distance, 30, "a gyaloglás nem számít megtett (autós) távnak")
    }

    func testDrivingDistanceIsStillMeasuredAfterFiltering() {
        var state = SharedState()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let origin = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: origin, date: start)

        // 12 m/s (~43 km/h) for two minutes, one fix every second: 1440 m.
        let step = metersInLatitude(12)
        for index in 1...120 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: origin.latitude + step * Double(index),
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(Double(index))
            )
        }

        let distance = state.activeShift?.distanceMeters ?? 0
        XCTAssertGreaterThan(distance, 1_300)
        XCTAssertLessThan(distance, 1_500)
    }

    func testDrivingDistanceIsCountedAfterWalkingFirst() {
        var state = SharedState()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let origin = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: origin, date: start)

        // Five minutes of walking at ~1.4 m/s (fix every 3 s).
        let walkStep = metersInLatitude(1.4 * 3)
        for index in 1...100 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: origin.latitude + walkStep * Double(index),
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(Double(index) * 3)
            )
        }
        let walkedLatitude = origin.latitude + walkStep * 100

        // One minute of driving at 12 m/s (~720 m) from the walked position.
        let driveStep = metersInLatitude(12)
        for index in 1...60 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: walkedLatitude + driveStep * Double(index),
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(300 + Double(index))
            )
        }

        let distance = state.activeShift?.distanceMeters ?? 0
        XCTAssertGreaterThan(distance, 500, "a gyaloglás utáni vezetés távját mérni kell")
        XCTAssertLessThan(distance, 760, "a gyaloglás továbbra sem számít vezetési távnak")
    }

    func testDrivingDistanceIsCountedAfterAStop() {
        var state = SharedState()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let origin = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: origin, date: start)

        let step = metersInLatitude(12)
        // First leg: 30 s at 12 m/s (~360 m).
        for index in 1...30 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: origin.latitude + step * Double(index),
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(Double(index))
            )
        }
        let stoppedLatitude = origin.latitude + step * 30

        // Stop for a minute.
        for index in 1...60 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(latitude: stoppedLatitude, longitude: origin.longitude),
                date: start.addingTimeInterval(30 + Double(index))
            )
        }

        // Second leg: 30 s at 12 m/s (~360 m).
        for index in 1...30 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: stoppedLatitude + step * Double(index),
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(90 + Double(index))
            )
        }

        let distance = state.activeShift?.distanceMeters ?? 0
        XCTAssertGreaterThan(distance, 550, "a megállás utáni vezetés távját is mérni kell")
        XCTAssertLessThan(distance, 800)
    }

    func testDrivingDistanceIsCountedAfterStationaryGPSDrift() {
        var state = SharedState()
        let start = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let origin = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: origin, date: start)

        // Two minutes of alternating ~8 m GPS drift while standing still.
        let jitter = metersInLatitude(8)
        for index in 1...60 {
            let offset = index.isMultiple(of: 2) ? jitter : -jitter
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: origin.latitude + offset,
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(Double(index) * 2)
            )
        }

        // One minute of driving at 12 m/s (~720 m).
        let step = metersInLatitude(12)
        for index in 1...60 {
            ShiftEngine.appendPoint(
                state: &state,
                coordinate: Coordinate(
                    latitude: origin.latitude + step * Double(index),
                    longitude: origin.longitude
                ),
                date: start.addingTimeInterval(120 + Double(index))
            )
        }

        let distance = state.activeShift?.distanceMeters ?? 0
        XCTAssertGreaterThan(distance, 500, "az álló sodródás után is mérni kell a vezetést")
        XCTAssertLessThan(distance, 760)
    }

    // MARK: Merge

    func testMergeKeepsALiveActivityClosedShiftTheAppDoesNotKnow() {
        let appShift = Shift(
            id: UUID(),
            startDate: Date().addingTimeInterval(-7200),
            endDate: Date().addingTimeInterval(-3600)
        )
        let activityShift = Shift(
            id: UUID(),
            startDate: Date().addingTimeInterval(-1800),
            endDate: Date()
        )

        var memory = SharedState()
        memory.shifts = [appShift]

        var stored = SharedState()
        stored.shifts = [activityShift]
        // A Live Activity action wrote after the app's last save.
        stored.changeToken = 1

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)

        XCTAssertEqual(Set(merged.shifts.map { $0.id }), Set([appShift.id, activityShift.id]))
    }

    func testMergeAdoptsTheShiftTheLiveActivityJustClosed() {
        let id = UUID()
        let start = Date().addingTimeInterval(-3600)

        var memory = SharedState()
        memory.activeShift = Shift(id: id, startDate: start)

        var stored = SharedState()
        stored.shifts = [Shift(id: id, startDate: start, endDate: Date())]
        stored.changeToken = memory.changeToken + 1

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)

        XCTAssertNil(merged.activeShift)
        XCTAssertEqual(merged.shifts.map { $0.id }, [id])
    }

    func testMergeKeepsActiveRouteWhenLiveActivityClosesShiftWithoutPoints() {
        let id = UUID()
        let start = Date().addingTimeInterval(-3600)
        let point = TrackPoint(latitude: 47.50, longitude: 19.04, timestamp: start)

        var active = Shift(id: id, startDate: start)
        active.points = [point]
        active.events = [
            OrderEvent(kind: .pickup, coordinate: Coordinate(latitude: 47.50, longitude: 19.04), timestamp: start.addingTimeInterval(60))
        ]
        active.distanceMeters = 900

        var memory = SharedState()
        memory.activeShift = active

        // Metadata-only stored copy from the Live Activity stop action (#47).
        var stored = SharedState()
        stored.shifts = [Shift(id: id, startDate: start, endDate: Date())]
        stored.changeToken = memory.changeToken + 1

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)

        XCTAssertNil(merged.activeShift)
        XCTAssertEqual(merged.shifts.first?.points.count, 1)
        XCTAssertEqual(merged.shifts.first?.events.count, 1)
        XCTAssertEqual(merged.shifts.first?.distanceMeters, 900)
    }

    func testMergeDoesNotResurrectALocallyDeletedShift() {
        let id = UUID()

        var memory = SharedState()
        memory.changeToken = 6

        var stored = SharedState()
        stored.shifts = [Shift(id: id, startDate: Date(), endDate: Date())]
        stored.changeToken = 6

        let merged = SharedStateMerge.merge(
            memory: memory,
            stored: stored,
            locallyDeletedIDs: [id]
        )
        XCTAssertTrue(merged.shifts.isEmpty)
    }

    func testMergeDoesNotResurrectTheActiveShiftTheUserJustStopped() {
        let id = UUID()
        let start = Date().addingTimeInterval(-3600)

        var memory = SharedState()
        memory.shifts = [Shift(id: id, startDate: start, endDate: Date())]
        memory.changeToken = 4

        // Stale file: the shift is still the active one there.
        var stored = SharedState()
        stored.activeShift = Shift(id: id, startDate: start)
        stored.changeToken = 3

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)

        XCTAssertNil(merged.activeShift)
        XCTAssertEqual(merged.shifts.map { $0.id }, [id])
    }

    func testMergePicksTheNewerVersionOfTheSameClosedShift() {
        let id = UUID()
        let older = Shift(
            id: id,
            startDate: Date().addingTimeInterval(-7200),
            endDate: Date().addingTimeInterval(-3600),
            payout: 1_000,
            updatedAt: Date().addingTimeInterval(-3600)
        )
        var newer = older
        newer.payout = 9_000
        newer.updatedAt = Date()

        var memory = SharedState()
        memory.shifts = [older]
        var stored = SharedState()
        stored.shifts = [newer]

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)
        XCTAssertEqual(merged.shifts.count, 1)
        XCTAssertEqual(merged.shifts[0].payout, 9_000)
    }

    func testMergeKeepsInMemoryRoutePointsWhenStoredMetadataIsNewer() {
        let id = UUID()
        let start = Date().addingTimeInterval(-7200)
        let point = TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: start)

        let memoryShift = Shift(
            id: id,
            startDate: start,
            endDate: start.addingTimeInterval(3600),
            points: [point],
            payout: 1_000,
            updatedAt: start.addingTimeInterval(3600)
        )
        var memory = SharedState()
        memory.shifts = [memoryShift]

        // Metadata-only copy from another process, newer than the memory one.
        var storedShift = memoryShift.withoutRoutePoints()
        storedShift.payout = 9_000
        storedShift.updatedAt = start.addingTimeInterval(7200)
        var stored = SharedState()
        stored.shifts = [storedShift]

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)
        XCTAssertEqual(merged.shifts.count, 1)
        XCTAssertEqual(merged.shifts[0].payout, 9_000)
        XCTAssertEqual(merged.shifts[0].points.map(\.id), [point.id])
    }

    func testMergeUnionsPointsAndEventsOfTheActiveShift() {
        let id = UUID()
        let start = Date().addingTimeInterval(-3600)

        // The same physical point, saved by both processes: mergeActive dedupes
        // on TrackPoint.id, so the shared instance must survive only once.
        let sharedPoint = TrackPoint(latitude: 47.50, longitude: 19.04, timestamp: start)
        let newerPoint = TrackPoint(
            latitude: 47.51,
            longitude: 19.05,
            timestamp: start.addingTimeInterval(60)
        )

        var memoryShift = Shift(id: id, startDate: start)
        memoryShift.points = [sharedPoint]
        var memory = SharedState()
        memory.activeShift = memoryShift

        var storedShift = Shift(
            id: id,
            startDate: start,
            startLatitude: 47.50,
            startLongitude: 19.04
        )
        storedShift.points = [sharedPoint, newerPoint]
        storedShift.events = [
            OrderEvent(kind: .pickup, coordinate: Coordinate(latitude: 47.51, longitude: 19.05), timestamp: start.addingTimeInterval(60))
        ]
        storedShift.distanceMeters = 900
        var stored = SharedState()
        stored.activeShift = storedShift

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)

        XCTAssertEqual(merged.activeShift?.id, id)
        XCTAssertEqual(merged.activeShift?.points.count, 2)
        XCTAssertEqual(merged.activeShift?.events.count, 1)
        XCTAssertEqual(merged.activeShift?.distanceMeters, 900)
    }

    func testMergeDoesNotResurrectALocallyUndoneEvent() {
        let id = UUID()
        let start = Date().addingTimeInterval(-3600)
        let event = OrderEvent(
            kind: .pickup,
            coordinate: Coordinate(latitude: 47.50, longitude: 19.04),
            timestamp: start.addingTimeInterval(60)
        )

        var memoryShift = Shift(id: id, startDate: start, updatedAt: start.addingTimeInterval(120))
        memoryShift.events = []
        var memory = SharedState()
        memory.activeShift = memoryShift
        memory.changeToken = 3

        // The stored copy still has the event and a newer token (for example
        // after a concurrent Live Activity action): the undone event must stay gone.
        var storedShift = memoryShift
        storedShift.events = [event]
        var stored = SharedState()
        stored.activeShift = storedShift
        stored.changeToken = 4

        let merged = SharedStateMerge.merge(
            memory: memory,
            stored: stored,
            locallyDeletedEventIDs: [event.id]
        )

        XCTAssertEqual(merged.activeShift?.id, id)
        XCTAssertTrue(merged.activeShift?.events.isEmpty ?? false)
    }

    func testMergeDoesNotResurrectADeletedEventWhenTheOtherProcessClosedTheShift() {
        let id = UUID()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.50, longitude: 19.04)
        let kept = OrderEvent(
            kind: .pickup,
            coordinate: coordinate,
            timestamp: start.addingTimeInterval(60)
        )
        let deleted = OrderEvent(
            kind: .pickup,
            coordinate: coordinate,
            timestamp: start.addingTimeInterval(120)
        )

        // The app already deleted the second pickup from the active shift.
        var memoryActive = Shift(id: id, startDate: start, updatedAt: start.addingTimeInterval(300))
        memoryActive.events = [kept]
        var memory = SharedState()
        memory.activeShift = memoryActive
        memory.changeToken = 5

        // Meanwhile the Live Activity closed the same shift and saved it with
        // both events still present.
        var storedShift = Shift(
            id: id,
            startDate: start,
            endDate: start.addingTimeInterval(600),
            updatedAt: start.addingTimeInterval(600)
        )
        storedShift.events = [kept, deleted]
        var stored = SharedState()
        stored.shifts = [storedShift]
        stored.changeToken = 5

        let merged = SharedStateMerge.merge(
            memory: memory,
            stored: stored,
            locallyDeletedEventIDs: [deleted.id]
        )

        XCTAssertNil(merged.activeShift)
        XCTAssertEqual(merged.shifts.first?.id, id)
        XCTAssertEqual(merged.shifts.first?.events.map(\.id), [kept.id])
    }

    func testMergeKeepsQuarantinedShiftsSeparate() {
        let quarantined = Shift(
            id: UUID(),
            startDate: Date().addingTimeInterval(-7200),
            endDate: Date().addingTimeInterval(-3600)
        )
        let memory = SharedState()
        var stored = SharedState()
        stored.quarantinedShifts = [quarantined]

        // A stale store must not push another account's shift into the visible
        // list, but it must not lose it either.
        let merged = SharedStateMerge.merge(memory: memory, stored: stored)
        XCTAssertEqual(merged.quarantinedShifts.map(\.id), [quarantined.id])
        XCTAssertTrue(merged.shifts.isEmpty)

        // Deleting it locally keeps it deleted.
        let afterDelete = SharedStateMerge.merge(
            memory: memory,
            stored: stored,
            locallyDeletedIDs: [quarantined.id]
        )
        XCTAssertTrue(afterDelete.quarantinedShifts.isEmpty)
    }

    func testMergeTakesTheHigherChangeToken() {
        var memory = SharedState()
        memory.changeToken = 3
        var stored = SharedState()
        stored.changeToken = 11

        XCTAssertEqual(SharedStateMerge.merge(memory: memory, stored: stored).changeToken, 11)
        XCTAssertEqual(SharedStateMerge.merge(memory: stored, stored: memory).changeToken, 11)
    }

    // MARK: One-clock merge decisions (#7)

    func testLocalEditAfterTheLastObservationWins() {
        let observed = Date().addingTimeInterval(-60)
        let localEdit = Date()

        XCTAssertFalse(
            ShiftMerge.shouldTakeRemote(
                localUpdatedAt: localEdit,
                uploadedUpdatedAt: observed,
                remoteUpdatedAt: Date().addingTimeInterval(-3600)
            )
        )
    }

    func testRemoteWinsWhenTheLocalRowPredatesTheObservation() {
        let observed = Date()
        let localEdit = observed.addingTimeInterval(-600)

        XCTAssertTrue(
            ShiftMerge.shouldTakeRemote(
                localUpdatedAt: localEdit,
                uploadedUpdatedAt: observed,
                remoteUpdatedAt: Date()
            )
        )
    }

    func testServerClockSkewCannotOverrideTheObservation() {
        // The server clock runs a day ahead; the device edited the row a minute
        // after the last pull. Comparing timestamps directly would pick the
        // remote row, the observation-based comparison keeps the local edit.
        let observed = Date()
        let localEdit = observed.addingTimeInterval(60)

        XCTAssertFalse(
            ShiftMerge.shouldTakeRemote(
                localUpdatedAt: localEdit,
                uploadedUpdatedAt: observed,
                remoteUpdatedAt: observed.addingTimeInterval(86_400)
            )
        )
    }

    func testFallsBackToTimestampsBeforeTheFirstObservation() {
        let local = Date().addingTimeInterval(-120)

        XCTAssertFalse(
            ShiftMerge.shouldTakeRemote(
                localUpdatedAt: local,
                uploadedUpdatedAt: nil,
                remoteUpdatedAt: Date().addingTimeInterval(-600)
            )
        )
        XCTAssertTrue(
            ShiftMerge.shouldTakeRemote(
                localUpdatedAt: local,
                uploadedUpdatedAt: nil,
                remoteUpdatedAt: Date()
            )
        )
    }

    // MARK: Order invariant (pickupCount >= dropCount >= 0)

    func testDropoffWithoutPickupIsRejected() {
        var state = SharedState()
        let coordinate = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: coordinate)
        let token = state.changeToken

        guard case .failure(.noOpenPickup) = ShiftEngine.recordEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate
        ) else {
            return XCTFail("a leadás felvétel nélkül nem rögzíthető")
        }

        XCTAssertNil(ShiftEngine.addEvent(state: &state, kind: .dropoff, at: coordinate))
        XCTAssertEqual(state.activeShift?.pickupCount, 0)
        XCTAssertEqual(state.activeShift?.dropCount, 0)
        XCTAssertEqual(state.changeToken, token)
    }

    func testDropoffsCannotExceedPickups() {
        var state = SharedState()
        let coordinate = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: coordinate)

        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .pickup, at: coordinate))
        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .pickup, at: coordinate))
        XCTAssertEqual(state.activeShift?.pendingDropCount, 2)

        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .dropoff, at: coordinate))
        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .dropoff, at: coordinate))
        XCTAssertEqual(state.activeShift?.pickupCount, 2)
        XCTAssertEqual(state.activeShift?.dropCount, 2)
        XCTAssertEqual(state.activeShift?.pendingDropCount, 0)
        XCTAssertEqual(state.activeShift?.canDropoff, false)

        guard case .failure(.noOpenPickup) = ShiftEngine.recordEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate
        ) else {
            return XCTFail("több leadás nem lehet, mint felvétel")
        }
        XCTAssertEqual(state.activeShift?.dropCount, 2)
    }

    func testAnotherPickupOpensRoomForAnotherDropoff() {
        var state = SharedState()
        let coordinate = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: coordinate)

        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .pickup, at: coordinate))
        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .dropoff, at: coordinate))
        XCTAssertEqual(state.activeShift?.canDropoff, false)

        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .pickup, at: coordinate))
        XCTAssertEqual(state.activeShift?.canDropoff, true)
        XCTAssertNotNil(ShiftEngine.addEvent(state: &state, kind: .dropoff, at: coordinate))
        XCTAssertEqual(state.activeShift?.pickupCount, 2)
        XCTAssertEqual(state.activeShift?.dropCount, 2)
    }

    func testPlaceholderStateKeepsTheOrderInvariant() {
        let shift = SharedState.placeholder.activeShift
        XCTAssertNotNil(shift)
        XCTAssertGreaterThanOrEqual(shift?.pickupCount ?? 0, shift?.dropCount ?? 0)
        XCTAssertGreaterThanOrEqual(shift?.dropCount ?? -1, 0)
    }

    func testEventPlaceFieldCopyFollowsTheEventKind() {
        XCTAssertEqual(OrderKind.pickup.placeFieldTitle, "Étterem neve")
        XCTAssertEqual(OrderKind.dropoff.placeFieldTitle, "Átadás helye")
        XCTAssertEqual(OrderKind.pickup.placeFieldIcon, "fork.knife")
        XCTAssertEqual(OrderKind.dropoff.placeFieldIcon, "house")
        XCTAssertEqual(OrderKind.pickup.missingPlaceLabel, "nincs étterem")
        XCTAssertEqual(OrderKind.dropoff.missingPlaceLabel, "nincs átadási hely")
    }

    // MARK: DevMode (release parity)

    func testDevTeleportIsExcludedFromDistanceButMarkedAsJump() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-60)
        let origin = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: origin, date: start)

        let moved = Coordinate(latitude: origin.latitude + 0.00018, longitude: origin.longitude)
        ShiftEngine.appendSimulatedPoint(state: &state, coordinate: moved, date: start.addingTimeInterval(10))
        let distanceAfterMove = state.activeShift?.distanceMeters ?? 0
        XCTAssertGreaterThan(distanceAfterMove, 0)
        XCTAssertNil(state.activeShift?.points.last?.isJump)

        let target = Coordinate(latitude: 47.5500, longitude: 19.1000)
        ShiftEngine.appendSimulatedPoint(
            state: &state,
            coordinate: target,
            date: start.addingTimeInterval(20),
            countsDistance: false,
            isJump: true
        )
        XCTAssertEqual(state.activeShift?.distanceMeters, distanceAfterMove)
        XCTAssertEqual(state.activeShift?.points.last?.isJump, true)
    }

    func testLiveActivityRequiresEmbeddedExtension() {
        let appex = URL(fileURLWithPath: "/tmp/DeliveryStat.app/PlugIns/DeliveryStatLiveActivity.appex")
        let other = URL(fileURLWithPath: "/tmp/DeliveryStat.app/PlugIns/Readme.txt")

        XCTAssertTrue(
            LiveActivitySupport.isSupported(plugInURLs: [appex], activitiesEnabled: true)
        )
        XCTAssertFalse(
            LiveActivitySupport.isSupported(plugInURLs: [appex], activitiesEnabled: false)
        )
        XCTAssertFalse(
            LiveActivitySupport.isSupported(plugInURLs: nil, activitiesEnabled: true)
        )
        XCTAssertFalse(
            LiveActivitySupport.isSupported(plugInURLs: [], activitiesEnabled: true)
        )
        XCTAssertFalse(
            LiveActivitySupport.isSupported(plugInURLs: [other], activitiesEnabled: true)
        )
    }

    // MARK: Undo last event

    func testUndoLastEventRemovesOnlyTheLatestEvent() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-600)
        let coordinate = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)

        let pickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(60)
        )
        let dropoff = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(120)
        )
        let tokenBefore = state.changeToken

        let removed = ShiftEngine.undoLastEvent(state: &state)

        XCTAssertEqual(removed?.id, dropoff?.id)
        XCTAssertEqual(state.activeShift?.events.map(\.id) ?? [], [pickup?.id].compactMap { $0 })
        XCTAssertEqual(state.activeShift?.dropCount, 0)
        XCTAssertEqual(state.activeShift?.pendingDropCount, 1)
        XCTAssertTrue(state.activeShift?.canDropoff ?? false)
        XCTAssertEqual(state.changeToken, tokenBefore + 1)
    }

    func testUndoLastEventReturnsNilWhenThereIsNothingToUndo() {
        var state = SharedState()
        let tokenBefore = state.changeToken
        XCTAssertNil(ShiftEngine.undoLastEvent(state: &state))
        XCTAssertEqual(state.changeToken, tokenBefore)

        ShiftEngine.startShift(state: &state, at: Coordinate(latitude: 47.5, longitude: 19.04))
        let tokenAfterStart = state.changeToken
        XCTAssertNil(ShiftEngine.undoLastEvent(state: &state))
        XCTAssertEqual(state.changeToken, tokenAfterStart)
    }

    func testUndoLastEventRejectsRemovalThatWouldBreakTheOrderInvariant() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)

        _ = ShiftEngine.addEvent(state: &state, kind: .pickup, at: coordinate, date: start.addingTimeInterval(60))
        let secondPickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(120)
        )
        _ = ShiftEngine.addEvent(state: &state, kind: .dropoff, at: coordinate, date: start.addingTimeInterval(180))
        _ = ShiftEngine.addEvent(state: &state, kind: .dropoff, at: coordinate, date: start.addingTimeInterval(240))

        // Move the second pickup to the end of the timeline: removing it would
        // leave one pickup and two drop-offs, which breaks the invariant.
        XCTAssertTrue(
            ShiftEngine.updateEvent(
                eventID: secondPickup?.id ?? UUID(),
                timestamp: start.addingTimeInterval(500),
                state: &state
            )
        )
        XCTAssertEqual(state.activeShift?.events.last?.id, secondPickup?.id)
        let tokenBefore = state.changeToken

        XCTAssertNil(ShiftEngine.undoLastEvent(state: &state))
        XCTAssertEqual(state.activeShift?.events.count, 4)
        XCTAssertEqual(state.changeToken, tokenBefore)
    }

    // MARK: Event editing

    func testUpdateEventChangesTimeAndCoordinateAndKeepsOrderSorted() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.4979, longitude: 19.0402)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)

        let first = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(60)
        )
        let second = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(120)
        )

        let moved = Coordinate(latitude: 47.51, longitude: 19.06)
        let newTime = start.addingTimeInterval(900)
        XCTAssertTrue(
            ShiftEngine.updateEvent(
                eventID: first?.id ?? UUID(),
                timestamp: newTime,
                coordinate: moved,
                state: &state
            )
        )

        let updated = state.activeShift?.events.first { $0.id == first?.id }
        XCTAssertEqual(updated?.latitude, moved.latitude)
        XCTAssertEqual(updated?.longitude, moved.longitude)
        XCTAssertEqual(updated?.timestamp, newTime)
        XCTAssertEqual(state.activeShift?.events.last?.id, first?.id)
        XCTAssertEqual(state.activeShift?.events.first?.id, second?.id)
    }

    func testUpdateEventRejectsTimestampsOutsideTheShift() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        let event = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(60)
        )
        let tokenBefore = state.changeToken

        XCTAssertFalse(
            ShiftEngine.updateEvent(
                eventID: event?.id ?? UUID(),
                timestamp: start.addingTimeInterval(-1),
                state: &state
            )
        )
        XCTAssertFalse(
            ShiftEngine.updateEvent(
                eventID: event?.id ?? UUID(),
                timestamp: Date().addingTimeInterval(120),
                state: &state
            )
        )
        XCTAssertEqual(state.changeToken, tokenBefore)
        XCTAssertEqual(state.activeShift?.events.first?.timestamp, event?.timestamp)
    }

    func testUpdateEventNoOpDoesNotBumpTheChangeToken() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        let event = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(60)
        )
        let tokenBefore = state.changeToken

        XCTAssertFalse(
            ShiftEngine.updateEvent(
                eventID: event?.id ?? UUID(),
                timestamp: event?.timestamp,
                coordinate: event?.coordinate,
                state: &state
            )
        )
        XCTAssertEqual(state.changeToken, tokenBefore)
    }

    func testUpdateEventWorksOnAClosedShift() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        let event = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(600)
        )
        let closed = ShiftEngine.stopShift(state: &state, at: now.addingTimeInterval(-3600))
        let shiftID = closed?.id ?? UUID()
        let tokenBefore = state.changeToken
        let moved = Coordinate(latitude: 47.52, longitude: 19.08)

        XCTAssertTrue(
            ShiftEngine.updateEvent(
                eventID: event?.id ?? UUID(),
                timestamp: start.addingTimeInterval(1200),
                coordinate: moved,
                state: &state
            )
        )

        let updated = state.shifts.first { $0.id == shiftID }?.events.first { $0.id == event?.id }
        XCTAssertEqual(updated?.timestamp, start.addingTimeInterval(1200))
        XCTAssertEqual(updated?.latitude, moved.latitude)
        XCTAssertEqual(updated?.longitude, moved.longitude)
        XCTAssertEqual(state.changeToken, tokenBefore + 1)

        // Outside the closed shift interval: rejected.
        XCTAssertFalse(
            ShiftEngine.updateEvent(
                eventID: event?.id ?? UUID(),
                timestamp: now.addingTimeInterval(60),
                state: &state
            )
        )
    }

    // MARK: Event addition to a closed shift (#45)

    func testAddEventToClosedShiftInsertsChronologicallyAndLeavesRouteUntouched() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)

        let firstPickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(600)
        )
        let dropoff = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(1200)
        )
        let closed = ShiftEngine.stopShift(state: &state, at: now.addingTimeInterval(-3600))
        let shiftID = closed?.id ?? UUID()

        // Give the closed shift a recorded route and distinct metadata to prove
        // the retroactive event leaves them untouched.
        state.shifts[0].distanceMeters = 4321.5
        let routeBefore = state.shifts[0].points
        let payoutBefore = state.shifts[0].payout
        let endBefore = state.shifts[0].endDate
        let tokenBefore = state.changeToken
        let addedAt = now.addingTimeInterval(-120)
        let addedCoordinate = Coordinate(latitude: 47.51, longitude: 19.06)
        let addedTimestamp = start.addingTimeInterval(300)

        let result = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: .pickup,
            coordinate: addedCoordinate,
            timestamp: addedTimestamp,
            restaurant: "  Bamba Marha  ",
            state: &state,
            date: addedAt
        )

        guard case .success(let event) = result else {
            return XCTFail("adding a pickup to a closed shift must succeed")
        }

        let updated = state.shifts.first { $0.id == shiftID }
        XCTAssertEqual(
            updated?.events.map(\.id),
            [event.id, firstPickup?.id, dropoff?.id].compactMap { $0 }
        )
        XCTAssertEqual(updated?.events.first?.timestamp, addedTimestamp)
        XCTAssertEqual(updated?.events.first?.coordinate, addedCoordinate)
        XCTAssertEqual(updated?.events.first?.restaurantName, "Bamba Marha")
        XCTAssertEqual(updated?.events.first?.kind, .pickup)
        XCTAssertEqual(updated?.updatedAt, addedAt)
        XCTAssertEqual(state.changeToken, tokenBefore + 1)
        XCTAssertEqual(updated?.points, routeBefore)
        XCTAssertEqual(updated?.distanceMeters, 4321.5)
        XCTAssertEqual(updated?.payout, payoutBefore)
        XCTAssertEqual(updated?.endDate, endBefore)
    }

    func testAddEventToClosedShiftRejectsDropoffWithoutOpenPickup() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        _ = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(600)
        )
        _ = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(1200)
        )
        let closed = ShiftEngine.stopShift(state: &state, at: now.addingTimeInterval(-3600))
        let shiftID = closed?.id ?? UUID()
        let tokenBefore = state.changeToken
        let updatedBefore = state.shifts.first { $0.id == shiftID }?.updatedAt
        let eventsBefore = state.shifts.first { $0.id == shiftID }?.events

        let result = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: .dropoff,
            coordinate: coordinate,
            timestamp: start.addingTimeInterval(1800),
            state: &state
        )

        guard case .failure(let rejection) = result else {
            return XCTFail("adding a drop-off without an open pickup must be rejected")
        }
        XCTAssertEqual(rejection, .noOpenPickup)
        XCTAssertEqual(state.shifts.first { $0.id == shiftID }?.events, eventsBefore)
        XCTAssertEqual(state.shifts.first { $0.id == shiftID }?.updatedAt, updatedBefore)
        XCTAssertEqual(state.changeToken, tokenBefore)
    }

    func testAddEventToClosedShiftRejectsInvalidInputWithoutChangingState() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let end = now.addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        let closed = ShiftEngine.stopShift(state: &state, at: end)
        let shiftID = closed?.id ?? UUID()
        let tokenBefore = state.changeToken
        let updatedBefore = state.shifts.first { $0.id == shiftID }?.updatedAt

        guard case .failure(.invalidTimestamp) = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: .pickup,
            coordinate: coordinate,
            timestamp: start.addingTimeInterval(-1),
            state: &state
        ) else {
            return XCTFail("a timestamp before the shift must be rejected")
        }

        guard case .failure(.invalidTimestamp) = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: .pickup,
            coordinate: coordinate,
            timestamp: end.addingTimeInterval(1),
            state: &state
        ) else {
            return XCTFail("a timestamp after the closed shift must be rejected")
        }

        guard case .failure(.invalidCoordinate) = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: .pickup,
            coordinate: Coordinate(latitude: 91, longitude: 19.04),
            timestamp: start.addingTimeInterval(60),
            state: &state
        ) else {
            return XCTFail("an out-of-range coordinate must be rejected")
        }

        guard case .failure(.shiftNotFound) = ShiftEngine.addEventToClosedShift(
            shiftID: UUID(),
            kind: .pickup,
            coordinate: coordinate,
            timestamp: start.addingTimeInterval(60),
            state: &state
        ) else {
            return XCTFail("an unknown shift must report shiftNotFound")
        }

        XCTAssertEqual(state.shifts.first { $0.id == shiftID }?.events.count, 0)
        XCTAssertEqual(state.shifts.first { $0.id == shiftID }?.updatedAt, updatedBefore)
        XCTAssertEqual(state.changeToken, tokenBefore)
    }

    func testAddEventToClosedShiftWorksOnManualShiftAndKeepsManualDrops() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let end = now.addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        let manual = ShiftEngine.addManualShift(
            start: start,
            end: end,
            payout: 12_000,
            distanceMeters: 42_000,
            manualDropCount: 12,
            state: &state,
            date: now
        )
        let shiftID = manual?.id ?? UUID()

        guard case .success(let pickup) = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: .pickup,
            coordinate: coordinate,
            timestamp: start.addingTimeInterval(60),
            state: &state
        ) else {
            return XCTFail("adding a pickup to a manual shift must succeed")
        }

        guard case .success(let dropoff) = ShiftEngine.addEventToClosedShift(
            shiftID: shiftID,
            kind: .dropoff,
            coordinate: coordinate,
            timestamp: start.addingTimeInterval(120),
            state: &state
        ) else {
            return XCTFail("adding a drop-off after a pickup must succeed")
        }

        let updated = state.shifts.first { $0.id == shiftID }
        XCTAssertEqual(updated?.events.map(\.id), [pickup.id, dropoff.id])
        XCTAssertEqual(updated?.manualDropCount, 12)
        XCTAssertEqual(updated?.dropCount, 13)
        XCTAssertEqual(updated?.distanceMeters, 42_000)
        XCTAssertTrue(updated?.points.isEmpty ?? false)
    }

    // MARK: Event deletion

    func testDeleteEventRemovesOnlyTheSelectedEventFromActiveShift() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)

        let firstPickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(60)
        )
        let secondPickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(120)
        )
        let dropoff = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(180)
        )
        let tokenBefore = state.changeToken
        let deletedAt = start.addingTimeInterval(600)

        let result = ShiftEngine.deleteEvent(
            eventID: firstPickup?.id ?? UUID(),
            state: &state,
            date: deletedAt
        )

        guard case .success(let removed) = result else {
            return XCTFail("deleting a pickup must succeed while the invariant holds")
        }
        XCTAssertEqual(removed.id, firstPickup?.id)
        XCTAssertEqual(
            state.activeShift?.events.map(\.id),
            [secondPickup?.id, dropoff?.id].compactMap { $0 }
        )
        XCTAssertEqual(state.activeShift?.pickupCount, 1)
        XCTAssertEqual(state.activeShift?.eventDropCount, 1)
        XCTAssertEqual(state.activeShift?.updatedAt, deletedAt)
        XCTAssertEqual(state.changeToken, tokenBefore + 1)
    }

    func testDeleteEventWorksOnAClosedShift() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)

        let firstPickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(600)
        )
        let secondPickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(900)
        )
        let dropoff = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(1200)
        )
        let closed = ShiftEngine.stopShift(state: &state, at: now.addingTimeInterval(-3600))
        let shiftID = closed?.id ?? UUID()
        let tokenBefore = state.changeToken
        let deletedAt = now.addingTimeInterval(-60)

        let result = ShiftEngine.deleteEvent(
            eventID: firstPickup?.id ?? UUID(),
            state: &state,
            date: deletedAt
        )

        guard case .success(let removed) = result else {
            return XCTFail("deleting a pickup from a closed shift must succeed")
        }
        XCTAssertEqual(removed.id, firstPickup?.id)
        XCTAssertNil(state.activeShift)
        let updated = state.shifts.first { $0.id == shiftID }
        XCTAssertEqual(
            updated?.events.map(\.id),
            [secondPickup?.id, dropoff?.id].compactMap { $0 }
        )
        XCTAssertEqual(updated?.updatedAt, deletedAt)
        XCTAssertEqual(state.changeToken, tokenBefore + 1)
    }

    func testDeleteEventRejectsRemovalThatBreaksTheOrderInvariant() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        let pickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(60)
        )
        _ = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(120)
        )
        let tokenBefore = state.changeToken
        let updatedBefore = state.activeShift?.updatedAt

        let result = ShiftEngine.deleteEvent(
            eventID: pickup?.id ?? UUID(),
            state: &state,
            date: Date()
        )

        guard case .failure(let rejection) = result else {
            return XCTFail("removing the only pickup must be rejected")
        }
        XCTAssertEqual(rejection, .breaksOrderInvariant)
        XCTAssertEqual(state.activeShift?.events.count, 2)
        XCTAssertEqual(state.activeShift?.updatedAt, updatedBefore)
        XCTAssertEqual(state.changeToken, tokenBefore)
    }

    func testDeleteEventRejectsInvariantBreachOnAClosedShift() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        let pickup = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(600)
        )
        _ = ShiftEngine.addEvent(
            state: &state,
            kind: .dropoff,
            at: coordinate,
            date: start.addingTimeInterval(1200)
        )
        let closed = ShiftEngine.stopShift(state: &state, at: now.addingTimeInterval(-3600))
        let shiftID = closed?.id ?? UUID()
        let tokenBefore = state.changeToken
        let updatedBefore = state.shifts.first { $0.id == shiftID }?.updatedAt

        let result = ShiftEngine.deleteEvent(
            eventID: pickup?.id ?? UUID(),
            state: &state,
            date: Date()
        )

        guard case .failure(let rejection) = result else {
            return XCTFail("removing the only pickup must be rejected")
        }
        XCTAssertEqual(rejection, .breaksOrderInvariant)
        XCTAssertEqual(state.shifts.first { $0.id == shiftID }?.events.count, 2)
        XCTAssertEqual(state.shifts.first { $0.id == shiftID }?.updatedAt, updatedBefore)
        XCTAssertEqual(state.changeToken, tokenBefore)
    }

    func testDeleteEventReturnsNotFoundForUnknownEvent() {
        var state = SharedState()
        let start = Date().addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        _ = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(60)
        )
        let tokenBefore = state.changeToken

        let result = ShiftEngine.deleteEvent(eventID: UUID(), state: &state)

        guard case .failure(.notFound) = result else {
            return XCTFail("deleting an unknown event must report notFound")
        }
        XCTAssertEqual(state.activeShift?.events.count, 1)
        XCTAssertEqual(state.changeToken, tokenBefore)
    }

    // MARK: Shift interval editing

    func testSetShiftIntervalUpdatesClosedShiftAndRejectsEventsOutside() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        _ = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(1800)
        )
        let closed = ShiftEngine.stopShift(state: &state, at: now.addingTimeInterval(-3600))
        let shiftID = closed?.id ?? UUID()

        // Start after the pickup, end before the pickup, end before start.
        XCTAssertFalse(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: now.addingTimeInterval(-4800),
                end: now.addingTimeInterval(-3600),
                state: &state,
                date: now
            )
        )
        XCTAssertFalse(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: start,
                end: now.addingTimeInterval(-6000),
                state: &state,
                date: now
            )
        )
        XCTAssertFalse(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: start,
                end: start.addingTimeInterval(-60),
                state: &state,
                date: now
            )
        )

        let tokenBefore = state.changeToken
        let newStart = now.addingTimeInterval(-6600)
        let newEnd = now.addingTimeInterval(-4200)
        XCTAssertTrue(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: newStart,
                end: newEnd,
                state: &state,
                date: now
            )
        )
        XCTAssertEqual(state.shifts.first?.startDate, newStart)
        XCTAssertEqual(state.shifts.first?.endDate, newEnd)
        XCTAssertEqual(state.changeToken, tokenBefore + 1)

        // Saving the same interval again is a no-op.
        XCTAssertFalse(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: newStart,
                end: newEnd,
                state: &state,
                date: now
            )
        )
    }

    func testSetShiftIntervalOnActiveShiftOnlyMovesTheStart() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-3600)
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        ShiftEngine.startShift(state: &state, at: coordinate, date: start)
        _ = ShiftEngine.addEvent(
            state: &state,
            kind: .pickup,
            at: coordinate,
            date: start.addingTimeInterval(600)
        )
        let shiftID = state.activeShift?.id ?? UUID()

        // Start after the first event: rejected.
        XCTAssertFalse(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: start.addingTimeInterval(900),
                end: nil,
                state: &state,
                date: now
            )
        )
        // Future start: rejected.
        XCTAssertFalse(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: now.addingTimeInterval(60),
                end: nil,
                state: &state,
                date: now
            )
        )

        let tokenBefore = state.changeToken
        XCTAssertTrue(
            ShiftEngine.setShiftInterval(
                shiftID: shiftID,
                start: start.addingTimeInterval(300),
                end: nil,
                state: &state,
                date: now
            )
        )
        XCTAssertEqual(state.activeShift?.startDate, start.addingTimeInterval(300))
        XCTAssertNil(state.activeShift?.endDate)
        XCTAssertEqual(state.changeToken, tokenBefore + 1)
    }

    // MARK: Manual shift

    func testAddManualShiftStoresIntervalPayoutDistanceAndManualDrops() {
        var state = SharedState()
        let now = Date()
        let start = now.addingTimeInterval(-7200)
        let end = now.addingTimeInterval(-3600)

        let shift = ShiftEngine.addManualShift(
            start: start,
            end: end,
            payout: 12_000,
            distanceMeters: 25_500,
            manualDropCount: 7,
            state: &state,
            date: now
        )

        XCTAssertNotNil(shift)
        XCTAssertEqual(state.shifts.count, 1)
        XCTAssertEqual(shift?.payout, 12_000)
        XCTAssertEqual(shift?.distanceMeters, 25_500)
        XCTAssertEqual(shift?.dropCount, 7)
        XCTAssertEqual(shift?.eventDropCount, 0)
        XCTAssertEqual(shift?.pickupCount, 0)
        XCTAssertEqual(shift?.manualDrops, 7)
        XCTAssertFalse(shift?.canDropoff ?? true)
        XCTAssertTrue(shift?.points.isEmpty ?? false)
        XCTAssertTrue(shift?.events.isEmpty ?? false)
        XCTAssertEqual(state.changeToken, 1)
    }

    func testAddManualShiftRejectsInvalidIntervals() {
        var state = SharedState()
        let now = Date()

        XCTAssertNil(
            ShiftEngine.addManualShift(
                start: now,
                end: now.addingTimeInterval(-60),
                state: &state,
                date: now
            )
        )
        XCTAssertNil(
            ShiftEngine.addManualShift(
                start: now,
                end: now.addingTimeInterval(60),
                state: &state,
                date: now
            )
        )
        XCTAssertTrue(state.shifts.isEmpty)
        XCTAssertEqual(state.changeToken, 0)
    }

    func testManualDropCountCountsInStatisticsButNotInTheOrderInvariant() {
        let coordinate = Coordinate(latitude: 47.5, longitude: 19.04)
        let start = Date().addingTimeInterval(-600)
        let end = Date()
        var shift = Shift(startDate: start, endDate: end, manualDropCount: 4)
        shift.events = [
            OrderEvent(kind: .pickup, coordinate: coordinate, timestamp: start.addingTimeInterval(60)),
            OrderEvent(kind: .dropoff, coordinate: coordinate, timestamp: start.addingTimeInterval(120))
        ]

        XCTAssertEqual(shift.eventDropCount, 1)
        XCTAssertEqual(shift.manualDrops, 4)
        XCTAssertEqual(shift.dropCount, 5)
        XCTAssertEqual(shift.pickupCount, 1)
        XCTAssertEqual(shift.pendingDropCount, 0)
        XCTAssertFalse(shift.canDropoff)
    }

    func testShiftKeepsManualDropCountThroughCodable() throws {
        let shift = Shift(
            startDate: Date().addingTimeInterval(-600),
            endDate: Date(),
            payout: 1_000,
            manualDropCount: 5
        )
        let data = try JSONEncoder().encode(shift)
        let decoded = try JSONDecoder().decode(Shift.self, from: data)
        XCTAssertEqual(decoded.manualDropCount, 5)
        XCTAssertEqual(decoded.dropCount, 5)
    }

    func testRemoteShiftRoundTripsManualDropCount() {
        let shift = Shift(
            startDate: Date().addingTimeInterval(-600),
            endDate: Date(),
            payout: 1_000,
            manualDropCount: 5
        )
        let row = RemoteShift(shift: shift, userID: UUID())
        XCTAssertEqual(row.manualDropCount, 5)
        XCTAssertEqual(row.shift.manualDropCount, 5)
        XCTAssertEqual(row.shift.dropCount, 5)
    }

    // MARK: Polyline simplification

    func testPolylineSimplificationKeepsEndpointsAndDropsCollinearPoints() {
        let coordinates = (0...10).map { index in
            Coordinate(latitude: 47.5, longitude: 19.0 + Double(index) * 0.0001)
        }

        let simplified = PolylineSimplifier.simplify(coordinates, toleranceMeters: 3)

        XCTAssertEqual(simplified.count, 2)
        XCTAssertEqual(simplified.first, coordinates.first)
        XCTAssertEqual(simplified.last, coordinates.last)
    }

    func testPolylineSimplificationKeepsCornersOutsideTolerance() {
        let coordinates = [
            Coordinate(latitude: 47.5, longitude: 19.0),
            Coordinate(latitude: 47.5, longitude: 19.001),
            Coordinate(latitude: 47.501, longitude: 19.001),
            Coordinate(latitude: 47.501, longitude: 19.002)
        ]

        let simplified = PolylineSimplifier.simplify(coordinates, toleranceMeters: 3)

        XCTAssertEqual(simplified, coordinates)
    }

    func testPolylineSimplificationLeavesShortRoutesUntouched() {
        let coordinates = [
            Coordinate(latitude: 47.5, longitude: 19.0),
            Coordinate(latitude: 47.5, longitude: 19.0001)
        ]

        XCTAssertEqual(PolylineSimplifier.simplify(coordinates, toleranceMeters: 3), coordinates)
        XCTAssertEqual(PolylineSimplifier.simplify([], toleranceMeters: 3), [])
    }

    func testPolylineSimplificationHonoursMaximumPointsForLongRoutes() {
        // Tiny (~0.55 m) zigzag bumps along a straight line: a 3 m tolerance
        // collapses them, but a tighter tolerance keeps many points.
        var coordinates: [Coordinate] = []
        for index in 0..<600 {
            let latitude = 47.5 + (index.isMultiple(of: 2) ? 0.0 : 0.000005)
            coordinates.append(
                Coordinate(latitude: latitude, longitude: 19.0 + Double(index) * 0.00002)
            )
        }

        let simplified = PolylineSimplifier.simplify(
            coordinates,
            toleranceMeters: 0.1,
            maximumPoints: 20
        )

        XCTAssertLessThanOrEqual(simplified.count, 20)
        XCTAssertEqual(simplified.first, coordinates.first)
        XCTAssertEqual(simplified.last, coordinates.last)
    }

    @MainActor
    func testRouteSnapperSimplifiesOnlyWhenEnabled() {
        let start = Date()
        let points = (0..<50).map { index in
            TrackPoint(
                latitude: 47.5,
                longitude: 19.0 + Double(index) * 0.00001,
                timestamp: start.addingTimeInterval(Double(index))
            )
        }

        let plain = RouteSnapper()
        plain.update(points: points)
        XCTAssertEqual(plain.segments.count, 1)
        XCTAssertEqual(plain.segments.first?.coordinates.count, 50)

        let simplified = RouteSnapper()
        simplified.simplifiesSegments = true
        simplified.update(points: points)
        XCTAssertEqual(simplified.segments.count, 1)
        XCTAssertEqual(simplified.segments.first?.coordinates.count, 2)
        XCTAssertEqual(simplified.segments.first?.coordinates.first?.latitude, 47.5)
        XCTAssertEqual(simplified.segments.first?.coordinates.last?.longitude, points.last?.longitude)
    }
}
