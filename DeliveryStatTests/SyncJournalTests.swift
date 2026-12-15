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
    }
}
