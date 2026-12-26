import Foundation
import Supabase

// MARK: - Sync coordinator

/// Read-only snapshot rendered in Settings -> Diagnostics.
struct SyncDiagnostics: Equatable {
    var appGroupAvailable = false
    var storeUsesFile = false
    var routeStoreMode: RouteStoreMode = .unavailable
    var routeFileCount = 0
    var lastUserID: UUID?
    var quarantineOwners: [UUID: UUID] = [:]
    var dirtyCount = 0
    var quarantinedCount = 0
    var uploadedCount = 0
    var lastPulledAt: Date?
    var lastSyncedAt: Date?
    var lastError: String?
}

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
    /// Snapshot shown in Settings -> Diagnostics (sync + App Group state).
    @Published private(set) var diagnostics = SyncDiagnostics()

    private let client: SupabaseClient?
    private weak var appState: AppState?
    private weak var accountStore: AccountStore?
    private var journal: SyncJournal
    private var isSyncing = false
    /// Set when a sync request arrives while a round is running, so the request
    /// is replayed instead of being silently dropped.
    private var pendingSync = false
    private var didBind = false
    /// Incremented on every session change. A round that started under another
    /// account compares its captured value after each await and stops, so an
    /// in-flight pull/push can never land in the next account's state (#43).
    private var sessionEpoch = 0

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

        refreshDiagnostics()
    }

    /// Manual "refresh diagnostics" hook for Settings (does not touch the network).
    func refreshDiagnosticsOnAppear() {
        refreshDiagnostics()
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
        persistJournal()
    }

    func markDeleted(_ id: UUID) {
        journal.dirtyShiftIDs.remove(id)
        journal.deletedShiftIDs[id] = Date()
        persistJournal()
    }

    func markAllDeleted(_ ids: Set<UUID>) {
        for id in ids {
            journal.dirtyShiftIDs.remove(id)
            journal.deletedShiftIDs[id] = Date()
        }
        persistJournal()
    }

    // MARK: Auth changes

    private func handleSessionChange(_ session: Session?) {
        // Any account change invalidates a round that is still in flight.
        sessionEpoch += 1

        guard let session else {
            status = .disabled
            progress = nil
            refreshDiagnostics()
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
            journal.localOwnerUserID = nil

            let plan = AccountSwitchPlan.plan(
                enteringUserID: userID,
                decision: decision,
                localShiftIDs: Set(appState?.state.shifts.map(\.id) ?? []),
                quarantineOwners: journal.quarantineOwners
            )

            // The rows that are visible right now belong to the account being
            // left behind: they leave the list and are remembered as its rows.
            // A running shift is closed first, so its route is quarantined too.
            // The guest migration keeps its rows: they are the ones uploaded.
            if decision != .migrateGuestData {
                let moved = appState?.quarantineAllLocalShifts() ?? []
                if let previousUserID {
                    for id in moved {
                        journal.quarantineOwners[id] = previousUserID
                    }
                }
            }

            // Hand back what belongs to the account being entered (A -> B -> A).
            // Reconcile then marks the returned rows dirty, so a local edit made
            // before the switch still reaches the cloud (#23, #43).
            if !plan.restoringIDs.isEmpty {
                let restored = appState?.restoreQuarantinedShifts(ids: plan.restoringIDs) ?? []
                for id in restored {
                    journal.quarantineOwners.removeValue(forKey: id)
                }
            }

            if plan.isReturning {
                decision = .reuseCurrentAccount
            }

            // Nothing from the previous account may be uploaded from here on.
            journal.dirtyShiftIDs = []
            persistJournal()
        }

        status = .idle
        refreshDiagnostics()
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

        let (migrated, quarantineIDs) = JournalMigration.migrate(
            journal,
            localShiftStamps: stamps,
            quarantinedShiftIDs: Set(appState.state.quarantinedShifts.map(\.id))
        )
        journal = migrated

        if !quarantineIDs.isEmpty {
            appState.quarantineShifts(ids: quarantineIDs)
        }

        persistJournal()
    }

    private func syncAfterSignIn(userID: UUID, decision: AccountSwitchPolicy.Decision) async {
        // Upload the device's local shifts only for the very first account
        // (guest -> account migration). A later account must not receive them.
        if decision == .migrateGuestData, !journal.migratedUserIDs.contains(userID) {
            journal.migratedUserIDs.insert(userID)
            markAllClosedShiftsDirty()
            persistJournal()
        }

        if decision != .quarantineLocalData {
            // Catches shifts a Live Activity action created or closed while the app was not
            // running: their stamp no longer matches what the cloud holds.
            reconcileLocalShifts()
        }

        await performSync(reason: .afterSignIn)
    }

    /// Marks closed shifts whose current stamp differs from the stamp the cloud
    /// already holds. This is what makes a Live Activity-recorded shift sync after a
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
            persistJournal()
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
        for id in ids {
            journal.quarantineOwners.removeValue(forKey: id)
        }
        journal.dirtyShiftIDs.subtract(ids)
        persistJournal()
    }

    /// Drops all local sync bookkeeping. Used after the account (and its cloud
    /// rows) is deleted, so the leftover journal cannot make the next account
    /// on this device look like a guest migration.
    func clearJournal() {
        journal = SyncJournal()
        SyncJournalStore.clear()
        lastSyncedAt = nil
        status = .disabled
        refreshDiagnostics()
    }

    // MARK: Journal + diagnostics

    /// Single exit point for journal writes: saves and keeps the Settings
    /// diagnostics snapshot in sync with it.
    private func persistJournal() {
        SyncJournalStore.save(journal)
        refreshDiagnostics()
    }

    /// Recomputes the diagnostics snapshot. Safe to call at any time.
    func refreshDiagnostics() {
        var errorText: String?
        if case .error(let message) = status {
            errorText = message
        }

        diagnostics = SyncDiagnostics(
            appGroupAvailable: SharedStore.appGroupAvailable,
            storeUsesFile: SharedStore.usesFileStore,
            routeStoreMode: SharedStore.routeStoreMode,
            routeFileCount: SharedStore.routeFileCount(),
            lastUserID: journal.lastUserID,
            quarantineOwners: journal.quarantineOwners,
            dirtyCount: journal.dirtyShiftIDs.count,
            quarantinedCount: appState?.state.quarantinedShifts.count ?? 0,
            uploadedCount: journal.uploadedUpdatedAt.count,
            lastPulledAt: journal.lastPulledAt,
            lastSyncedAt: journal.lastSyncedAt,
            lastError: errorText
        )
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
        let epoch = sessionEpoch

        do {
            // Refreshes the access token when needed; a stale/expired local
            // session must not reach PostgREST.
            let session = try await client.auth.session
            // The account may have changed while the token was refreshed: the
            // round belongs to the old session and must not touch the new one.
            guard epoch == sessionEpoch else { return }
            let userID = session.user.id

            // Tombstones first so a remote pull cannot resurrect a local delete.
            try await pushDeletions(userID: userID, client: client)
            guard epoch == sessionEpoch else { return }

            // Pull before pushing dirty rows, so a newer remote version wins the
            // comparison instead of being overwritten by an older local one.
            try await pullRemoteShifts(userID: userID, client: client, epoch: epoch)
            guard epoch == sessionEpoch else { return }

            try await pushDirtyShifts(userID: userID, client: client, appState: appState, epoch: epoch)
            guard epoch == sessionEpoch else { return }

            // Device clock on purpose: this is a UI cursor and a local
            // bookkeeping value, never compared against server timestamps.
            journal.lastSyncedAt = Date()
            persistJournal()
            lastSyncedAt = journal.lastSyncedAt

            if accountStore.isSignedIn {
                status = .synced(journal.lastSyncedAt ?? Date())
            } else {
                status = .disabled
            }
        } catch {
            guard epoch == sessionEpoch else { return }
            persistJournal()
            status = .error(AccountStore.message(for: error))
        }

        refreshDiagnostics()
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
            persistJournal()
        }
    }

    private func pushDirtyShifts(
        userID: UUID,
        client: SupabaseClient,
        appState: AppState,
        epoch: Int
    ) async throws {
        // A round for a session that is no longer the journal's account must
        // not clear or push anything.
        guard journal.lastUserID == userID else { return }

        let dirty = journal.dirtyShiftIDs
        guard !dirty.isEmpty else { return }

        // Quarantined rows belong to other accounts. They are normally not in
        // `state.shifts` at all; the explicit checks also cover a state restored
        // by a racing pull (#43).
        let quarantinedIDs = Set(appState.state.quarantinedShifts.map(\.id))
        let shifts = appState.state.shifts.filter { shift in
            dirty.contains(shift.id)
                && shift.endDate != nil
                && !quarantinedIDs.contains(shift.id)
                && journal.quarantineOwners[shift.id] == nil
        }

        // Remove IDs that no longer exist locally (for example a reset).
        for id in dirty where !shifts.contains(where: { $0.id == id }) {
            journal.dirtyShiftIDs.remove(id)
        }

        guard !shifts.isEmpty else {
            persistJournal()
            return
        }

        for (index, shift) in shifts.enumerated() {
            guard epoch == sessionEpoch else { return }

            // Closed routes live in separate files (#47); hydrate the shift
            // only when it is actually uploaded. Works from the App Group and
            // the local fallback route store alike.
            let uploadShift = SharedStore.shiftWithRouteLoaded(shift)

            let row = RemoteShift(shift: uploadShift, userID: userID)
            do {
                try await client
                    .from("shifts")
                    .upsert(row, onConflict: "id")
                    .execute()
            } catch {
                if Self.isRowLevelSecurityDenied(error) {
                    // The row id already exists in the cloud under another
                    // account: Postgres rejects the upsert's UPDATE branch with
                    // 42501. This copy can never be uploaded by this account, so
                    // quarantine it and keep the rest of the queue moving (#43).
                    NSLog("[SyncCoordinator] push denied by RLS for shift \(shift.id), quarantining it")
                    appState.quarantineShifts(ids: [shift.id])
                    journal.quarantineOwners.removeValue(forKey: shift.id)
                    journal.dirtyShiftIDs.remove(shift.id)
                    journal.uploadedUpdatedAt.removeValue(forKey: shift.id)
                    persistJournal()
                    continue
                }
                throw error
            }

            guard epoch == sessionEpoch else { return }

            journal.dirtyShiftIDs.remove(shift.id)
            // Remember the local `updatedAt` value the cloud now holds. The
            // merge compares this exact value with the local stamp, so the two
            // clocks never end up in the same comparison.
            journal.uploadedUpdatedAt[shift.id] = shift.syncTimestamp
            persistJournal()
            progress = Double(index + 1) / Double(shifts.count)
        }
    }

    /// PostgREST surfaces Postgres errors as text; 42501 is
    /// `insufficient_privilege`, and an RLS denial names the policy.
    private static func isRowLevelSecurityDenied(_ error: Error) -> Bool {
        let text = "\(String(describing: error)) \(error.localizedDescription)".lowercased()
        return text.contains("42501") || text.contains("row-level security")
    }

    private func pullRemoteShifts(userID: UUID, client: SupabaseClient, epoch: Int) async throws {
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

        // A pull that returns after an account switch belongs to the old
        // session: merging it would put the previous account's rows back into
        // the visible list (#43).
        guard epoch == sessionEpoch else { return }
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
            for id in healedIDs {
                journal.quarantineOwners.removeValue(forKey: id)
            }
            persistJournal()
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
                } else if !incoming.points.isEmpty {
                    // Keep the newer local metadata, but carry the remote
                    // route to the apply step. It is written to the route
                    // store only when the local route is missing or shorter;
                    // the route points themselves never enter `state.shifts`.
                    byID[row.id] = existing.withRoutePoints(incoming.points)
                }
            } else {
                byID[row.id] = incoming
                journal.uploadedUpdatedAt[row.id] = incoming.syncTimestamp
            }
        }

        let merged = byID.values.sorted { $0.startDate > $1.startDate }
        appState.applySyncedShifts(merged, deletedIDs: deletedIDs)

        journal.lastPulledAt = newest ?? Date()
        persistJournal()
    }
}
