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

        XCTAssertTrue(SharedStore.save(state, reloadWidgets: false))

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
        XCTAssertTrue(SharedStore.save(first, reloadWidgets: false))

        // The second save keeps the first as the rollback copy.
        var second = SharedState()
        second.changeToken = 2
        XCTAssertTrue(SharedStore.save(second, reloadWidgets: false))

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
        XCTAssertTrue(SharedStore.save(SharedState(), reloadWidgets: false))

        switch SharedStore.loadResult() {
        case .success(let reloaded):
            XCTAssertNotNil(reloaded)
        case .failure(let error):
            XCTFail("the fresh store must load, got \(error)")
        }
    }

    // MARK: Undo persists over the stale store copy (#45)

    @MainActor
    private func withDevModeAppState(_ body: (AppState) throws -> Void) throws {
        let previousDevMode = UserDefaults.standard.bool(forKey: DevControl.enabledDefaultsKey)
        UserDefaults.standard.set(true, forKey: DevControl.enabledDefaultsKey)
        defer {
            if previousDevMode {
                UserDefaults.standard.set(true, forKey: DevControl.enabledDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: DevControl.enabledDefaultsKey)
            }
        }

        try body(AppState())
    }

    @MainActor
    func testUndoLastEventDoesNotComeBackAfterPersist() throws {
        try withDevModeAppState { appState in
            appState.startShift()
            appState.addOrder(.pickup)

            let eventID = try XCTUnwrap(appState.activeShift?.events.first?.id)
            XCTAssertEqual(appState.activeShift?.events.count, 1)

            appState.undoLastEvent()

            XCTAssertTrue(appState.activeShift?.events.isEmpty ?? false)
            let stored = SharedStore.load()
            XCTAssertTrue(stored.activeShift?.events.isEmpty ?? false)
            XCTAssertFalse(stored.activeShift?.events.contains { $0.id == eventID } ?? false)
        }
    }

    @MainActor
    func testUndoRemovesAnEventRecordedByTheWidget() throws {
        try withDevModeAppState { appState in
            appState.startShift()

            // The widget/Live Activity path: load the shared state, record an
            // event, save it. The app's memory has not seen this event yet.
            var stored = SharedStore.load()
            let event = try XCTUnwrap(ShiftEngine.addEvent(state: &stored, kind: .pickup, at: nil))
            XCTAssertTrue(SharedStore.save(stored, reloadWidgets: false))

            appState.undoLastEvent()

            XCTAssertTrue(appState.activeShift?.events.isEmpty ?? false)
            let afterUndo = SharedStore.load()
            XCTAssertTrue(afterUndo.activeShift?.events.isEmpty ?? false)
            XCTAssertFalse(afterUndo.activeShift?.events.contains { $0.id == event.id } ?? false)
        }
    }
}
