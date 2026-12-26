import Foundation

// MARK: - Shared persistence

enum SharedStoreError: LocalizedError {
    case unreadableState
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableState:
            return "A mentett állapot nem olvasható (sérült vagy félkész fájl)."
        case .writeFailed(let reason):
            return "Az állapot mentése nem sikerült: \(reason)"
        }
    }
}

/// Where the shift route points are stored. App Group is preferred, the local
/// Application Support fallback keeps routes working on builds without a
/// working App Group container, and `unavailable` only happens in tests or
/// when even the fallback directory cannot be resolved.
enum RouteStoreMode: Equatable {
    case appGroup
    case localFallback
    case unavailable

    var title: String {
        switch self {
        case .appGroup: return "App Group"
        case .localFallback: return "helyi fallback"
        case .unavailable: return "nem elérhető"
        }
    }
}

/// Result of loading one shift's route points. Unlike the lenient
/// `loadRoute(for:)`, this tells a missing route apart from a read/decode
/// failure so the detail view can show a retryable error state.
enum RouteLoadResult: Equatable {
    case loaded([TrackPoint])
    case missing
    case failure(String)
}

/// Stores the app state in the App Group container.
///
/// Shift metadata (`deliveryStat-state.json`) is kept apart from the route
/// points: each shift's track lives in `deliveryStat-routes/<shift-id>.json`
/// (#46, #47). The Live Activity buttons only read/write the small metadata
/// file, and the history list never has to decode route points; only the shift
/// detail view loads the route it displays.
///
/// The app and Live Activity actions write these files, so every access goes
/// through `NSFileCoordinator`. Every successful metadata write keeps the
/// previous decodable file as `…-state.json.bak`, and `loadResult()` tells the
/// app apart "nothing stored yet" from "stored data exists but is unreadable" -
/// the app must never replace a recoverable file with an empty state.
///
/// Older stores kept the points inline in the state file. They are migrated on
/// load: the points are written to the route directory and the metadata file is
/// rewritten without them.
enum SharedStore {
    /// Directory override for unit tests. `nil` uses the real App Group.
    static var overrideDirectory: URL?
    /// Base directory override for the local route fallback in unit tests.
    /// Routes live in `<overrideLocalDirectory>/deliveryStat-routes`.
    static var overrideLocalDirectory: URL?
    /// Forces the App Group container lookup to fail so tests can exercise the
    /// local fallback route store.
    static var forceLocalFallback = false
    /// Test hook: disables route files entirely, simulating an unavailable
    /// route store (the points then stay inline in memory/UserDefaults).
    static var disableRouteFilesForTesting = false

    private static let backupSuffix = ".bak"
    private static let routesDirectoryName = "deliveryStat-routes"
    private static let localFallbackFolderName = "DeliveryStat"

    /// True when the App Group container exists, false when only the
    /// per-process UserDefaults fallback is available (typical when a free
    /// provisioning profile lacks the App Group). The in-app diagnostics block
    /// reports this state.
    static var appGroupAvailable: Bool { groupContainerURL != nil }

    /// True when the state is written to the shared JSON file, false when only
    /// the per-process UserDefaults fallback is available.
    static var usesFileStore: Bool { stateFileURL != nil }

    static var groupContainerURL: URL? {
        if forceLocalFallback { return nil }
        if let overrideDirectory { return overrideDirectory }
        return FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedConfig.appGroupID
        )
    }

    private static var stateFileURL: URL? {
        groupContainerURL?.appendingPathComponent(SharedConfig.stateFileName)
    }

    private static var backupFileURL: URL? {
        stateFileURL?.appendingPathExtension(backupSuffix)
    }

    /// Base directory of the app-local route fallback: the app's own
    /// Application Support/DeliveryStat directory. Kept separate from the App
    /// Group container so the two file sets never mix.
    private static var localFallbackBaseURL: URL? {
        if let overrideLocalDirectory { return overrideLocalDirectory }
        return FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first?.appendingPathComponent(localFallbackFolderName, isDirectory: true)
    }

    /// Route files live in the App Group container when it is available and in
    /// the app-local Application Support fallback otherwise. The metadata stays
    /// in the existing (file or UserDefaults) store.
    private static var routesDirectoryURL: URL? {
        if disableRouteFilesForTesting { return nil }
        if let group = groupContainerURL {
            return group.appendingPathComponent(routesDirectoryName, isDirectory: true)
        }
        return localFallbackBaseURL?.appendingPathComponent(routesDirectoryName, isDirectory: true)
    }

    /// Which backend currently holds the route files.
    static var routeStoreMode: RouteStoreMode {
        guard routesDirectoryURL != nil else { return .unavailable }
        return groupContainerURL != nil ? .appGroup : .localFallback
    }

    /// Route files are used whenever either the App Group container or the
    /// app-local fallback directory is available. Without a route store the
    /// points have to stay inline in the metadata fallback.
    static var usesRouteFiles: Bool { routesDirectoryURL != nil }

    /// Number of primary route files currently stored (diagnostics).
    static func routeFileCount() -> Int {
        guard let directory = routesDirectoryURL,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: nil
              ) else {
            return 0
        }
        return files.filter { $0.pathExtension == "json" }.count
    }

    /// Path of a shift's route file. Exposed for tests and diagnostics.
    static func routeFileURL(for shiftID: UUID) -> URL? {
        routesDirectoryURL?.appendingPathComponent("\(shiftID.uuidString).json")
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: SharedConfig.appGroupID) ?? .standard
    }

    // MARK: Reading

    /// Full load: metadata plus every shift's route points. The app itself
    /// uses `loadMetadataResult()` and loads a route only when it is needed.
    /// `success(nil)` means nothing has been stored yet. `failure` means stored
    /// data exists but no copy could be decoded; callers must not overwrite it
    /// before offering a way out (see `preserveUnreadableStore()`).
    static func loadResult() -> Result<SharedState?, Error> {
        loadWithRetries {
            switch loadMetadataOnce() {
            case .success(let metadata):
                return .success(metadata.map { attachAllRoutes($0) })
            case .failure(let error):
                return .failure(error)
            }
        }
    }

    /// Metadata-only load used by the app and the Live Activity actions: the
    /// route points are not decoded at all (#46, #47).
    static func loadMetadataResult() -> Result<SharedState?, Error> {
        loadWithRetries { loadMetadataOnce() }
    }

    private static func loadWithRetries(
        _ loader: () -> Result<SharedState?, Error>
    ) -> Result<SharedState?, Error> {
        // A transient coordinator conflict, or a half-written file from another
        // process, usually clears up on a second attempt. Retrying here
        // keeps a single unlucky read from taking the whole session down with
        // it (#26). Only the failure path pays the delay.
        var result = loader()
        for _ in 0..<2 {
            guard case .failure = result else { break }
            Thread.sleep(forTimeInterval: 0.04)
            result = loader()
        }
        return result
    }

    private static func loadMetadataOnce() -> Result<SharedState?, Error> {
        var sawStoredData = false

        for url in [stateFileURL, backupFileURL].compactMap({ $0 }) {
            if fileExists(url) {
                sawStoredData = true
            }
            guard let data = readData(at: url) else { continue }
            if let state = decode(data) {
                let metadata = migrateInlineRoutesIfNeeded(state)
                updateChangeTokenMirror(for: metadata)
                return .success(metadata)
            }
        }

        if let data = defaults.data(forKey: SharedConfig.stateKey) {
            sawStoredData = true
            if let state = decode(data) {
                let metadata = migrateInlineRoutesIfNeeded(state)
                updateChangeTokenMirror(for: metadata)
                return .success(metadata)
            }
        }

        // The App Group container may have just become available (for example
        // after a provisioning profile that finally includes it). The store in
        // the group is empty then, while the previous data still sits in
        // `UserDefaults.standard` because that was the fallback until now.
        if let migrated = migrateStandardDefaultsIfNeeded() {
            let metadata = migrateInlineRoutesIfNeeded(migrated)
            updateChangeTokenMirror(for: metadata)
            return .success(metadata)
        }

        return sawStoredData ? .failure(SharedStoreError.unreadableState) : .success(nil)
    }

    /// Keeps the cheap `currentChangeToken()` source in sync with a state file
    /// that was copied to this device (for example restored from a backup).
    private static func updateChangeTokenMirror(for state: SharedState) {
        if defaults.integer(forKey: SharedConfig.changeTokenKey) != state.changeToken {
            defaults.set(state.changeToken, forKey: SharedConfig.changeTokenKey)
        }
    }

    /// Moves inline route points of an older state file into the route
    /// directory. Once every point is safely on disk the metadata file is
    /// rewritten without them, so the next launch is small too (#47).
    private static func migrateInlineRoutesIfNeeded(_ state: SharedState) -> SharedState {
        guard usesRouteFiles, containsInlineRoutePoints(state) else { return state }

        var metadata = state
        var allMoved = true

        if var active = metadata.activeShift, !active.points.isEmpty {
            if saveRoute(active.points, for: active.id) {
                active.points = []
                metadata.activeShift = active
            } else {
                allMoved = false
            }
        }

        for index in metadata.shifts.indices where !metadata.shifts[index].points.isEmpty {
            let shift = metadata.shifts[index]
            if saveRoute(shift.points, for: shift.id) {
                metadata.shifts[index].points = []
            } else {
                allMoved = false
            }
        }

        for index in metadata.quarantinedShifts.indices where !metadata.quarantinedShifts[index].points.isEmpty {
            let shift = metadata.quarantinedShifts[index]
            if saveRoute(shift.points, for: shift.id) {
                metadata.quarantinedShifts[index].points = []
            } else {
                allMoved = false
            }
        }

        if allMoved, let data = encodeMetadata(metadata) {
            if let url = stateFileURL {
                // Keep the old inline file as the rollback copy.
                try? writeCoordinated(data, to: url)
            }
            defaults.set(data, forKey: SharedConfig.stateKey)
            defaults.set(metadata.changeToken, forKey: SharedConfig.changeTokenKey)
        }

        return metadata
    }

    private static func containsInlineRoutePoints(_ state: SharedState) -> Bool {
        if state.activeShift?.points.isEmpty == false { return true }
        if state.shifts.contains(where: { !$0.points.isEmpty }) { return true }
        if state.quarantinedShifts.contains(where: { !$0.points.isEmpty }) { return true }
        return false
    }

    private static func attachAllRoutes(_ state: SharedState) -> SharedState {
        var full = state

        if var active = full.activeShift, active.points.isEmpty {
            let points = loadRoute(for: active.id)
            if !points.isEmpty {
                active.points = points
                full.activeShift = active
            }
        }

        for index in full.shifts.indices where full.shifts[index].points.isEmpty {
            let points = loadRoute(for: full.shifts[index].id)
            if !points.isEmpty {
                full.shifts[index].points = points
            }
        }

        for index in full.quarantinedShifts.indices where full.quarantinedShifts[index].points.isEmpty {
            let points = loadRoute(for: full.quarantinedShifts[index].id)
            if !points.isEmpty {
                full.quarantinedShifts[index].points = points
            }
        }

        return full
    }

    /// Copies the state that was written while the App Group was unavailable
    /// (`UserDefaults.standard`) into the shared container, once (#44).
    ///
    /// Only runs in the real app (`overrideDirectory == nil`), only when the
    /// group is usable and still empty, and never overwrites existing group
    /// data. The legacy copy is removed afterwards so it cannot come back.
    private static func migrateStandardDefaultsIfNeeded() -> SharedState? {
        guard overrideDirectory == nil,
              groupContainerURL != nil,
              stateFileURL.flatMap(fileExists) != true,
              defaults.data(forKey: SharedConfig.stateKey) == nil,
              let legacy = UserDefaults.standard.data(forKey: SharedConfig.stateKey),
              let state = decode(legacy) else {
            return nil
        }

        // Write the route files before the metadata so a crash between the two
        // cannot lose the route.
        let metadata = migrateInlineRoutesIfNeeded(state)
        if let data = encodeMetadata(metadata) {
            if let url = stateFileURL {
                try? writeCoordinated(data, to: url)
            }
            defaults.set(data, forKey: SharedConfig.stateKey)
            defaults.set(metadata.changeToken, forKey: SharedConfig.changeTokenKey)
        }

        UserDefaults.standard.removeObject(forKey: SharedConfig.stateKey)
        UserDefaults.standard.removeObject(forKey: SharedConfig.changeTokenKey)
        NSLog("[SharedStore] moved the local state from UserDefaults.standard into the App Group container")
        return metadata
    }

    /// Moves the unreadable copies out of the way so the app can keep saving
    /// instead of staying read-only for the rest of the session (#26).
    ///
    /// Nothing is destroyed: the files are renamed to `…corrupt-<timestamp>`
    /// and the UserDefaults mirror is kept under a `.corrupt-…` key, so a manual
    /// recovery is still possible.
    ///
    /// - Returns `false` when an unreadable file is still in place, which means
    ///   writing would destroy it.
    @discardableResult
    static func preserveUnreadableStore() -> Bool {
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let suffix = ".corrupt-\(stamp)"

        for url in [stateFileURL, backupFileURL].compactMap({ $0 }) where fileExists(url) {
            let target = url.appendingPathExtension(suffix)
            do {
                try moveCoordinated(from: url, to: target)
            } catch {
                NSLog("[SharedStore] could not set aside \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        if let data = defaults.data(forKey: SharedConfig.stateKey) {
            defaults.set(data, forKey: SharedConfig.stateKey + suffix)
            defaults.removeObject(forKey: SharedConfig.stateKey)
        }

        // Success means nothing unreadable is left where the next save writes.
        let remaining = [stateFileURL, backupFileURL].compactMap({ $0 }).filter(fileExists)
        return remaining.isEmpty
    }

    /// Lenient variant for callers that cannot do anything about a broken
    /// store beyond showing an empty state. Loads the full state including
    /// route points.
    static func load() -> SharedState {
        switch loadResult() {
        case .success(let state):
            return state ?? SharedState()
        case .failure(let error):
            NSLog("[SharedStore] state unreadable: \(error.localizedDescription)")
            return SharedState()
        }
    }

    /// Lenient metadata-only variant used by the Live Activity actions (#46).
    static func loadMetadata() -> SharedState {
        switch loadMetadataResult() {
        case .success(let state):
            return state ?? SharedState()
        case .failure(let error):
            NSLog("[SharedStore] state unreadable: \(error.localizedDescription)")
            return SharedState()
        }
    }

    // MARK: Reading and writing routes

    /// Loads one shift's route points with a result: missing files are told
    /// apart from read/decode failures. The primary file is tried first, then
    /// the `.bak` copy kept by the previous successful route write.
    static func loadRouteResult(for shiftID: UUID) -> RouteLoadResult {
        guard let primary = routeFileURL(for: shiftID) else {
            return .failure("Az útvonal-tároló nem érhető el.")
        }
        let candidates = [primary, primary.appendingPathExtension(backupSuffix)]

        var sawFile = false
        var lastError: String?

        for url in candidates where fileExists(url) {
            sawFile = true
            guard let data = readData(at: url) else {
                lastError = "Az útvonalfájl nem olvasható."
                continue
            }
            do {
                let points = try JSONDecoder().decode([TrackPoint].self, from: data)
                return .loaded(points)
            } catch {
                lastError = "Az útvonalfájl sérült."
            }
        }

        if sawFile {
            let message = lastError ?? "Az útvonal betöltése nem sikerült."
            NSLog("[SharedStore] route load failed for \(shiftID): \(message)")
            return .failure(message)
        }
        return .missing
    }

    /// Lenient variant for callers that only need the points: missing or
    /// unreadable files yield an empty route instead of failing the whole
    /// state. The detail view uses `loadRouteResult(for:)` for status states.
    static func loadRoute(for shiftID: UUID) -> [TrackPoint] {
        switch loadRouteResult(for: shiftID) {
        case .loaded(let points): return points
        case .missing, .failure: return []
        }
    }

    /// Whether a shift already has a route file (primary or backup).
    static func routeExists(for shiftID: UUID) -> Bool {
        guard let primary = routeFileURL(for: shiftID) else { return false }
        return fileExists(primary) || fileExists(primary.appendingPathExtension(backupSuffix))
    }

    /// Closed shift with its stored route attached for upload. Closed routes
    /// live in separate files (#47); hydration works in App Group and local
    /// fallback mode alike.
    static func shiftWithRouteLoaded(_ shift: Shift) -> Shift {
        guard shift.points.isEmpty else { return shift }
        let route = loadRoute(for: shift.id)
        return route.isEmpty ? shift : shift.withRoutePoints(route)
    }

    /// Pull-time route merge rule: a remote route is adopted only when the
    /// local route is missing/empty or the remote one has more points. An
    /// older pull can therefore never shorten a saved local route.
    static func shouldAdoptRemoteRoute(localPointCount: Int, remotePointCount: Int) -> Bool {
        guard remotePointCount > 0 else { return false }
        if localPointCount <= 0 { return true }
        return remotePointCount > localPointCount
    }

    /// Writes one shift's route points. Never removes existing route files.
    /// Returns false when the route store is unavailable or the write failed.
    @discardableResult
    static func saveRoute(_ points: [TrackPoint], for shiftID: UUID) -> Bool {
        guard !points.isEmpty else { return true }
        guard let url = routeFileURL(for: shiftID),
              let data = try? JSONEncoder().encode(points) else {
            return false
        }

        do {
            try writeRouteCoordinated(data, to: url)
            return true
        } catch {
            NSLog("[SharedStore] route write failed for \(shiftID): \(error.localizedDescription)")
            return false
        }
    }

    // MARK: Writing

    /// Writes the full state: metadata plus the route points of every shift
    /// that carries any in memory. Route files of deleted shifts are removed.
    /// Returns false when the file could not be written. UserDefaults is still
    /// updated as a fallback mirror.
    @discardableResult
    static func save(_ state: SharedState) -> Bool {
        var metadata = state

        if usesRouteFiles {
            for shift in allShifts(in: state) where !shift.points.isEmpty {
                guard saveRoute(shift.points, for: shift.id) else { return false }
            }
            removeOrphanRouteFiles(keeping: Set(allShiftIDs(in: state)))
            metadata = strippingRoutePoints(from: state)
        }

        guard let data = encodeMetadata(metadata) else {
            NSLog("[SharedStore] encoding failed")
            return false
        }

        return writeStateData(data, changeToken: metadata.changeToken)
    }

    /// Writes only the small metadata file. This is the path of the Live
    /// Activity buttons (#46): route files are left untouched unless the
    /// caller happens to carry inline route points (legacy migration safety).
    @discardableResult
    static func saveMetadata(_ state: SharedState) -> Bool {
        var metadata = state

        if usesRouteFiles {
            for shift in allShifts(in: state) where !shift.points.isEmpty {
                guard saveRoute(shift.points, for: shift.id) else { return false }
            }
            metadata = strippingRoutePoints(from: state)
        }

        guard let data = encodeMetadata(metadata) else {
            NSLog("[SharedStore] encoding failed")
            return false
        }

        return writeStateData(data, changeToken: metadata.changeToken)
    }

    private static func writeStateData(_ data: Data, changeToken: Int) -> Bool {
        var wroteFile = false
        if let url = stateFileURL {
            do {
                try writeCoordinated(data, to: url)
                wroteFile = true
            } catch {
                NSLog("[SharedStore] write failed: \(error.localizedDescription)")
            }
        }

        // Mirror into UserDefaults as a fallback for simulators or builds
        // where the App Group container is not available yet.
        defaults.set(data, forKey: SharedConfig.stateKey)
        defaults.set(changeToken, forKey: SharedConfig.changeTokenKey)

        return wroteFile || stateFileURL == nil
    }

    /// Cheap check used while the app is tracking in the background.
    static func currentChangeToken() -> Int {
        defaults.integer(forKey: SharedConfig.changeTokenKey)
    }

    static func clear() {
        for url in [stateFileURL, backupFileURL].compactMap({ $0 }) {
            try? FileManager.default.removeItem(at: url)
        }
        if let routesDirectoryURL {
            try? FileManager.default.removeItem(at: routesDirectoryURL)
        }
        defaults.removeObject(forKey: SharedConfig.stateKey)
        defaults.removeObject(forKey: SharedConfig.changeTokenKey)
        // A stale legacy copy in the standard defaults would otherwise be
        // migrated back into the (now empty) group store on the next launch.
        UserDefaults.standard.removeObject(forKey: SharedConfig.stateKey)
        UserDefaults.standard.removeObject(forKey: SharedConfig.changeTokenKey)
    }

    // MARK: Codec

    private static func decode(_ data: Data) -> SharedState? {
        try? JSONDecoder().decode(SharedState.self, from: data)
    }

    private static func encodeMetadata(_ state: SharedState) -> Data? {
        try? JSONEncoder().encode(state)
    }

    private static func allShifts(in state: SharedState) -> [Shift] {
        var shifts: [Shift] = []
        if let active = state.activeShift { shifts.append(active) }
        shifts.append(contentsOf: state.shifts)
        shifts.append(contentsOf: state.quarantinedShifts)
        return shifts
    }

    private static func allShiftIDs(in state: SharedState) -> [UUID] {
        allShifts(in: state).map(\.id)
    }

    private static func strippingRoutePoints(from state: SharedState) -> SharedState {
        var metadata = state
        if var active = metadata.activeShift {
            active.points = []
            metadata.activeShift = active
        }
        for index in metadata.shifts.indices {
            metadata.shifts[index].points = []
        }
        for index in metadata.quarantinedShifts.indices {
            metadata.quarantinedShifts[index].points = []
        }
        return metadata
    }

    private static func removeOrphanRouteFiles(keeping ids: Set<UUID>) {
        guard let directory = routesDirectoryURL,
              let files = try? FileManager.default.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: nil
              ) else {
            return
        }

        let jsonSuffix = ".json"
        let routeBackupSuffix = jsonSuffix + backupSuffix

        for file in files {
            let name = file.lastPathComponent
            let stem: String
            if name.hasSuffix(routeBackupSuffix) {
                stem = String(name.dropLast(routeBackupSuffix.count))
            } else if name.hasSuffix(jsonSuffix) {
                stem = String(name.dropLast(jsonSuffix.count))
            } else {
                continue
            }
            guard let id = UUID(uuidString: stem), !ids.contains(id) else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func fileExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: Coordinated file access

    private static func readData(at url: URL) -> Data? {
        var coordinatorError: NSError?
        var result: Data?

        NSFileCoordinator().coordinate(
            readingItemAt: url,
            options: [],
            error: &coordinatorError
        ) { coordinatedURL in
            result = try? Data(contentsOf: coordinatedURL)
        }

        if let coordinatorError {
            NSLog("[SharedStore] read coordination failed: \(coordinatorError.localizedDescription)")
        }
        return result
    }

    /// Renames a file under coordination (another process may be reading it).
    private static func moveCoordinated(from source: URL, to destination: URL) throws {
        var coordinatorError: NSError?
        var moveError: Error?

        NSFileCoordinator().coordinate(
            writingItemAt: source,
            options: .forMoving,
            error: &coordinatorError
        ) { coordinatedURL in
            do {
                try FileManager.default.moveItem(at: coordinatedURL, to: destination)
            } catch {
                moveError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let moveError { throw moveError }
    }

    private static func writeCoordinated(_ data: Data, to url: URL) throws {
        var coordinatorError: NSError?
        var writeError: Error?

        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forReplacing,
            error: &coordinatorError
        ) { coordinatedURL in
            do {
                try backUpExistingFile(at: coordinatedURL)
                try data.write(to: coordinatedURL, options: [.atomic])
            } catch {
                writeError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let writeError { throw writeError }
    }

    /// Keeps the last decodable state as a rollback copy. A corrupt file is not
    /// copied, so the backup always contains a state that can be restored.
    private static func backUpExistingFile(at url: URL) throws {
        guard let backupURL = backupFileURL,
              fileExists(url) else { return }

        let existing = try Data(contentsOf: url)
        guard decode(existing) != nil else { return }
        try? existing.write(to: backupURL, options: [.atomic])
    }

    private static func writeRouteCoordinated(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var coordinatorError: NSError?
        var writeError: Error?

        NSFileCoordinator().coordinate(
            writingItemAt: url,
            options: .forReplacing,
            error: &coordinatorError
        ) { coordinatedURL in
            do {
                try backUpExistingRoute(at: coordinatedURL)
                try data.write(to: coordinatedURL, options: [.atomic])
            } catch {
                writeError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let writeError { throw writeError }
    }

    private static func backUpExistingRoute(at url: URL) throws {
        let backupURL = url.appendingPathExtension(backupSuffix)
        guard fileExists(url) else { return }

        let existing = try Data(contentsOf: url)
        guard (try? JSONDecoder().decode([TrackPoint].self, from: existing)) != nil else { return }
        try? existing.write(to: backupURL, options: [.atomic])
    }
}
