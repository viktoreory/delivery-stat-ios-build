import XCTest
@testable import DeliveryStat

final class PayoutTests: XCTestCase {
    func testParsesPlainAndGroupedDigits() {
        XCTAssertEqual(Payout.parse("12345"), 12_345)
        XCTAssertEqual(Payout.parse("12 345 Ft"), 12_345)
        XCTAssertEqual(Payout.parse("1 234 567"), 1_234_567)
        XCTAssertEqual(Payout.parse("0012"), 12)
    }

    func testOverflowIsTruncatedNotDropped() {
        // `Int(digits)` returned nil here, and the UI read nil as "delete".
        XCTAssertEqual(Payout.parse("123456789012"), 12_345_678)
        XCTAssertEqual(Payout.parse("999999999"), 99_999_999)
    }

    func testEmptyFieldClearsTheValue() {
        XCTAssertNil(Payout.parse(""))
        XCTAssertNil(Payout.parse("Ft"))
        XCTAssertNil(Payout.parse("   "))
    }

    func testFormatGroupsLikeTheMoneyLabels() {
        // Compare against the shared formatter instead of a literal: the payout
        // field and the money labels must use the same grouping separator
        // (#38), and the locale's separator is not a plain space.
        XCTAssertEqual(Payout.format(1_234_567), AppFormat.grouped(1_234_567))
        XCTAssertEqual(Payout.format(1_234_567).filter(\.isNumber), "1234567")
        XCTAssertEqual(Payout.format(0), "0")
        XCTAssertEqual(Payout.format(nil), "")
    }

    func testSetPayoutIsNoOpWhenValueIsUnchanged() {
        let id = UUID()
        var state = SharedState()
        state.shifts = [
            Shift(
                id: id,
                startDate: Date().addingTimeInterval(-3600),
                endDate: Date(),
                payout: 5_000
            )
        ]
        let token = state.changeToken
        let updatedAt = state.shifts[0].updatedAt

        XCTAssertFalse(ShiftEngine.setPayout(5_000, for: id, state: &state))
        XCTAssertEqual(state.changeToken, token)
        XCTAssertEqual(state.shifts[0].updatedAt, updatedAt)

        XCTAssertTrue(ShiftEngine.setPayout(6_000, for: id, state: &state))
        XCTAssertEqual(state.shifts[0].payout, 6_000)
        XCTAssertEqual(state.changeToken, token + 1)
    }

    func testSetEventRestaurantIsNoOpWhenTrimmedValueIsUnchanged() {
        var shift = Shift(
            startDate: Date().addingTimeInterval(-3600),
            endDate: Date()
        )
        let event = OrderEvent(kind: .pickup, coordinate: Coordinate(latitude: 47.5, longitude: 19.0), timestamp: Date(), restaurantName: "Bamba Marha")
        shift.events = [event]

        var state = SharedState()
        state.shifts = [shift]
        let token = state.changeToken

        XCTAssertFalse(ShiftEngine.setEventRestaurant(eventID: event.id, restaurant: "  Bamba Marha ", state: &state))
        XCTAssertEqual(state.changeToken, token)

        XCTAssertTrue(ShiftEngine.setEventRestaurant(eventID: event.id, restaurant: "Vapiano", state: &state))
        XCTAssertEqual(state.shifts[0].events[0].restaurantName, "Vapiano")
    }

    func testRestaurantNormalizationKeepsInnerSpacesAndTrimsOnlyTheEdges() {
        XCTAssertEqual(ShiftEngine.normalizedRestaurant("  Pizza Hut  "), "Pizza Hut")
        XCTAssertEqual(ShiftEngine.normalizedRestaurant("Pizza  Hut"), "Pizza  Hut")
        XCTAssertNil(ShiftEngine.normalizedRestaurant(" \n "))
    }

    func testRestaurantCommittedWithTrailingSpaceIsStoredTrimmed() {
        var shift = Shift(
            startDate: Date().addingTimeInterval(-3600),
            endDate: Date()
        )
        let event = OrderEvent(
            kind: .pickup,
            coordinate: Coordinate(latitude: 47.5, longitude: 19.0),
            timestamp: Date()
        )
        shift.events = [event]
        var state = SharedState()
        state.shifts = [shift]

        // The UI keeps the raw draft while editing; only the stored model is
        // trimmed, and a later commit of the same words is a no-op (#50).
        XCTAssertTrue(
            ShiftEngine.setEventRestaurant(eventID: event.id, restaurant: "Pizza ", state: &state)
        )
        XCTAssertEqual(state.shifts[0].events[0].restaurantName, "Pizza")
        let token = state.changeToken
        XCTAssertFalse(
            ShiftEngine.setEventRestaurant(eventID: event.id, restaurant: "Pizza ", state: &state)
        )
        XCTAssertEqual(state.changeToken, token)

        XCTAssertTrue(
            ShiftEngine.setEventRestaurant(eventID: event.id, restaurant: "Pizza Hut ", state: &state)
        )
        XCTAssertEqual(state.shifts[0].events[0].restaurantName, "Pizza Hut")
    }
}
