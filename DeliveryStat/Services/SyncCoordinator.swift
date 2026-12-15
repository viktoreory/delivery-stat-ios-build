import Foundation
import Supabase

// MARK: - Sync coordinator

/// Handles the local <-> Supabase shift sync.
///
/// Local-first: the UI never waits for the network. Closed shifts are pushed,
/// remote changes are pulled and merged with last-write-wins. The active shift
/// is never uploaded or overwritten.
@MainActor
final class SyncCoordinator: ObservableObject {
    enum Status: Equatable {
        case idle
        case syncing
        case synced(Date)
        case error(String)
        case disabled
    }

    enum SyncReason {
        case launch
        case foreground
        case manual
        case afterSignIn
    }

    @Published private(set) var status: Status = .disabled
    @Published private(set) var progress: Double?
    @Published private(set) var lastSyncedAt: Date?

    private let client: SupabaseClient?
    private weak var appState: AppState?
    private weak var accountStore: AccountStore?
    private var journal: SyncJournal
    private var isSyncing = false
    /// Set when a sync request arrives while a round is running, so the request
    /// is replayed instead of being silently dropped.
    private var pendingSync = false
    private var didBind = false

    init(client: SupabaseClient?) {
        self.client = client
        journal = SyncJournalStore.load()
        lastSyncedAt = journal.lastSyncedAt
    }

    var isConfigured: Bool { client != nil }

    // MARK: Wiring

    func bind(appState: AppState, accountStore: AccountStore) {
        self.appState = appState
        self.accountStore = accountStore

        guard !didBind else { return }
        didBind = true

        // One-time journal upgrade: hand the legacy quarantine over to the
        // shared state and seed the per-row stamps.
        migrateJournal(appState: appState)

        appState.syncShiftChanged = { [weak self] id in
            _ = Task { @MainActor [weak self] in
                guard let self else { return }
                self.markDirty(id)
                await self.sync(reason: .foreground)
            }
        }
        appState.syncShiftDeleted = { [weak self] id in
            _ = Task { @MainActor [weak self] in
                guard let self else { return }
                self.markDeleted(id)
                await self.sync(reason: .foreground)
            }
        }
        appState.syncShiftsReset = { [weak self] ids in
            _ = Task { @MainActor [weak self] in
                guard let self else { return }
                self.markAllDeleted(ids)
                await self.sync(reason: .foreground)
            }
        }

        accountStore.onSessionChanged = { [weak self] session in
            _ = Task { @MainActor [weak self] in
                self?.handleSessionChange(session)
            }
        }

        if accountStore.isSignedIn {
            handleSessionChange(accountStore.session)
        } else {
            status = .disabled
        }
    }

    // MARK: Public sync API

    func sync(reason: SyncReason) async {
        guard accountStore?.isSignedIn == true else {
            status = .disabled
            return
        }
        await performSync(reason: reason)
    }

    func markDirty(_ id: UUID) {
        journal.dirtyShiftIDs.insert(id)
        journal.deletedShiftIDs.removeValue(forKey: id)
        SyncJournalStore.save(journal)
    }

    func markDeleted(_ id: UUID) {
        journal.dirtyShiftIDs.remove(id)
        journal.deletedShiftIDs[id] = Date()
        SyncJournalStore.save(journal)
    }

    func markAllDeleted(_ ids: Set<UUID>) {
        for id in ids {
            journal.dirtyShiftIDs.remove(id)
            journal.deletedShiftIDs[id] = Date()
        }
        SyncJournalStore.save(journal)
    }

    // MARK: Auth changes

    private func handleSessionChange(_ session: Session?) {
        guard let session else {
            status = .disabled
            progress = nil
            return
        }

        let userID = session.user.id
        let previousUserID = journal.lastUserID
        var decision = AccountSwitchPolicy.decision(
            signedInUserID: userID,
            previousUserID: previousUserID,
            hasMigratedBefore: !journal.migratedUserIDs.isEmpty
        )

        if previousUserID != userID {
            // Reset the remote cursor and never replay the previous user's
            // tombstones against the new one.
            journal.lastUserID = userID
            journal.deletedShiftIDs = [:]
            journal.uploadedUpdatedAt = [:]
            journal.lastPulledAt = nil
            journal.lastSyncedAt = nil
            lastSyncedAt = nil

            if journal.localOwnerUserID == userID {
                // A -> B -> A: the quarantined rows belong to this account, so
                // hand them back. They are then reconciled against the cloud
                // like any other local shift, which is what makes a local edit
                // made before the switch reach the cloud instead of being lost.
                decision = .reuseCurrentAccount
                appState?.restoreQuarantinedShifts()
                journal.localOwnerUserID = nil
                journal.dirtyShiftIDs = []
            } else {
                switch decision {
                case .quarantineLocalData:
                    // The rows on this device belong to another account. Keep
                    // them local, but never upload them into this account: the
                    // dirty queue is dropped and the shifts leave the visible
                    // list.
                    appState?.quarantineAllLocalShifts()
                    journal.localOwnerUserID = previousUserID
                    journal.dirtyShiftIDs = []
                case .migrateGuestData, .reuseCurrentAccount:
                    journal.localOwnerUserID = nil
                }
            }

            SyncJournalStore.save(journal)
        }

        status = .idle
        Task { [weak self] in
            await self?.syncAfterSignIn(userID: userID, decision: decision)
        }
    }

    /// One-time upgrade of the journal. Runs once, right after binding.
    private func migrateJournal(appState: AppState) {
        let stamps = Dictionary(
            appState.state.shifts.map { ($0.id, $0.syncTimestamp) },
            uniquingKeysWith: { _, newest in newest }
        )

        let (migrated, quarantineIDs) = JournalMigration.migrate(journal, localShiftStamps: stamps)
        journal = migrated

        if !quarantineIDs.isEmpty {
            appState.quarantineShifts(ids: quarantineIDs)
        }

        SyncJournalStore.save(journal)
    }

    private func syncAfterSignIn(userID: UUID, decision: AccountSwitchPolicy.Decision) async {
        // Upload the device's local shifts only for the very first account
        // (guest -> account migration). A later account must not receive them.
        if decision == .migrateGuestData, !journal.migratedUserIDs.contains(userID) {
            journal.migratedUserIDs.insert(userID)
            markAllClosedShiftsDirty()
            SyncJournalStore.save(journal)
        }

        if decision != .quarantineLocalData {
            // Catches shifts the widget created or closed while the app was not
            // running: their stamp no longer matches what the cloud holds.
            reconcileLocalShifts()
        }

        await performSync(reason: .afterSignIn)
    }

    /// Marks closed shifts whose current stamp differs from the stamp the cloud
    /// already holds. This is what makes a widget-recorded shift sync after a
    /// cold start; no clock comparison is involved.
    func reconcileLocalShifts() {
        guard let appState else { return }

        var changed = false
        for shift in appState.state.shifts {
            if journal.uploadedUpdatedAt[shift.id] != shift.syncTimestamp {
                journal.dirtyShiftIDs.insert(shift.id)
                changed = true
            }
        }

        if changed {
            SyncJournalStore.save(journal)
        }
    }

    private func markAllClosedShiftsDirty() {
        guard let appState else { return }
        for shift in appState.state.shifts {
            journal.dirtyShiftIDs.insert(shift.id)
        }
    }

    // MARK: Quarantined local data

    /// Deletes the shifts left behind by a previous account. They were never
    /// uploaded to the current account, so no tombstones are needed.
    func discardQuarantinedShifts() {
        guard let appState else { return }
        let ids = Set(appState.state.quarantinedShifts.map(\.id))
        guard !ids.isEmpty else { return }

        appState.discardLocalShifts(ids: ids)
        journal.localOwnerUserID = nil
        journal.dirtyShiftIDs.subtract(ids)
        SyncJournalStore.save(journal)
    }

    /// Drops all local sync bookkeeping. Used after the account (and its cloud
    /// rows) is deleted, so the leftover journal cannot make the next account
    /// on this device look like a guest migration.
    func clearJournal() {
        journal = SyncJournal()
        SyncJournalStore.clear()
        lastSyncedAt = nil
        status = .disabled
    }

    // MARK: Sync pipeline

    private func performSync(reason: SyncReason) async {
        // A request that arrives while a round is running is not dropped: it is
        // replayed once the current round finishes.
        if isSyncing {
            pendingSync = true
            return
        }

        guard let client,
              let accountStore,
              let appState,
              accountStore.isSignedIn else {
            status = .disabled
            return
        }

        isSyncing = true
        status = .syncing
        progress = 0

        repeat {
            pendingSync = false
            await runSyncRound(client: client, accountStore: accountStore, appState: appState)
        } while pendingSync && accountStore.isSignedIn

        isSyncing = false
        progress = nil
    }

    private func runSyncRound(
        client: SupabaseClient,
        accountStore: AccountStore,
        appState: AppState
    ) async {
        do {
            // Refreshes the access token when needed; a stale/expired local
            // session must not reach PostgREST.
            let session = try await client.auth.session
            let userID = session.user.id

            // Tombstones first so a remote pull cannot resurrect a local delete.
            try await pushDeletions(userID: userID, client: client)

            // Pull before pushing dirty rows, so a newer remote version wins the
            // comparison instead of being overwritten by an older local one.
            try await pullRemoteShifts(userID: userID, client: client)
            try await pushDirtyShifts(userID: userID, client: client, appState: appState)

            // Device clock on purpose: this is a UI cursor and a local
            // bookkeeping value, never compared against server timestamps.
            journal.lastSyncedAt = Date()
            SyncJournalStore.save(journal)
            lastSyncedAt = journal.lastSyncedAt

            if accountStore.isSignedIn {
                status = .synced(journal.lastSyncedAt ?? Date())
            } else {
                status = .disabled
            }
        } catch {
            SyncJournalStore.save(journal)
            status = .error(AccountStore.message(for: error))
        }
    }

    private func pushDeletions(userID: UUID, client: SupabaseClient) async throws {
        let tombstones = journal.deletedShiftIDs
        guard !tombstones.isEmpty else { return }

        for (id, deletedAt) in tombstones {
            try await client
                .from("shifts")
                .update(RemoteShiftDeletion(deletedAt: deletedAt))
                .eq("id", value: id)
                .eq("user_id", value: userID)
                .execute()

            journal.deletedShiftIDs.removeValue(forKey: id)
            journal.uploadedUpdatedAt.removeValue(forKey: id)
            SyncJournalStore.save(journal)
        }
    }

    private func pushDirtyShifts(
        userID: UUID,
        client: SupabaseClient,
        appState: AppState
    ) async throws {
        let dirty = journal.dirtyShiftIDs
        guard !dirty.isEmpty else { return }

        // Quarantined shifts are not in `state.shifts`, so they can never be
        // selected here: the filter below is the only gate needed.
        let shifts = appState.state.shifts.filter {
            dirty.contains($0.id) && $0.endDate != nil
        }

        // Remove IDs that no longer exist locally (for example a reset).
        for id in dirty where !shifts.contains(where: { $0.id == id }) {
            journal.dirtyShiftIDs.remove(id)
        }

        guard !shifts.isEmpty else {
            SyncJournalStore.save(journal)
            return
        }

        for (index, shift) in shifts.enumerated() {
            let row = RemoteShift(shift: shift, userID: userID)
            try await client
                .from("shifts")
                .upsert(row, onConflict: "id")
                .execute()

            journal.dirtyShiftIDs.remove(shift.id)
            // Remember the local `updatedAt` value the cloud now holds. The
            // merge compares this exact value with the local stamp, so the two
            // clocks never end up in the same comparison.
            journal.uploadedUpdatedAt[shift.id] = shift.syncTimestamp
            SyncJournalStore.save(journal)
            progress = Double(index + 1) / Double(shifts.count)
        }
    }

    private func pullRemoteShifts(userID: UUID, client: SupabaseClient) async throws {
        let pageSize = 40
        var offset = 0
        var remoteRows: [RemoteShift] = []
        let since = journal.lastPulledAt?.addingTimeInterval(-5 * 60)

        while true {
            var query = client
                .from("shifts")
                .select()
                .eq("user_id", value: userID)

            if let since {
                query = query.gte("updated_at", value: since)
            }

            let page: [RemoteShift] = try await query
                .order("updated_at", ascending: true)
                .range(from: offset, to: offset + pageSize - 1)
                .execute()
                .value

            remoteRows.append(contentsOf: page)

            if page.count < pageSize {
                break
            }

            offset += pageSize
        }

        merge(remoteRows)
    }

    private func merge(_ remoteRows: [RemoteShift]) {
        guard let appState else { return }

        // The query is scoped to the signed-in user, so a remote row proves the
        // shift belongs to the current account: a quarantined local copy with
        // the same id is not foreign after all, hand it back before merging.
        let remoteIDs = Set(remoteRows.map(\.id))
        let healedIDs = Set(
            appState.state.quarantinedShifts
                .filter { remoteIDs.contains($0.id) && $0.endDate != nil }
                .map(\.id)
        )
        if !healedIDs.isEmpty {
            appState.restoreQuarantinedShifts(ids: healedIDs)
            if appState.state.quarantinedShifts.isEmpty {
                journal.localOwnerUserID = nil
                SyncJournalStore.save(journal)
            }
        }

        let activeID = appState.state.activeShift?.id
        var byID = Dictionary(
            appState.state.shifts.map { ($0.id, $0) },
            uniquingKeysWith: { _, newest in newest }
        )
        var deletedIDs = Set<UUID>()
        var newest = journal.lastPulledAt

        for row in remoteRows {
            let stamp = row.updatedAt ?? row.startedAt
            newest = max(newest ?? stamp, stamp)

            if row.deletedAt != nil {
                deletedIDs.insert(row.id)
                byID.removeValue(forKey: row.id)
                journal.dirtyShiftIDs.remove(row.id)
                continue
            }

            // Never merge the active shift.
            guard row.id != activeID else { continue }

            // A remote active shift should not exist, but ignore it if it does.
            guard row.endedAt != nil else { continue }

            let incoming = row.shift

            if let existing = byID[row.id] {
                // One clock: the local row is taken as unchanged when its stamp
                // equals the value the cloud already holds, so the remote row
                // wins. A local edit after the last sync keeps its own value.
                let takeRemote = ShiftMerge.shouldTakeRemote(
                    localUpdatedAt: existing.syncTimestamp,
                    uploadedUpdatedAt: journal.uploadedUpdatedAt[row.id],
                    remoteUpdatedAt: stamp
                )
                if takeRemote {
                    byID[row.id] = incoming
                    journal.uploadedUpdatedAt[row.id] = incoming.syncTimestamp
                }
            } else {
                byID[row.id] = incoming
                journal.uploadedUpdatedAt[row.id] = incoming.syncTimestamp
            }
        }

        let merged = byID.values.sorted { $0.startDate > $1.startDate }
        appState.applySyncedShifts(merged, deletedIDs: deletedIDs)

        journal.lastPulledAt = newest ?? Date()
        SyncJournalStore.save(journal)
    }
}
