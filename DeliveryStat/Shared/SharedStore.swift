import Foundation
import WidgetKit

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

/// Stores the whole app state in the App Group so the app and the widget
/// extension always see the same shifts, orders and settings.
///
/// Two processes write this file, so every access goes through
/// `NSFileCoordinator`. Every successful write keeps the previous decodable
/// file as `…-state.json.bak`, and `loadResult()` tells the app apart
/// "nothing stored yet" from "stored data exists but is unreadable" - the app
/// must never replace a recoverable file with an empty state.
enum SharedStore {
    /// Directory override for unit tests. `nil` uses the real App Group.
    static var overrideDirectory: URL?

    private static let backupSuffix = ".bak"

    /// True when the App Group container exists. The widget is a separate
    /// process and can only read the shared state through this container, so
    /// `false` means the app works but the widget cannot show any data
    /// (typical when a free provisioning profile lacks the App Group).
    static var appGroupAvailable: Bool { groupContainerURL != nil }

    /// True when the state is written to the shared JSON file, false when only
    /// the per-process UserDefaults fallback is available.
    static var usesFileStore: Bool { stateFileURL != nil }

    static var groupContainerURL: URL? {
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

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: SharedConfig.appGroupID) ?? .standard
    }

    // MARK: Reading

    /// `success(nil)` means nothing has been stored yet. `failure` means stored
    /// data exists but no copy could be decoded; callers must not overwrite it
    /// before offering a way out (see `preserveUnreadableStore()`).
    static func loadResult() -> Result<SharedState?, Error> {
        // A transient coordinator conflict, or a half-written file from the
        // widget process, usually clears up on a second attempt. Retrying here
        // keeps a single unlucky read from taking the whole session down with
        // it (#26). Only the failure path pays the delay.
        var result = loadResultOnce()
        for _ in 0..<2 {
            guard case .failure = result else { break }
            Thread.sleep(forTimeInterval: 0.04)
            result = loadResultOnce()
        }
        return result
    }

    private static func loadResultOnce() -> Result<SharedState?, Error> {
        var sawStoredData = false

        for url in [stateFileURL, backupFileURL].compactMap({ $0 }) {
            if fileExists(url) {
                sawStoredData = true
            }
            guard let data = readData(at: url) else { continue }
            if let state = decode(data) {
                return .success(state)
            }
        }

        if let data = defaults.data(forKey: SharedConfig.stateKey) {
            sawStoredData = true
            if let state = decode(data) {
                return .success(state)
            }
        }

        // The App Group container may have just become available (for example
        // after a provisioning profile that finally includes it). The store in
        // the group is empty then, while the previous data still sits in
        // `UserDefaults.standard` because that was the fallback until now.
        if let migrated = migrateStandardDefaultsIfNeeded() {
            return .success(migrated)
        }

        return sawStoredData ? .failure(SharedStoreError.unreadableState) : .success(nil)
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

        if let data = encode(state) {
            if let url = stateFileURL {
                try? writeCoordinated(data, to: url)
            }
            defaults.set(data, forKey: SharedConfig.stateKey)
            defaults.set(state.changeToken, forKey: SharedConfig.changeTokenKey)
        }

        UserDefaults.standard.removeObject(forKey: SharedConfig.stateKey)
        UserDefaults.standard.removeObject(forKey: SharedConfig.changeTokenKey)
        NSLog("[SharedStore] moved the local state from UserDefaults.standard into the App Group container")
        return state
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

    /// Lenient variant for the widget, which cannot do anything about a broken
    /// store beyond showing an empty state.
    static func load() -> SharedState {
        switch loadResult() {
        case .success(let state):
            return state ?? SharedState()
        case .failure(let error):
            NSLog("[SharedStore] state unreadable: \(error.localizedDescription)")
            return SharedState()
        }
    }

    // MARK: Writing

    /// Returns false when the file could not be written. UserDefaults is still
    /// updated as a fallback mirror.
    @discardableResult
    static func save(_ state: SharedState, reloadWidgets: Bool = true) -> Bool {
        guard let data = encode(state) else {
            NSLog("[SharedStore] encoding failed")
            return false
        }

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
        defaults.set(state.changeToken, forKey: SharedConfig.changeTokenKey)

        if reloadWidgets {
            WidgetCenter.shared.reloadAllTimelines()
        }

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
        defaults.removeObject(forKey: SharedConfig.stateKey)
        defaults.removeObject(forKey: SharedConfig.changeTokenKey)
        // A stale legacy copy in the standard defaults would otherwise be
        // migrated back into the (now empty) group store on the next launch.
        UserDefaults.standard.removeObject(forKey: SharedConfig.stateKey)
        UserDefaults.standard.removeObject(forKey: SharedConfig.changeTokenKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Codec

    private static func decode(_ data: Data) -> SharedState? {
        try? JSONDecoder().decode(SharedState.self, from: data)
    }

    private static func encode(_ state: SharedState) -> Data? {
        try? JSONEncoder().encode(state)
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

    /// Renames a file under coordination (the widget may be reading it).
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
}
