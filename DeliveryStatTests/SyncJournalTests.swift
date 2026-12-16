import XCTest
@testable import DeliveryStat

final class SyncJournalTests: XCTestCase {
    func testDecodesAJournalWrittenBeforeTheAccountSwitchField() throws {
        let json = Data(#"{"dirtyShiftIDs":[]}"#.utf8)
        let journal = try JSONDecoder().decode(SyncJournal.self, from: json)

        XCTAssertTrue(journal.dirtyShiftIDs.isEmpty)
        XCTAssertNil(journal.lastUserID)
        XCTAssertTrue(journal.migratedUserIDs.isEmpty)
    }

    func testRoundTripKeepsTheAccountCursor() throws {
        let userID = UUID()
        let shiftID = UUID()

        var journal = SyncJournal()
        journal.lastUserID = userID
        journal.migratedUserIDs = [userID]
        journal.dirtyShiftIDs = [shiftID]
        journal.deletedShiftIDs = [shiftID: Date()]

        let data = try JSONEncoder().encode(journal)
        let decoded = try JSONDecoder().decode(SyncJournal.self, from: data)

        XCTAssertEqual(decoded.lastUserID, userID)
        XCTAssertEqual(decoded.migratedUserIDs, [userID])
        XCTAssertEqual(decoded.dirtyShiftIDs, [shiftID])
        XCTAssertEqual(Set(decoded.deletedShiftIDs.keys), Set(journal.deletedShiftIDs.keys))
    }

    // MARK: Account switch policy (#3)

    func testFirstAccountOnTheDeviceMigratesGuestData() {
        let account = UUID()

        XCTAssertEqual(
            AccountSwitchPolicy.decision(
                signedInUserID: account,
                previousUserID: nil,
                hasMigratedBefore: false
            ),
            .migrateGuestData
        )
    }

    func testSecondAccountOnTheDeviceQuarantinesLocalData() {
        let first = UUID()
        let second = UUID()

        XCTAssertEqual(
            AccountSwitchPolicy.decision(
                signedInUserID: second,
                previousUserID: first,
                hasMigratedBefore: true
            ),
            .quarantineLocalData
        )

        // Even without the migrated list (for example a cleared journal), a
        // different account must never re-run the guest migration.
        XCTAssertEqual(
            AccountSwitchPolicy.decision(
                signedInUserID: second,
                previousUserID: first,
                hasMigratedBefore: false
            ),
            .quarantineLocalData
        )
    }

    func testSameAccountSignInKeepsTheExistingQueue() {
        let account = UUID()

        XCTAssertEqual(
            AccountSwitchPolicy.decision(
                signedInUserID: account,
                previousUserID: account,
                hasMigratedBefore: true
            ),
            .reuseCurrentAccount
        )
    }

    func testJournalDecodesWithoutTheQuarantineField() throws {
        let json = Data(#"{"dirtyShiftIDs":[],"lastUserID":null}"#.utf8)
        let journal = try JSONDecoder().decode(SyncJournal.self, from: json)
        XCTAssertTrue(journal.localOnlyShiftIDs.isEmpty)
        XCTAssertTrue(journal.uploadedUpdatedAt.isEmpty)
        // A file written before the field existed must be migrated once.
        XCTAssertEqual(journal.schemaVersion, 0)
        XCTAssertNil(journal.localOwnerUserID)
    }

    // MARK: Migration (#41, #23)

    func testLegacyJournalMovesTheQuarantineAndSeedsTheStamps() {
        var journal = SyncJournal()
        journal.schemaVersion = 0
        journal.lastSyncedAt = Date().addingTimeInterval(-3600)

        let quarantined = UUID()
        let uploaded = UUID()
        journal.localOnlyShiftIDs = [quarantined]

        let stamps = [quarantined: Date(), uploaded: Date()]
        let (migrated, quarantineIDs) = JournalMigration.migrate(journal, localShiftStamps: stamps)

        XCTAssertEqual(quarantineIDs, Set([quarantined]))
        XCTAssertTrue(migrated.localOnlyShiftIDs.isEmpty)
        XCTAssertEqual(migrated.schemaVersion, SyncJournal.currentSchemaVersion)
        // The old version already uploaded these rows: nothing may become dirty.
        XCTAssertEqual(migrated.uploadedUpdatedAt, stamps)
        XCTAssertTrue(migrated.dirtyShiftIDs.isEmpty)
    }

    func testMigrationWithoutAnySyncHistoryDoesNotPretendRowsAreUploaded() {
        var journal = SyncJournal()
        journal.schemaVersion = 0
        journal.lastSyncedAt = nil

        let (migrated, quarantineIDs) = JournalMigration.migrate(
            journal,
            localShiftStamps: [UUID(): Date()]
        )

        XCTAssertTrue(quarantineIDs.isEmpty)
        XCTAssertTrue(migrated.uploadedUpdatedAt.isEmpty)
        XCTAssertEqual(migrated.schemaVersion, SyncJournal.currentSchemaVersion)
    }

    func testMigrationRunsOnlyOnce() {
        var journal = SyncJournal()
        journal.schemaVersion = SyncJournal.currentSchemaVersion
        journal.localOnlyShiftIDs = [UUID()]

        let (migrated, quarantineIDs) = JournalMigration.migrate(journal, localShiftStamps: [:])

        XCTAssertTrue(quarantineIDs.isEmpty)
        XCTAssertEqual(migrated.localOnlyShiftIDs, journal.localOnlyShiftIDs)
    }

    // MARK: Account switch plan (#43)

    func testSecondAccountQuarantinesEverythingVisible() {
        let accountB = UUID()
        let shiftA = UUID()

        let plan = AccountSwitchPlan.plan(
            enteringUserID: accountB,
            decision: .quarantineLocalData,
            localShiftIDs: [shiftA],
            quarantineOwners: [:]
        )

        XCTAssertEqual(plan.departingIDs, [shiftA])
        XCTAssertTrue(plan.restoringIDs.isEmpty)
        XCTAssertFalse(plan.isReturning)
    }

    func testReturningToTheOwnerHandsItsRowsBackAndQuarantinesTheOtherAccount() {
        let accountA = UUID()
        let accountB = UUID()
        let shiftA = UUID()
        let shiftB = UUID()

        // State after A -> B: A's shift is quarantined with A as its owner,
        // B's new shift is the only visible row.
        let plan = AccountSwitchPlan.plan(
            enteringUserID: accountA,
            decision: .quarantineLocalData,
            localShiftIDs: [shiftB],
            quarantineOwners: [shiftA: accountA]
        )

        XCTAssertEqual(plan.departingIDs, [shiftB], "B's shift must leave the visible list")
        XCTAssertEqual(plan.restoringIDs, [shiftA], "A's own shift comes back")
        XCTAssertTrue(plan.isReturning)
    }

    func testTwoOwnersInTheQuarantineStaySeparate() {
        let accountA = UUID()
        let accountB = UUID()
        let shiftA = UUID()
        let shiftB = UUID()

        let plan = AccountSwitchPlan.plan(
            enteringUserID: accountB,
            decision: .quarantineLocalData,
            localShiftIDs: [],
            quarantineOwners: [shiftA: accountA, shiftB: accountB]
        )

        XCTAssertEqual(plan.restoringIDs, [shiftB])
        XCTAssertTrue(plan.isReturning)
    }

    func testFirstAccountMigratesTheGuestRowsInsteadOfQuarantiningThem() {
        let accountA = UUID()
        let shift = UUID()

        let plan = AccountSwitchPlan.plan(
            enteringUserID: accountA,
            decision: .migrateGuestData,
            localShiftIDs: [shift],
            quarantineOwners: [:]
        )

        XCTAssertTrue(plan.departingIDs.isEmpty)
        XCTAssertTrue(plan.restoringIDs.isEmpty)
        XCTAssertFalse(plan.isReturning)
    }

    // MARK: Per-shift owners (#43)

    func testLegacySingleOwnerBecomesPerShiftOwner() {
        var journal = SyncJournal()
        journal.schemaVersion = 2
        let owner = UUID()
        let shift = UUID()
        journal.localOwnerUserID = owner

        let (migrated, _) = JournalMigration.migrate(
            journal,
            localShiftStamps: [:],
            quarantinedShiftIDs: [shift]
        )

        XCTAssertEqual(migrated.quarantineOwners, [shift: owner])
        XCTAssertNil(migrated.localOwnerUserID)
        XCTAssertEqual(migrated.schemaVersion, SyncJournal.currentSchemaVersion)
    }
}
