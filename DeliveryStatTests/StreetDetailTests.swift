import XCTest
@testable import DeliveryStat

final class StreetDetailTests: XCTestCase {
    // MARK: District labels

    func testDistrictLabelsAreParsedFromGeoJSONCenters() {
        let labels = BudapestDistrictBoundaries.labels

        XCTAssertEqual(labels.count, 23)
        XCTAssertEqual(Set(labels.map(\.id)).count, 23)
        XCTAssertFalse(BudapestDistrictBoundaries.rings.isEmpty)

        let ninth = labels.first { $0.id == "IX" }
        XCTAssertEqual(ninth?.name, "IX. kerület")
        XCTAssertEqual(ninth?.coordinate.latitude ?? 0, 47.465347, accuracy: 0.0001)
        XCTAssertEqual(ninth?.coordinate.longitude ?? 0, 19.090329, accuracy: 0.0001)
    }

    func testDistrictLabelsAreOnlyVisibleBetweenTwelveAndSixteen() {
        XCTAssertFalse(DistrictLabelVisibility.isVisible(at: 11.999))
        XCTAssertTrue(DistrictLabelVisibility.isVisible(at: 12.0))
        XCTAssertTrue(DistrictLabelVisibility.isVisible(at: 15.999))
        XCTAssertFalse(DistrictLabelVisibility.isVisible(at: 16.0))
        XCTAssertFalse(DistrictLabelVisibility.isVisible(at: 18.0))
    }

    // MARK: House numbers

    func testOverpassParserKeepsMoreThanOldResponseOrderCap() throws {
        let elements: [[String: Any]] = (0..<300).map { index in
            let latitude: Double = 47.49 + Double(index % 20) * 0.0002
            let longitude: Double = 19.04 + Double(index / 20) * 0.0002
            let houseNumber: String = String(index + 1)
            let tags: [String: String] = ["addr:housenumber": houseNumber]
            let element: [String: Any] = [
                "type": "node",
                "id": index + 1,
                "lat": latitude,
                "lon": longitude,
                "tags": tags
            ]
            return element
        }
        let data = try JSONSerialization.data(withJSONObject: ["elements": elements])

        let houses = try StreetDetailService.parseHouses(data)

        XCTAssertEqual(houses.count, 300)
    }

    func testDenseHouseNumbersAreSpreadAcrossTheViewport() {
        let viewport = StreetDetailBounds(
            south: 47.49,
            west: 19.04,
            north: 47.50,
            east: 19.05
        )
        var houses: [StreetHouseNumber] = []

        for row in 0..<20 {
            for column in 0..<25 {
                let coordinate = Coordinate(
                    latitude: 47.4905 + Double(row) * 0.00045,
                    longitude: 19.0405 + Double(column) * 0.00035
                )
                houses.append(
                    StreetHouseNumber(
                        id: String(format: "h-%02d-%02d", row, column),
                        coordinate: coordinate,
                        text: "\(row * 25 + column + 1)"
                    )
                )
            }
        }

        let forward = StreetDetailComposer.compose(
            for: viewport,
            details: [StreetDetail(houseNumbers: houses)]
        )
        let reversed = StreetDetailComposer.compose(
            for: viewport,
            details: [StreetDetail(houseNumbers: Array(houses.reversed()))]
        )

        XCTAssertEqual(forward.houseNumbers.count, StreetDetailLimits.maximumHouseNumbers)
        XCTAssertEqual(forward, reversed)

        let middleLatitude = (viewport.south + viewport.north) / 2
        let middleLongitude = (viewport.west + viewport.east) / 2
        let quadrants = forward.houseNumbers.reduce(into: [0, 0, 0, 0]) { counts, house in
            let top = house.coordinate.latitude >= middleLatitude
            let right = house.coordinate.longitude >= middleLongitude
            switch (top, right) {
            case (true, true): counts[0] += 1
            case (true, false): counts[1] += 1
            case (false, true): counts[2] += 1
            case (false, false): counts[3] += 1
            }
        }
        XCTAssertTrue(quadrants.allSatisfy { $0 > 0 }, "Every quadrant must receive labels: \(quadrants)")
    }

    func testComposeMergesOverlappingCellsAndDropsOutOfViewportAddresses() {
        let viewport = StreetDetailBounds(
            south: 47.495,
            west: 19.040,
            north: 47.500,
            east: 19.050
        )
        let insideA = house("a-in", latitude: 47.497, longitude: 19.042)
        let insideB = house("b-in", latitude: 47.499, longitude: 19.048)
        let duplicateB = house("b-in", latitude: 47.499, longitude: 19.048, text: "duplicate")
        let outsideLeft = house("left-out", latitude: 47.497, longitude: 19.035)
        let outsideNorth = house("north-out", latitude: 47.505, longitude: 19.045)

        let firstCell = StreetDetail(houseNumbers: [insideA, outsideLeft])
        let secondCell = StreetDetail(houseNumbers: [insideB, duplicateB, outsideNorth])

        let composed = StreetDetailComposer.compose(
            for: viewport,
            details: [firstCell, secondCell]
        )
        let ids = Set(composed.houseNumbers.map(\.id))

        XCTAssertTrue(ids.contains("a-in"))
        XCTAssertTrue(ids.contains("b-in"))
        XCTAssertFalse(ids.contains("left-out"))
        XCTAssertFalse(ids.contains("north-out"))
        XCTAssertEqual(composed.houseNumbers.filter { $0.id == "b-in" }.count, 1)
    }

    func testMovingViewportKeepsStillVisibleAddressesAndRemovesTheRest() {
        let newViewport = StreetDetailBounds(
            south: 47.498,
            west: 19.046,
            north: 47.502,
            east: 19.052
        )
        let stillVisible = house("still-visible", latitude: 47.499, longitude: 19.048)
        let leftBehind = house("left-behind", latitude: 47.497, longitude: 19.042)
        let oldCell = StreetDetail(houseNumbers: [stillVisible, leftBehind])

        let composed = StreetDetailComposer.compose(
            for: newViewport,
            details: [oldCell]
        )
        let ids = Set(composed.houseNumbers.map(\.id))

        XCTAssertTrue(ids.contains("still-visible"))
        XCTAssertFalse(ids.contains("left-behind"))
    }

    private func house(_ id: String, latitude: Double, longitude: Double, text: String? = nil) -> StreetHouseNumber {
        StreetHouseNumber(
            id: id,
            coordinate: Coordinate(latitude: latitude, longitude: longitude),
            text: text ?? id
        )
    }
}
