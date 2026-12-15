import Foundation

// MARK: - Sync journal

/// Durable bookkeeping for the local <-> cloud sync.
///
/// Stored in `UserDefaults` (standard). `lastUserID` is an extra,
/// backward-compatible field used to reset the pull cursor when a different
/// account signs in on the same device.
struct SyncJournal: Codable {
    var dirtyShiftIDs: Set<UUID> = []
    var deletedShiftIDs: [UUID: Date] = [:]
    var lastPulledAt: Date?
    var lastSyncedAt: Date?
    var migratedUserIDs: Set<UUID> = []
    var lastUserID: UUID?
    /// Shifts left behind by a previous account: kept on the device but never
    /// uploaded to the current account.
    var localOnlyShiftIDs: Set<UUID> = [:]
    /// The local `updatedAt` stamp the cloud already holds for each shift.
    /// Compared with the local stamp by the merge, so a server clock that runs
    /// ahead or behind cannot pick the wrong winner.
    var uploadedUpdatedAt: [UUID: Date] = [:]

    private enum CodingKeys: String, CodingKey {
        case dirtyShiftIDs
        case deletedShiftIDs
        case lastPulledAt
        case lastSyncedAt
        case migratedUserIDs
        case lastUserID
        case uploadedUpdatedAt
        case localOnlyShiftIDs
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dirtyShiftIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .dirtyShiftIDs) ?? []
        deletedShiftIDs = try container.decodeIfPresent([UUID: Date].self, forKey: .deletedShiftIDs) ?? [:]
        lastPulledAt = try container.decodeIfPresent(Date.self, forKey: .lastPulledAt)
        lastSyncedAt = try container.decodeIfPresent(Date.self, forKey: .lastSyncedAt)
        migratedUserIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .migratedUserIDs) ?? []
        lastUserID = try container.decodeIfPresent(UUID.self, forKey: .lastUserID)
        uploadedUpdatedAt = try container.decodeIfPresent([UUID: Date].self, forKey: .uploadedUpdatedAt) ?? [:]
        localOnlyShiftIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .localOnlyShiftIDs) ?? [:]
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
