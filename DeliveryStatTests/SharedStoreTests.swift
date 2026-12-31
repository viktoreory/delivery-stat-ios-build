import XCTest
@testable import DeliveryStat

final class SharedStoreTests: XCTestCase {
    private var directory: URL!
    private var fallbackBase: URL!
    private var defaults: UserDefaults {
        UserDefaults(suiteName: SharedConfig.appGroupID) ?? .standard
    }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DeliveryStatTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fallbackBase = directory.appendingPathComponent("fallback", isDirectory: true)
        SharedStore.overrideDirectory = directory
        SharedStore.overrideLocalDirectory = fallbackBase
        SharedStore.forceLocalFallback = false
        SharedStore.disableRouteFilesForTesting = false
        defaults.removeObject(forKey: SharedConfig.stateKey)
        defaults.removeObject(forKey: SharedConfig.changeTokenKey)
    }

    override func tearDownWithError() throws {
        SharedStore.overrideDirectory = nil
        SharedStore.overrideLocalDirectory = nil
        SharedStore.forceLocalFallback = false
        SharedStore.disableRouteFilesForTesting = false
        defaults.removeObject(forKey: SharedConfig.stateKey)
        defaults.removeObject(forKey: SharedConfig.changeTokenKey)
        try? FileManager.default.removeItem(at: directory)
    }

    func testMissingStoreLoadsAsEmpty() throws {
        switch SharedStore.loadResult() {
        case .success(let state):
            XCTAssertNil(state)
        case .failure(let error):
            XCTFail("expected an empty state, got \(error)")
        }
    }

    func testSaveAndLoadRoundTrip() throws {
        var state = SharedState()
        state.changeToken = 7

        XCTAssertTrue(SharedStore.save(state))

        switch SharedStore.loadResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.changeToken, 7)
        case .failure(let error):
            XCTFail("expected a loadable state, got \(error)")
        }
    }

    func testCorruptPrimaryFileFallsBackToTheBackup() throws {
        var first = SharedState()
        first.changeToken = 1
        XCTAssertTrue(SharedStore.save(first))

        // The second save keeps the first as the rollback copy.
        var second = SharedState()
        second.changeToken = 2
        XCTAssertTrue(SharedStore.save(second))

        // Also drop the UserDefaults mirror so the file chain is what is tested.
        defaults.removeObject(forKey: SharedConfig.stateKey)

        let fileURL = directory.appendingPathComponent(SharedConfig.stateFileName)
        try Data("{ this is not json".utf8).write(to: fileURL)

        switch SharedStore.loadResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.changeToken, 1, "the last good copy should win")
        case .failure(let error):
            XCTFail("expected the backup to be restored, got \(error)")
        }
    }

    func testUnreadableStoreWithoutFallbackIsAFailure() throws {
        // No backup, no UserDefaults mirror: the app must be told that data
        // exists but cannot be read, so it does not overwrite it.
        let fileURL = directory.appendingPathComponent(SharedConfig.stateFileName)
        try Data("{ this is not json".utf8).write(to: fileURL)

        switch SharedStore.loadResult() {
        case .success(let state):
            XCTFail("expected a failure, got state \(String(describing: state))")
        case .failure:
            break
        }
    }

    func testEmptyStateIsNotTreatedAsStoredData() throws {
        let fileURL = directory.appendingPathComponent(SharedConfig.stateFileName)
        // setUp() hands us an empty directory, so there is usually nothing to
        // delete; `removeItem` would throw NSFileNoSuchFileError and fail the
        // test for the wrong reason.
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }

        switch SharedStore.loadResult() {
        case .success(let state):
            XCTAssertNil(state)
        case .failure:
            XCTFail("a missing file is not a corrupt file")
        }
    }

    func testUnreadableStoreIsSetAsideSoSavingCanContinue() throws {
        let fileURL = directory.appendingPathComponent(SharedConfig.stateFileName)
        try Data("this is not json".utf8).write(to: fileURL)

        // The loader retries, then reports the corruption.
        switch SharedStore.loadResult() {
        case .success:
            XCTFail("a corrupt file must not decode")
        case .failure:
            break
        }

        // The broken file is moved aside instead of being overwritten, so the
        // session can keep saving (#26).
        XCTAssertTrue(SharedStore.preserveUnreadableStore())
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertTrue(SharedStore.save(SharedState()))

        switch SharedStore.loadResult() {
        case .success(let reloaded):
            XCTAssertNotNil(reloaded)
        case .failure(let error):
            XCTFail("the fresh store must load, got \(error)")
        }
    }

    // MARK: Undo persists over the stale store copy (#45)

    @MainActor
    private func clearDevModeDefaults() {
        UserDefaults.standard.removeObject(forKey: DevControl.enabledForUserKey)
        UserDefaults.standard.removeObject(forKey: DevControl.legacyEnabledDefaultsKey)
    }

    @MainActor
    private func withDevModeAppState(_ body: (AppState) async throws -> Void) async throws {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let appState = AppState()
        appState.applySessionDevModeAccess(userID: UUID(), isTester: true)
        appState.enableDevMode()
        try await body(appState)
    }

    @MainActor
    func testUndoLastEventDoesNotComeBackAfterPersist() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.addOrder(.pickup)

            let eventID = try XCTUnwrap(appState.activeShift?.events.first?.id)
            XCTAssertEqual(appState.activeShift?.events.count, 1)

            appState.undoLastEvent()
            await appState.flushPendingPersistence()

            XCTAssertTrue(appState.activeShift?.events.isEmpty ?? false)
            let stored = SharedStore.load()
            XCTAssertTrue(stored.activeShift?.events.isEmpty ?? false)
            XCTAssertFalse(stored.activeShift?.events.contains { $0.id == eventID } ?? false)
        }
    }

    @MainActor
    func testUndoRemovesAnEventRecordedByLiveActivity() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            await appState.flushPendingPersistence()

            // The Live Activity path: load the shared state, record an
            // event, save it. The app's memory has not seen this event yet.
            var stored = SharedStore.load()
            let event = try XCTUnwrap(ShiftEngine.addEvent(state: &stored, kind: .pickup, at: nil))
            XCTAssertTrue(SharedStore.save(stored))

            appState.undoLastEvent()
            await appState.flushPendingPersistence()

            XCTAssertTrue(appState.activeShift?.events.isEmpty ?? false)
            let afterUndo = SharedStore.load()
            XCTAssertTrue(afterUndo.activeShift?.events.isEmpty ?? false)
            XCTAssertFalse(afterUndo.activeShift?.events.contains { $0.id == event.id } ?? false)
        }
    }

    // MARK: Single event deletion

    @MainActor
    func testDeleteEventFromActiveShiftPersistsAndDoesNotComeBack() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.addOrder(.pickup)
            appState.addOrder(.pickup)
            appState.addOrder(.dropoff)
            await appState.flushPendingPersistence()

            let events = try XCTUnwrap(appState.activeShift?.events)
            XCTAssertEqual(events.count, 3)
            let toDelete = try XCTUnwrap(events.first { $0.kind == .pickup })

            guard case .success = appState.deleteEvent(eventID: toDelete.id) else {
                return XCTFail("deleting a pickup from the active shift must succeed")
            }
            await appState.flushPendingPersistence()

            XCTAssertEqual(appState.activeShift?.events.count, 2)
            XCTAssertFalse(appState.activeShift?.events.contains { $0.id == toDelete.id } ?? true)

            let stored = SharedStore.load()
            XCTAssertEqual(stored.activeShift?.events.count, 2)
            XCTAssertFalse(stored.activeShift?.events.contains { $0.id == toDelete.id } ?? true)
        }
    }

    @MainActor
    func testDeleteEventRemovesAnEventRecordedByLiveActivity() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            await appState.flushPendingPersistence()

            // The Live Activity path: load the shared state, record an event,
            // save it. The app's memory has not seen this event yet.
            var stored = SharedStore.load()
            let event = try XCTUnwrap(ShiftEngine.addEvent(state: &stored, kind: .pickup, at: nil))
            XCTAssertTrue(SharedStore.save(stored))

            guard case .success = appState.deleteEvent(eventID: event.id) else {
                return XCTFail("deleting an event recorded by the Live Activity must succeed")
            }
            await appState.flushPendingPersistence()

            XCTAssertTrue(appState.activeShift?.events.isEmpty ?? false)
            let afterDelete = SharedStore.load()
            XCTAssertTrue(afterDelete.activeShift?.events.isEmpty ?? false)
        }
    }

    @MainActor
    func testDeleteEventRejectsInvariantBreachWithoutChangingState() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.addOrder(.pickup)
            appState.addOrder(.dropoff)
            await appState.flushPendingPersistence()

            let pickupID = try XCTUnwrap(appState.activeShift?.events.first { $0.kind == .pickup }?.id)
            let tokenBefore = appState.state.changeToken
            let updatedBefore = appState.activeShift?.updatedAt

            guard case .failure(.breaksOrderInvariant) = appState.deleteEvent(eventID: pickupID) else {
                return XCTFail("removing the only pickup must be rejected")
            }
            await appState.flushPendingPersistence()

            XCTAssertEqual(appState.activeShift?.events.count, 2)
            XCTAssertEqual(appState.state.changeToken, tokenBefore)
            XCTAssertEqual(appState.activeShift?.updatedAt, updatedBefore)
        }
    }

    @MainActor
    func testDeleteEventFromClosedShiftUpdatesTimestampAndNotifiesSync() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.addOrder(.pickup)
            appState.addOrder(.pickup)
            appState.addOrder(.dropoff)
            appState.stopShift()
            await appState.flushPendingPersistence()

            let shiftBefore = try XCTUnwrap(appState.state.shifts.first)
            let toDelete = try XCTUnwrap(shiftBefore.events.first { $0.kind == .pickup })
            var synced: [UUID] = []
            appState.syncShiftChanged = { synced.append($0) }

            guard case .success = appState.deleteEvent(eventID: toDelete.id) else {
                return XCTFail("deleting a pickup from the closed shift must succeed")
            }
            await appState.flushPendingPersistence()

            let shiftAfter = try XCTUnwrap(appState.state.shifts.first)
            XCTAssertEqual(shiftAfter.events.count, 2)
            XCTAssertFalse(shiftAfter.events.contains { $0.id == toDelete.id })
            XCTAssertGreaterThan(
                try XCTUnwrap(shiftAfter.updatedAt),
                try XCTUnwrap(shiftBefore.updatedAt)
            )
            XCTAssertEqual(synced, [shiftBefore.id])

            let stored = SharedStore.load()
            XCTAssertFalse(stored.shifts.first?.events.contains { $0.id == toDelete.id } ?? true)
        }
    }

    @MainActor
    func testAddEventToClosedShiftPersistsNotifiesSyncAndLeavesRouteUntouched() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.devMove(.north, stepMeters: 20)
            appState.stopShift()
            await appState.flushPendingPersistence()

            let shiftBefore = try XCTUnwrap(appState.state.shifts.first)
            let shiftID = shiftBefore.id
            let routeURL = try XCTUnwrap(SharedStore.routeFileURL(for: shiftID))
            let routeBefore = try Data(contentsOf: routeURL)
            let routePointCount = SharedStore.loadRoute(for: shiftID).count
            XCTAssertGreaterThan(routePointCount, 0)

            var synced: [UUID] = []
            appState.syncShiftChanged = { synced.append($0) }

            let shiftEnd = shiftBefore.endDate ?? shiftBefore.startDate
            let timestamp = shiftBefore.startDate.addingTimeInterval(
                max(0, shiftEnd.timeIntervalSince(shiftBefore.startDate)) / 2
            )
            let result = appState.addEventToClosedShift(
                shiftID: shiftID,
                kind: .pickup,
                coordinate: Coordinate(latitude: 47.52, longitude: 19.08),
                timestamp: timestamp,
                restaurant: "  Bamba  "
            )

            guard case .success(let event) = result else {
                return XCTFail("adding a pickup to the closed shift must succeed")
            }
            await appState.flushPendingPersistence()

            let shiftAfter = try XCTUnwrap(appState.state.shifts.first { $0.id == shiftID })
            XCTAssertEqual(shiftAfter.events.map(\.id), [event.id])
            XCTAssertEqual(shiftAfter.events.first?.restaurantName, "Bamba")
            XCTAssertGreaterThan(
                try XCTUnwrap(shiftAfter.updatedAt),
                try XCTUnwrap(shiftBefore.updatedAt)
            )
            XCTAssertEqual(synced, [shiftID])
            XCTAssertEqual(shiftAfter.distanceMeters, shiftBefore.distanceMeters)
            XCTAssertTrue(shiftAfter.points.isEmpty)
            XCTAssertEqual(
                try Data(contentsOf: routeURL),
                routeBefore,
                "the route file must stay untouched"
            )

            let stored = SharedStore.load()
            XCTAssertEqual(
                stored.shifts.first { $0.id == shiftID }?.events.map(\.id),
                [event.id]
            )
            XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, routePointCount)
        }
    }

    // MARK: Background persistence (#37)

    @MainActor
    func testQueuedPersistenceWritesTheLatestSnapshot() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.addOrder(.pickup)
            await appState.flushPendingPersistence()

            let stored = SharedStore.load()
            XCTAssertEqual(stored.activeShift?.events.count, 1)
            XCTAssertEqual(
                stored.activeShift?.points.count,
                appState.activeShift?.points.count
            )
        }
    }

    @MainActor
    func testPersistenceMergesLiveActivityEventBeforeSaving() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            await appState.flushPendingPersistence()

            var liveState = SharedStore.loadMetadata()
            XCTAssertNotNil(ShiftEngine.addEvent(state: &liveState, kind: .pickup, at: nil))
            XCTAssertTrue(SharedStore.saveMetadata(liveState))

            appState.addOrder(.pickup)
            await appState.flushPendingPersistence()

            let stored = SharedStore.load()
            XCTAssertEqual(stored.activeShift?.events.count, 2)
            XCTAssertEqual(appState.activeShift?.events.count, 2)
        }
    }

    @MainActor
    func testAsyncSaveWritesClosedRouteAndStripsPointsFromMemory() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.devMove(.north, stepMeters: 20)

            let shiftID = try XCTUnwrap(appState.activeShift?.id)
            let expectedPoints = try XCTUnwrap(appState.activeShift?.points.count)
            XCTAssertGreaterThan(expectedPoints, 1)

            appState.stopShift()
            await appState.flushPendingPersistence()

            XCTAssertEqual(appState.state.shifts.first?.id, shiftID)
            XCTAssertTrue(appState.state.shifts.first?.points.isEmpty ?? false)
            XCTAssertTrue(SharedStore.loadMetadata().shifts.first?.points.isEmpty ?? false)
            XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, expectedPoints)
        }
    }

    // MARK: Route points live separately from metadata (#46, #47)

    func testMetadataLoadSkipsRoutePointsAndFullLoadRestoresThem() throws {
        let shiftID = UUID()
        let start = Date().addingTimeInterval(-3600)
        let points = [
            TrackPoint(latitude: 47.4979, longitude: 19.0402, timestamp: start),
            TrackPoint(latitude: 47.5012, longitude: 19.0458, timestamp: start.addingTimeInterval(60))
        ]
        let shift = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(120),
            points: points,
            distanceMeters: 700
        )
        var state = SharedState(shifts: [shift])
        state.changeToken = 3

        XCTAssertTrue(SharedStore.save(state))

        switch SharedStore.loadMetadataResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.shifts.first?.id, shiftID)
            XCTAssertEqual(loaded?.shifts.first?.distanceMeters, 700)
            XCTAssertTrue(loaded?.shifts.first?.points.isEmpty ?? false)
        case .failure(let error):
            XCTFail("metadata load failed: \(error)")
        }

        // The route file is separate and contains the points.
        XCTAssertTrue(SharedStore.routeExists(for: shiftID))
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 2)

        switch SharedStore.loadResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.shifts.first?.points.count, 2)
        case .failure(let error):
            XCTFail("full load failed: \(error)")
        }
    }

    func testSaveMetadataDoesNotRewriteTheRouteFile() throws {
        let shiftID = UUID()
        let start = Date().addingTimeInterval(-3600)
        let point = TrackPoint(latitude: 47.4979, longitude: 19.0402, timestamp: start)
        let shift = Shift(id: shiftID, startDate: start, points: [point], updatedAt: start)
        var state = SharedState(activeShift: shift)
        state.changeToken = 1
        state.lastLocation = point

        XCTAssertTrue(SharedStore.save(state))
        let routeURL = try XCTUnwrap(SharedStore.routeFileURL(for: shiftID))
        let routeBefore = try Data(contentsOf: routeURL)

        // Live Activity path: metadata-only load, record event, metadata save.
        var metadata = SharedStore.loadMetadata()
        XCTAssertNotNil(ShiftEngine.addEvent(state: &metadata, kind: .pickup, at: nil))
        XCTAssertTrue(SharedStore.saveMetadata(metadata))

        XCTAssertEqual(try Data(contentsOf: routeURL), routeBefore, "the route file must stay untouched")
        let after = SharedStore.load()
        XCTAssertEqual(after.activeShift?.events.count, 1)
        XCTAssertEqual(after.activeShift?.points.count, 1)
    }

    func testLegacyInlineStateMigratesRoutePointsOnMetadataLoad() throws {
        let shiftID = UUID()
        let start = Date().addingTimeInterval(-600)
        let point = TrackPoint(latitude: 47.5, longitude: 19.05, timestamp: start)
        let shift = Shift(id: shiftID, startDate: start, points: [point], updatedAt: start)
        var state = SharedState(activeShift: shift)
        state.changeToken = 9

        let fileURL = directory.appendingPathComponent(SharedConfig.stateFileName)
        try JSONEncoder().encode(state).write(to: fileURL)
        defaults.removeObject(forKey: SharedConfig.stateKey)
        defaults.removeObject(forKey: SharedConfig.changeTokenKey)

        switch SharedStore.loadMetadataResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.changeToken, 9)
            XCTAssertTrue(loaded?.activeShift?.points.isEmpty ?? false)
        case .failure(let error):
            XCTFail("legacy metadata load failed: \(error)")
        }

        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 1)
        let rewritten = try JSONDecoder().decode(SharedState.self, from: Data(contentsOf: fileURL))
        XCTAssertTrue(rewritten.activeShift?.points.isEmpty ?? false)
    }

    func testSavingWithoutADeletedShiftRemovesItsRouteFile() throws {
        let shiftID = UUID()
        let shift = Shift(
            id: shiftID,
            startDate: Date().addingTimeInterval(-3600),
            endDate: Date(),
            points: [TrackPoint(latitude: 47.5, longitude: 19.05, timestamp: Date())]
        )
        XCTAssertTrue(SharedStore.save(SharedState(shifts: [shift])))
        XCTAssertTrue(SharedStore.routeExists(for: shiftID))

        XCTAssertTrue(SharedStore.save(SharedState(shifts: [])))
        XCTAssertFalse(SharedStore.routeExists(for: shiftID))
    }

    @MainActor
    func testAppStateLoadsActiveRouteButNotClosedRoutesOnLaunch() throws {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let start = Date().addingTimeInterval(-3600)
        let closedID = UUID()
        let activeID = UUID()
        let closed = Shift(
            id: closedID,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            points: [TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: start)]
        )
        let active = Shift(
            id: activeID,
            startDate: start.addingTimeInterval(900),
            points: [TrackPoint(latitude: 47.50, longitude: 19.05, timestamp: start)]
        )
        var state = SharedState(activeShift: active, shifts: [closed])
        state.changeToken = 4
        XCTAssertTrue(SharedStore.save(state))

        let appState = AppState()
        appState.applySessionDevModeAccess(userID: UUID(), isTester: true)
        appState.enableDevMode()

        XCTAssertEqual(appState.state.shifts.first?.id, closedID)
        XCTAssertTrue(appState.state.shifts.first?.points.isEmpty ?? false, "history metadata must stay small")
        XCTAssertEqual(appState.activeShift?.points.count, 1, "the running shift keeps its route in memory")
        XCTAssertEqual(SharedStore.loadRoute(for: closedID).count, 1)
    }

    @MainActor
    func testReloadFromStoreSkipsUnchangedTokenAndAdoptsLiveActivityMetadata() async throws {
        try await withDevModeAppState { appState in
            appState.startShift()
            await appState.flushPendingPersistence()
            let shiftID = try XCTUnwrap(appState.activeShift?.id)
            let routeURL = try XCTUnwrap(SharedStore.routeFileURL(for: shiftID))
            let routeBefore = try Data(contentsOf: routeURL)

            // Same change token: the store must not be decoded on foreground
            // reload, so even a broken file is ignored (#47).
            let stateURL = directory.appendingPathComponent(SharedConfig.stateFileName)
            try Data("{ broken".utf8).write(to: stateURL)
            appState.reloadFromStore()
            XCTAssertNotNil(appState.activeShift)
            XCTAssertNil(appState.stateLoadError)

            // A real Live Activity action bumps the token; reload adopts the
            // metadata event without touching the route file (#46).
            var liveState = SharedStore.loadMetadata()
            XCTAssertNotNil(ShiftEngine.addEvent(state: &liveState, kind: .pickup, at: nil))
            XCTAssertTrue(SharedStore.saveMetadata(liveState))

            appState.reloadFromStore()
            XCTAssertEqual(appState.activeShift?.events.count, 1)
            XCTAssertEqual(appState.activeShift?.points.count, 1)
            XCTAssertEqual(try Data(contentsOf: routeURL), routeBefore)
        }
    }

    // MARK: Local fallback route store

    func testLocalFallbackRouteStoreWritesRoutesOutsideMetadata() throws {
        SharedStore.forceLocalFallback = true
        let shiftID = UUID()
        let start = Date().addingTimeInterval(-3600)
        let points = [
            TrackPoint(latitude: 47.4979, longitude: 19.0402, timestamp: start),
            TrackPoint(latitude: 47.5012, longitude: 19.0458, timestamp: start.addingTimeInterval(60))
        ]
        let shift = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(120),
            points: points,
            distanceMeters: 700
        )
        var state = SharedState(shifts: [shift])
        state.changeToken = 5

        XCTAssertTrue(SharedStore.usesRouteFiles)
        XCTAssertEqual(SharedStore.routeStoreMode, .localFallback)
        XCTAssertTrue(SharedStore.save(state))

        let routeURL = try XCTUnwrap(SharedStore.routeFileURL(for: shiftID))
        XCTAssertTrue(routeURL.path.hasPrefix(fallbackBase.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: routeURL.path))
        XCTAssertEqual(SharedStore.routeFileCount(), 1)
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 2)

        let metadataData = try XCTUnwrap(defaults.data(forKey: SharedConfig.stateKey))
        let metadata = try JSONDecoder().decode(SharedState.self, from: metadataData)
        XCTAssertTrue(metadata.shifts.first?.points.isEmpty ?? false, "metadata must not carry inline points")

        switch SharedStore.loadMetadataResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.shifts.first?.id, shiftID)
            XCTAssertTrue(loaded?.shifts.first?.points.isEmpty ?? false)
        case .failure(let error):
            XCTFail("metadata load failed: \(error)")
        }

        switch SharedStore.loadResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.shifts.first?.points.count, 2)
        case .failure(let error):
            XCTFail("full load failed: \(error)")
        }
    }

    func testInlineRoutesMigrateIntoLocalFallbackStore() throws {
        SharedStore.forceLocalFallback = true
        let shiftID = UUID()
        let start = Date().addingTimeInterval(-600)
        let point = TrackPoint(latitude: 47.5, longitude: 19.05, timestamp: start)
        let shift = Shift(id: shiftID, startDate: start, points: [point], updatedAt: start)
        var state = SharedState(shifts: [shift])
        state.changeToken = 9
        defaults.set(try JSONEncoder().encode(state), forKey: SharedConfig.stateKey)
        defaults.set(9, forKey: SharedConfig.changeTokenKey)

        switch SharedStore.loadMetadataResult() {
        case .success(let loaded):
            XCTAssertEqual(loaded?.changeToken, 9)
            XCTAssertTrue(loaded?.shifts.first?.points.isEmpty ?? false)
        case .failure(let error):
            XCTFail("legacy fallback load failed: \(error)")
        }

        XCTAssertEqual(SharedStore.routeStoreMode, .localFallback)
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 1)
        let rewrittenData = try XCTUnwrap(defaults.data(forKey: SharedConfig.stateKey))
        let rewritten = try JSONDecoder().decode(SharedState.self, from: rewrittenData)
        XCTAssertTrue(rewritten.shifts.first?.points.isEmpty ?? false)
    }

    func testLoadRouteResultDistinguishesMissingAndFailureAndUsesBackup() throws {
        let shiftID = UUID()
        XCTAssertEqual(SharedStore.loadRouteResult(for: shiftID), .missing)

        let first = TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: Date())
        let second = TrackPoint(latitude: 47.50, longitude: 19.05, timestamp: Date())
        XCTAssertTrue(SharedStore.saveRoute([first], for: shiftID))
        XCTAssertEqual(SharedStore.loadRouteResult(for: shiftID), .loaded([first]))

        // The second save keeps the first route as the `.bak` copy.
        XCTAssertTrue(SharedStore.saveRoute([first, second], for: shiftID))
        let primaryURL = try XCTUnwrap(SharedStore.routeFileURL(for: shiftID))
        try Data("{ not json".utf8).write(to: primaryURL)

        XCTAssertEqual(
            SharedStore.loadRouteResult(for: shiftID),
            .loaded([first]),
            "a corrupt primary file should fall back to the backup"
        )

        try Data("still not json".utf8).write(to: primaryURL.appendingPathExtension(".bak"))
        guard case .failure = SharedStore.loadRouteResult(for: shiftID) else {
            XCTFail("expected a failure when both route files are corrupt")
            return
        }
    }

    @MainActor
    func testAppStateStripsClosedRoutePointsInFallbackModeAfterSaving() async throws {
        SharedStore.forceLocalFallback = true
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.devMove(.north, stepMeters: 20)

            let shiftID = try XCTUnwrap(appState.activeShift?.id)
            let expectedPoints = try XCTUnwrap(appState.activeShift?.points.count)
            XCTAssertGreaterThan(expectedPoints, 1)

            appState.stopShift()
            await appState.flushPendingPersistence()

            XCTAssertEqual(SharedStore.routeStoreMode, .localFallback)
            XCTAssertEqual(appState.state.shifts.first?.id, shiftID)
            XCTAssertTrue(appState.state.shifts.first?.points.isEmpty ?? false)
            XCTAssertTrue(SharedStore.loadMetadata().shifts.first?.points.isEmpty ?? false)
            XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, expectedPoints)
        }
    }

    @MainActor
    func testAppStateKeepsClosedRoutePointsInMemoryWhenRouteStoreIsUnavailable() async throws {
        SharedStore.forceLocalFallback = true
        SharedStore.disableRouteFilesForTesting = true
        try await withDevModeAppState { appState in
            appState.startShift()
            appState.devMove(.north, stepMeters: 20)

            let expectedPoints = try XCTUnwrap(appState.activeShift?.points.count)
            appState.stopShift()
            await appState.flushPendingPersistence()

            XCTAssertFalse(SharedStore.usesRouteFiles)
            let closed = try XCTUnwrap(appState.state.shifts.first)
            XCTAssertEqual(closed.points.count, expectedPoints)
            XCTAssertEqual(SharedStore.loadMetadata().shifts.first?.points.count, expectedPoints)
        }
    }

    // MARK: Sync route handling

    @MainActor
    func testApplySyncedShiftsKeepsRemoteRouteOutOfMemoryAndCreatesRouteFile() async throws {
        let start = Date().addingTimeInterval(-3600)
        let shiftID = UUID()
        let points = [
            TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: start),
            TrackPoint(latitude: 47.50, longitude: 19.05, timestamp: start.addingTimeInterval(60)),
            TrackPoint(latitude: 47.51, longitude: 19.06, timestamp: start.addingTimeInterval(120))
        ]
        let remote = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            points: points,
            distanceMeters: 1500
        )
        let appState = AppState()
        appState.applySyncedShifts([remote], deletedIDs: [])
        await appState.flushPendingPersistence()

        XCTAssertEqual(appState.state.shifts.first?.id, shiftID)
        XCTAssertTrue(appState.state.shifts.first?.points.isEmpty ?? false, "closed route points must not enter memory")
        XCTAssertTrue(SharedStore.routeExists(for: shiftID))
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 3)
    }

    @MainActor
    func testApplySyncedShiftsDoesNotShortenExistingLocalRoute() async throws {
        let start = Date().addingTimeInterval(-3600)
        let shiftID = UUID()
        let localPoints = [
            TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: start),
            TrackPoint(latitude: 47.50, longitude: 19.05, timestamp: start.addingTimeInterval(60)),
            TrackPoint(latitude: 47.51, longitude: 19.06, timestamp: start.addingTimeInterval(120))
        ]
        let local = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            points: localPoints,
            payout: 100,
            updatedAt: start.addingTimeInterval(1800)
        )
        let appState = AppState()
        appState.applySyncedShifts([local], deletedIDs: [])
        await appState.flushPendingPersistence()

        let remote = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            points: [localPoints[0]],
            payout: 500,
            updatedAt: start.addingTimeInterval(3600)
        )
        appState.applySyncedShifts([remote], deletedIDs: [])
        await appState.flushPendingPersistence()

        XCTAssertEqual(appState.state.shifts.first?.payout, 500)
        XCTAssertTrue(appState.state.shifts.first?.points.isEmpty ?? false)
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).map(\.id), localPoints.map(\.id))
    }

    @MainActor
    func testApplySyncedShiftsAdoptsMoreCompleteRemoteRoute() async throws {
        let start = Date().addingTimeInterval(-3600)
        let shiftID = UUID()
        let first = TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: start)
        let local = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            points: [first],
            updatedAt: start.addingTimeInterval(1800)
        )
        let appState = AppState()
        appState.applySyncedShifts([local], deletedIDs: [])
        await appState.flushPendingPersistence()
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 1)

        let remotePoints = [
            first,
            TrackPoint(latitude: 47.50, longitude: 19.05, timestamp: start.addingTimeInterval(60)),
            TrackPoint(latitude: 47.51, longitude: 19.06, timestamp: start.addingTimeInterval(120))
        ]
        let remote = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            points: remotePoints,
            updatedAt: start.addingTimeInterval(3600)
        )
        appState.applySyncedShifts([remote], deletedIDs: [])
        await appState.flushPendingPersistence()

        XCTAssertTrue(appState.state.shifts.first?.points.isEmpty ?? false)
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 3)
    }

    func testRouteHydrationForUploadUsesLocalFallbackStore() throws {
        SharedStore.forceLocalFallback = true
        let shiftID = UUID()
        let start = Date().addingTimeInterval(-3600)
        let points = [
            TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: start),
            TrackPoint(latitude: 47.50, longitude: 19.05, timestamp: start.addingTimeInterval(60))
        ]
        let metadataOnly = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(1800)
        )
        XCTAssertTrue(SharedStore.saveRoute(points, for: shiftID))

        let hydrated = SharedStore.shiftWithRouteLoaded(metadataOnly)
        XCTAssertEqual(hydrated.points, points)

        let row = RemoteShift(shift: hydrated, userID: UUID())
        XCTAssertEqual(row.route?.count, 2)
        XCTAssertEqual(row.routePoints, 2)
    }

    func testMergeWithNewerStoredMetadataKeepsLocalRouteFile() throws {
        let shiftID = UUID()
        let start = Date().addingTimeInterval(-3600)
        let points = [
            TrackPoint(latitude: 47.49, longitude: 19.04, timestamp: start),
            TrackPoint(latitude: 47.50, longitude: 19.05, timestamp: start.addingTimeInterval(60))
        ]
        let local = Shift(
            id: shiftID,
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            points: points,
            payout: 100,
            updatedAt: start.addingTimeInterval(1800)
        )
        XCTAssertTrue(SharedStore.save(SharedState(shifts: [local])))
        let routeURL = try XCTUnwrap(SharedStore.routeFileURL(for: shiftID))
        let routeBefore = try Data(contentsOf: routeURL)

        var memoryShift = local.withoutRoutePoints()
        memoryShift.updatedAt = start.addingTimeInterval(1800)
        var memory = SharedState(shifts: [memoryShift])
        memory.changeToken = 1

        var storedShift = memoryShift
        storedShift.payout = 900
        storedShift.updatedAt = start.addingTimeInterval(3600)
        var stored = SharedState(shifts: [storedShift])
        stored.changeToken = 2

        let merged = SharedStateMerge.merge(memory: memory, stored: stored)
        XCTAssertEqual(merged.shifts.first?.payout, 900)
        XCTAssertTrue(SharedStore.save(merged))

        XCTAssertTrue(SharedStore.routeExists(for: shiftID))
        XCTAssertEqual(try Data(contentsOf: routeURL), routeBefore)
        XCTAssertEqual(SharedStore.loadRoute(for: shiftID).count, 2)
    }

    // MARK: DevMode access (#17)

    @MainActor
    func testLegacyDevModeDefaultsKeyDoesNotEnableDevMode() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        UserDefaults.standard.set(true, forKey: DevControl.legacyEnabledDefaultsKey)
        let appState = AppState()

        XCTAssertFalse(appState.isDevMode)
        XCTAssertFalse(appState.isDevModeEligible)
        XCTAssertNil(UserDefaults.standard.object(forKey: DevControl.legacyEnabledDefaultsKey))
    }

    @MainActor
    func testDevModeCannotBeEnabledWithoutEligibleSession() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let appState = AppState()
        appState.enableDevMode()
        XCTAssertFalse(appState.isDevMode)

        appState.applySessionDevModeAccess(userID: UUID(), isTester: false)
        appState.enableDevMode()
        XCTAssertFalse(appState.isDevMode)
        XCTAssertFalse(appState.isDevModeEligible)
    }

    @MainActor
    func testTesterCanEnableDevModeWithoutPassword() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let userID = UUID()
        let appState = AppState()
        appState.applySessionDevModeAccess(userID: userID, isTester: true)
        XCTAssertTrue(appState.isDevModeEligible)
        XCTAssertFalse(appState.isDevMode)

        appState.enableDevMode()
        XCTAssertTrue(appState.isDevMode)
        XCTAssertNotNil(appState.devLocation)
        XCTAssertEqual(appState.enabledForUserID, userID)
    }

    @MainActor
    func testSignOutDisablesDevModeButKeepsStoredOwner() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let userID = UUID()
        let appState = AppState()
        appState.applySessionDevModeAccess(userID: userID, isTester: true)
        appState.enableDevMode()
        XCTAssertTrue(appState.isDevMode)

        appState.toast = nil
        appState.applySessionDevModeAccess(userID: nil, isTester: false)
        XCTAssertFalse(appState.isDevMode)
        XCTAssertFalse(appState.isDevModeEligible)
        XCTAssertEqual(appState.enabledForUserID, userID)

        appState.applySessionDevModeAccess(userID: userID, isTester: true)
        XCTAssertTrue(appState.isDevMode)
        XCTAssertNil(appState.toast)
    }

    @MainActor
    func testAnotherAccountDoesNotInheritDevMode() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let owner = UUID()
        let other = UUID()
        let appState = AppState()
        appState.applySessionDevModeAccess(userID: owner, isTester: true)
        appState.enableDevMode()
        XCTAssertTrue(appState.isDevMode)

        appState.applySessionDevModeAccess(userID: other, isTester: true)
        XCTAssertFalse(appState.isDevMode)
        XCTAssertTrue(appState.isDevModeEligible)
        XCTAssertEqual(appState.enabledForUserID, owner)

        appState.applySessionDevModeAccess(userID: owner, isTester: true)
        XCTAssertTrue(appState.isDevMode)

        appState.applySessionDevModeAccess(userID: other, isTester: true)
        XCTAssertFalse(appState.isDevMode)
        appState.enableDevMode()
        XCTAssertTrue(appState.isDevMode)
        XCTAssertEqual(appState.enabledForUserID, other)
    }

    @MainActor
    func testRevokedTesterLosesDevModeAndStoredOwner() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let userID = UUID()
        let appState = AppState()
        appState.applySessionDevModeAccess(userID: userID, isTester: true)
        appState.enableDevMode()
        XCTAssertTrue(appState.isDevMode)

        appState.applySessionDevModeAccess(userID: userID, isTester: false)
        XCTAssertFalse(appState.isDevMode)
        XCTAssertFalse(appState.isDevModeEligible)
        XCTAssertNil(appState.enabledForUserID)

        appState.applySessionDevModeAccess(userID: userID, isTester: true)
        XCTAssertTrue(appState.isDevModeEligible)
        XCTAssertFalse(appState.isDevMode)
        appState.enableDevMode()
        XCTAssertTrue(appState.isDevMode)
    }

    @MainActor
    func testQuitDevModeClearsStoredOwner() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let userID = UUID()
        let appState = AppState()
        appState.applySessionDevModeAccess(userID: userID, isTester: true)
        appState.enableDevMode()
        appState.quitDevMode()

        XCTAssertFalse(appState.isDevMode)
        XCTAssertNil(appState.enabledForUserID)

        appState.applySessionDevModeAccess(userID: userID, isTester: true)
        XCTAssertFalse(appState.isDevMode)
    }

    @MainActor
    func testNonTesterLoginDoesNotClearAnotherTestersOwner() {
        clearDevModeDefaults()
        defer { clearDevModeDefaults() }

        let owner = UUID()
        let other = UUID()
        let appState = AppState()
        appState.applySessionDevModeAccess(userID: owner, isTester: true)
        appState.enableDevMode()

        appState.applySessionDevModeAccess(userID: nil, isTester: false)
        appState.applySessionDevModeAccess(userID: other, isTester: false)
        XCTAssertFalse(appState.isDevMode)
        XCTAssertFalse(appState.isDevModeEligible)
        XCTAssertEqual(appState.enabledForUserID, owner)

        appState.applySessionDevModeAccess(userID: owner, isTester: true)
        XCTAssertTrue(appState.isDevMode)
    }
}
