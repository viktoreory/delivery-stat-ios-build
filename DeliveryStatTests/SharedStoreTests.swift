import XCTest
@testable import DeliveryStat

final class SharedStoreTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults {
        UserDefaults(suiteName: SharedConfig.appGroupID) ?? .standard
    }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DeliveryStatTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        SharedStore.overrideDirectory = directory
        defaults.removeObject(forKey: SharedConfig.stateKey)
        defaults.removeObject(forKey: SharedConfig.changeTokenKey)
    }

    override func tearDownWithError() throws {
        SharedStore.overrideDirectory = nil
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
    private func withDevModeAppState(_ body: (AppState) async throws -> Void) async throws {
        let previousDevMode = UserDefaults.standard.bool(forKey: DevControl.enabledDefaultsKey)
        UserDefaults.standard.set(true, forKey: DevControl.enabledDefaultsKey)
        defer {
            if previousDevMode {
                UserDefaults.standard.set(true, forKey: DevControl.enabledDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: DevControl.enabledDefaultsKey)
            }
        }

        try await body(AppState())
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
        let previousDevMode = UserDefaults.standard.bool(forKey: DevControl.enabledDefaultsKey)
        UserDefaults.standard.set(true, forKey: DevControl.enabledDefaultsKey)
        defer {
            if previousDevMode {
                UserDefaults.standard.set(true, forKey: DevControl.enabledDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: DevControl.enabledDefaultsKey)
            }
        }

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
}
