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
    static let currentSchemaVersion = 3

    var schemaVersion: Int = SyncJournal.currentSchemaVersion
    var dirtyShiftIDs: Set<UUID> = []
    var deletedShiftIDs: [UUID: Date] = [:]
    var lastPulledAt: Date?
    var lastSyncedAt: Date?
    var migratedUserIDs: Set<UUID> = []
    var lastUserID: UUID?
    /// Legacy (schema < 3) single-owner quarantine marker. `JournalMigration`
    /// turns it into `quarantineOwners`; nothing reads it at runtime anymore.
    var localOwnerUserID: UUID?
    /// Owner account of every quarantined shift (shift id -> account id).
    ///
    /// One account id is not enough: after A -> B -> A -> B the quarantine can
    /// hold rows of more than one account, and each of them may only be handed
    /// back to its own owner (#43).
    var quarantineOwners: [UUID: UUID] = [:]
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
        case quarantineOwners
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
        quarantineOwners = try container.decodeIfPresent([UUID: UUID].self, forKey: .quarantineOwners) ?? [:]
        uploadedUpdatedAt = try container.decodeIfPresent([UUID: Date].self, forKey: .uploadedUpdatedAt) ?? [:]
        localOnlyShiftIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .localOnlyShiftIDs) ?? []
    }
}

// MARK: - Account switch plan

/// Pure decision for one account change: which quarantined rows belong to the
/// account being entered, and whether the local rows have to leave the visible
/// list first (#43).
enum AccountSwitchPlan {
    struct Result: Equatable {
        /// Local shifts that move into the quarantine (they belong to the
        /// account being left behind). Empty for the guest migration.
        var departingIDs: Set<UUID>
        /// Quarantined ids owned by the account being entered.
        var restoringIDs: Set<UUID>

        /// Rows came back, so they must be reconciled and uploaded as the new
        /// account instead of being treated as foreign data.
        var isReturning: Bool { !restoringIDs.isEmpty }
    }

    static func plan(
        enteringUserID: UUID,
        decision: AccountSwitchPolicy.Decision,
        localShiftIDs: Set<UUID>,
        quarantineOwners: [UUID: UUID]
    ) -> Result {
        // The very first account inherits the guest rows: they are migrated, not
        // quarantined.
        if decision == .migrateGuestData {
            return Result(departingIDs: [], restoringIDs: [])
        }

        // Everything currently visible belongs to the account being left behind.
        // The rows of the entering account come back from the quarantine.
        let restoring = Set(
            quarantineOwners
                .filter { $0.value == enteringUserID }
                .map(\.key)
        )

        return Result(departingIDs: localShiftIDs, restoringIDs: restoring)
    }
}

// MARK: - Migration

/// One-time upgrade of the sync journal (#41, #23, #43).
enum JournalMigration {
    /// Upgrades `journal` to the current schema.
    ///
    /// - Returns the upgraded journal and the ids of the local shifts that must
    ///   be moved into the quarantine (`SharedState.quarantinedShifts`).
    ///
    /// Three things happen exactly once:
    /// 1. The legacy `localOnlyShiftIDs` set (schema < 2) is handed over to the
    ///    shared state, so there is a single source of truth for the quarantine.
    /// 2. A journal that has synced before but has no per-row stamps (the field
    ///    did not exist yet) treats every local closed shift as already
    ///    uploaded. Otherwise the first sync after the update would re-upload
    ///    the whole history (#41), one request per shift.
    /// 3. The single `localOwnerUserID` (schema < 3) becomes a per-shift owner
    ///    map, so a quarantine holding rows of two accounts can be handed back
    ///    correctly (#43).
    static func migrate(
        _ journal: SyncJournal,
        localShiftStamps: [UUID: Date],
        quarantinedShiftIDs: Set<UUID> = []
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

        if migrated.quarantineOwners.isEmpty, let owner = migrated.localOwnerUserID {
            for id in quarantinedShiftIDs {
                migrated.quarantineOwners[id] = owner
            }
        }
        migrated.localOwnerUserID = nil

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
