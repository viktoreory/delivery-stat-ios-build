import Foundation

// MARK: - Sync journal

/// Durable bookkeeping for the local <-> cloud sync.
///
/// Stored in `UserDefaults` (standard). `lastUserID` is an extra,
/// backward-compatible field used to reset the pull cursor when a different
/// account signs in on the same device.
struct SyncJournal: Codable {
    /// Bump when the meaning of a field changes. Files written before the field
    /// existed decode as 0 and are upgraded once by `JournalMigration`.
    static let currentSchemaVersion = 2

    var schemaVersion: Int = SyncJournal.currentSchemaVersion
    var dirtyShiftIDs: Set<UUID> = []
    var deletedShiftIDs: [UUID: Date] = [:]
    var lastPulledAt: Date?
    var lastSyncedAt: Date?
    var migratedUserIDs: Set<UUID> = []
    var lastUserID: UUID?
    /// The account that owned the rows moved into the shared state's quarantine.
    /// Signing back into this account hands them over again; without it an
    /// A -> B -> A switch would keep A's own shifts locked in quarantine.
    var localOwnerUserID: UUID?
    /// Legacy (schema < 2) quarantine set. Only read by `JournalMigration`,
    /// which moves the ids into `SharedState.quarantinedShifts`.
    var localOnlyShiftIDs: Set<UUID> = []
    /// The local `updatedAt` stamp the cloud already holds for each shift.
    /// Compared with the local stamp by the merge, so a server clock that runs
    /// ahead or behind cannot pick the wrong winner.
    var uploadedUpdatedAt: [UUID: Date] = [:]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case dirtyShiftIDs
        case deletedShiftIDs
        case lastPulledAt
        case lastSyncedAt
        case migratedUserIDs
        case lastUserID
        case localOwnerUserID
        case uploadedUpdatedAt
        case localOnlyShiftIDs
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 0
        dirtyShiftIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .dirtyShiftIDs) ?? []
        deletedShiftIDs = try container.decodeIfPresent([UUID: Date].self, forKey: .deletedShiftIDs) ?? [:]
        lastPulledAt = try container.decodeIfPresent(Date.self, forKey: .lastPulledAt)
        lastSyncedAt = try container.decodeIfPresent(Date.self, forKey: .lastSyncedAt)
        migratedUserIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .migratedUserIDs) ?? []
        lastUserID = try container.decodeIfPresent(UUID.self, forKey: .lastUserID)
        localOwnerUserID = try container.decodeIfPresent(UUID.self, forKey: .localOwnerUserID)
        uploadedUpdatedAt = try container.decodeIfPresent([UUID: Date].self, forKey: .uploadedUpdatedAt) ?? [:]
        localOnlyShiftIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .localOnlyShiftIDs) ?? []
    }
}

// MARK: - Migration

/// One-time upgrade of the sync journal (#41, #23).
enum JournalMigration {
    /// Upgrades `journal` to the current schema.
    ///
    /// - Returns the upgraded journal and the ids of the local shifts that must
    ///   be moved into the quarantine (`SharedState.quarantinedShifts`).
    ///
    /// Two things happen exactly once:
    /// 1. The legacy `localOnlyShiftIDs` set (schema < 2) is handed over to the
    ///    shared state, so there is a single source of truth for the quarantine.
    /// 2. A journal that has synced before but has no per-row stamps (the field
    ///    did not exist yet) treats every local closed shift as already
    ///    uploaded. Otherwise the first sync after the update would re-upload
    ///    the whole history (#41), one request per shift.
    static func migrate(
        _ journal: SyncJournal,
        localShiftStamps: [UUID: Date]
    ) -> (journal: SyncJournal, quarantineIDs: Set<UUID>) {
        guard journal.schemaVersion < SyncJournal.currentSchemaVersion else {
            return (journal, [])
        }

        var migrated = journal
        let quarantineIDs = migrated.localOnlyShiftIDs
        migrated.localOnlyShiftIDs = []

        if migrated.lastSyncedAt != nil, migrated.uploadedUpdatedAt.isEmpty {
            migrated.uploadedUpdatedAt = localShiftStamps
        }

        migrated.schemaVersion = SyncJournal.currentSchemaVersion
        return (migrated, quarantineIDs)
    }
}

enum SyncJournalStore {
    private static let storageKey = "deliveryStat.syncJournal.v1"

    static func load() -> SyncJournal {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let journal = try? JSONDecoder().decode(SyncJournal.self, from: data) else {
            return SyncJournal()
        }
        return journal
    }

    static func save(_ journal: SyncJournal) {
        guard let data = try? JSONEncoder().encode(journal) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }
}
