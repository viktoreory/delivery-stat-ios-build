import Combine
import Foundation

// MARK: - Models

/// A house number label fetched from OpenStreetMap.
struct StreetHouseNumber: Identifiable, Codable, Hashable {
    let id: String
    let coordinate: Coordinate
    let text: String
}

/// A single one-way arrow, placed every few metres along a one-way street.
struct StreetArrow: Identifiable, Codable, Hashable {
    let id: String
    let coordinate: Coordinate
    /// Bearing in degrees clockwise from north.
    let bearing: Double
}

/// The zoom-dependent street detail rendered above the standard map.
struct StreetDetail: Codable, Hashable {
    var houseNumbers: [StreetHouseNumber] = []
    var arrows: [StreetArrow] = []

    static let empty = StreetDetail()

    var isEmpty: Bool { houseNumbers.isEmpty && arrows.isEmpty }
}

/// A geographic rectangle used for Overpass queries, cache cells and viewport filtering.
struct StreetDetailBounds: Codable, Hashable {
    let south: Double
    let west: Double
    let north: Double
    let east: Double

    init(south: Double, west: Double, north: Double, east: Double) {
        self.south = south
        self.west = west
        self.north = north
        self.east = east
    }

    init(center: Coordinate, spanLatitude: Double, spanLongitude: Double) {
        self.init(
            south: center.latitude - spanLatitude / 2,
            west: center.longitude - spanLongitude / 2,
            north: center.latitude + spanLatitude / 2,
            east: center.longitude + spanLongitude / 2
        )
    }

    var width: Double { east - west }
    var height: Double { north - south }

    func contains(_ coordinate: Coordinate) -> Bool {
        coordinate.latitude >= south
            && coordinate.latitude <= north
            && coordinate.longitude >= west
            && coordinate.longitude <= east
    }

    func intersects(_ other: StreetDetailBounds) -> Bool {
        west <= other.east
            && east >= other.west
            && south <= other.north
            && north >= other.south
    }

    var key: String {
        String(format: "%.4f_%.4f_%.4f_%.4f", south, west, north, east)
    }

    var coordinates: String {
        String(format: "%.5f,%.5f,%.5f,%.5f", south, west, north, east)
    }
}

enum StreetDetailLimits {
    static let cellStep = 0.004
    /// Display cap for house numbers in the visible viewport.
    static let maximumHouseNumbers = 240
    /// Higher safety cap for the data kept in a cached grid cell.
    static let maximumCachedHouseNumbers = 2_000
    /// Very high safety cap for parsing an Overpass answer.
    static let maximumParsedHouseNumbers = 12_000
    static let maximumArrows = 260
    static let arrowSpacing: Double = 42
    static let cacheLifetime: TimeInterval = 7 * 24 * 3600
    static let maximumCacheEntries = 24
    static let loadDebounceNanoseconds: UInt64 = 450_000_000
}

/// Merges cached cells for the current viewport and picks a deterministic,
/// spatially spread subset of house numbers for display.
enum StreetDetailComposer {
    private static let spatialGridSize = 8

    static func compose(for viewport: StreetDetailBounds, details: [StreetDetail]) -> StreetDetail {
        var houseByID: [String: StreetHouseNumber] = [:]
        var arrowByID: [String: StreetArrow] = [:]

        for detail in details {
            for house in detail.houseNumbers where viewport.contains(house.coordinate) {
                houseByID[house.id] = house
            }
            for arrow in detail.arrows where viewport.contains(arrow.coordinate) {
                arrowByID[arrow.id] = arrow
            }
        }

        let houses = selectHouseNumbers(
            Array(houseByID.values),
            within: viewport,
            limit: StreetDetailLimits.maximumHouseNumbers
        )
        let arrows = Array(
            arrowByID.values
                .sorted { $0.id < $1.id }
                .prefix(StreetDetailLimits.maximumArrows)
        )

        return StreetDetail(houseNumbers: houses, arrows: arrows)
    }

    /// Picks house numbers spread evenly over `bounds` instead of taking a
    /// prefix in Overpass response order. Each bucket contributes its first
    /// address before any bucket contributes a second one.
    static func selectHouseNumbers(
        _ numbers: [StreetHouseNumber],
        within bounds: StreetDetailBounds,
        limit: Int
    ) -> [StreetHouseNumber] {
        guard limit > 0 else { return [] }

        var unique: [String: StreetHouseNumber] = [:]
        for number in numbers where bounds.contains(number.coordinate) {
            unique[number.id] = number
        }

        let inside = unique.values.sorted { $0.id < $1.id }
        guard inside.count > limit else { return inside }

        let columns = spatialGridSize
        let rows = spatialGridSize
        let width = max(bounds.width, .leastNonzeroMagnitude)
        let height = max(bounds.height, .leastNonzeroMagnitude)
        var buckets = [[StreetHouseNumber]](repeating: [], count: columns * rows)

        for number in inside {
            let normalizedX = (number.coordinate.longitude - bounds.west) / width
            let normalizedY = (number.coordinate.latitude - bounds.south) / height
            let column = min(columns - 1, max(0, Int(normalizedX * Double(columns))))
            let row = min(rows - 1, max(0, Int(normalizedY * Double(rows))))
            buckets[row * columns + column].append(number)
        }

        for index in buckets.indices {
            buckets[index].sort { $0.id < $1.id }
        }

        var selected: [StreetHouseNumber] = []
        selected.reserveCapacity(limit)

        var pass = 0
        while selected.count < limit {
            var addedInPass = false
            for bucket in buckets {
                guard pass < bucket.count else { continue }
                selected.append(bucket[pass])
                addedInPass = true
                if selected.count >= limit { break }
            }
            guard addedInPass else { break }
            pass += 1
        }

        return selected.sorted { $0.id < $1.id }
    }
}

// MARK: - Overpass response

private struct OverpassResponse: Decodable {
    let elements: [OverpassElement]
}

private struct OverpassElement: Decodable {
    let type: String
    let id: Int
    let lat: Double?
    let lon: Double?
    let center: OverpassGeoPoint?
    let geometry: [OverpassGeoPoint]?
    let tags: [String: String]?
}

private struct OverpassGeoPoint: Decodable {
    let lat: Double
    let lon: Double
}

// MARK: - Service

/// Loads house numbers and one-way street arrows for the visible map region
/// from Overpass and caches the result in memory and on disk.
@MainActor
final class StreetDetailService: ObservableObject {
    static let arrowMinZoom = 16.4
    static let houseMinZoom = 17.2

    @Published private(set) var detail: StreetDetail = .empty

    private struct CacheEntry: Codable {
        let detail: StreetDetail
        let expiresAt: Date
        let storedAt: Date
    }

    private static let formAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    private let endpoints = [
        URL(string: "https://overpass-api.de/api/interpreter")!,
        URL(string: "https://overpass.kumi.systems/api/interpreter")!,
        URL(string: "https://overpass.private.coffee/api/interpreter")!
    ]

    private let cacheURL: URL?
    private var cache: [String: CacheEntry] = [:]
    private var currentKey: String?
    private var currentViewport: StreetDetailBounds?
    private var currentCellDetail: StreetDetail?
    private var loadTask: Task<Void, Never>?

    init() {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        cacheURL = directory?.appendingPathComponent("street-detail-cache.json")
        loadCache()
    }

    // MARK: Public API

    /// Called from `onMapCameraChange`. Debounces rapid pans and ignores the
    /// map while it is zoomed too far out for street-level detail.
    func update(center: Coordinate, spanLatitude: Double, spanLongitude: Double, zoom: Double) {
        guard zoom >= Self.arrowMinZoom else {
            clearDisplay()
            return
        }

        guard spanLatitude > 0, spanLongitude > 0,
              spanLatitude <= 0.03, spanLongitude <= 0.05 else {
            clearDisplay()
            return
        }

        let viewport = StreetDetailBounds(
            center: center,
            spanLatitude: spanLatitude,
            spanLongitude: spanLongitude
        )
        let box = Self.gridBox(
            center: center,
            spanLatitude: spanLatitude,
            spanLongitude: spanLongitude
        )
        let key = box.key

        currentViewport = viewport

        if key == currentKey {
            publishDisplay()
            return
        }

        currentKey = key
        loadTask?.cancel()
        loadTask = nil

        if let entry = cache[key], entry.expiresAt > Date() {
            currentCellDetail = entry.detail
            publishDisplay()
            return
        }

        // Keep addresses from cache/overlapping cells visible while the new
        // cell loads; `compose` removes anything outside the new viewport.
        currentCellDetail = cache[key]?.detail
        publishDisplay()

        loadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: StreetDetailLimits.loadDebounceNanoseconds)
            guard !Task.isCancelled else { return }
            await self?.load(box: box, key: key)
        }
    }

    // MARK: Geometry helpers

    nonisolated static func gridBox(
        center: Coordinate,
        spanLatitude: Double,
        spanLongitude: Double
    ) -> StreetDetailBounds {
        let step = StreetDetailLimits.cellStep
        let south = floor((center.latitude - spanLatitude / 2) / step) * step
        let north = ceil((center.latitude + spanLatitude / 2) / step) * step
        let west = floor((center.longitude - spanLongitude / 2) / step) * step
        let east = ceil((center.longitude + spanLongitude / 2) / step) * step

        return StreetDetailBounds(
            south: south,
            west: west,
            north: north,
            east: east
        )
    }

    private func clearDisplay() {
        loadTask?.cancel()
        loadTask = nil
        currentKey = nil
        currentViewport = nil
        currentCellDetail = nil

        if detail != .empty {
            detail = .empty
        }
    }

    // MARK: Loading

    private func load(box: StreetDetailBounds, key: String) async {
        if let entry = cache[key], entry.expiresAt > Date() {
            guard !Task.isCancelled, key == currentKey else { return }
            currentCellDetail = entry.detail
            publishDisplay()
            return
        }

        if let stale = cache[key], key == currentKey {
            currentCellDetail = stale.detail
            publishDisplay()
        }

        do {
            let detail = try await fetchDetail(box: box)
            let clipped = Self.clipped(detail, within: box)

            // Cache the answer even if the camera moved meanwhile: the same
            // cell would otherwise be fetched again, and Overpass rate-limits
            // quickly (#32). Only the display is gated on the current key.
            cache[key] = CacheEntry(
                detail: clipped,
                expiresAt: Date().addingTimeInterval(StreetDetailLimits.cacheLifetime),
                storedAt: Date()
            )
            trimCache()
            persistCache()

            guard !Task.isCancelled, key == currentKey else { return }
            currentCellDetail = clipped
            publishDisplay()
        } catch {
            // Keep cached/overlapping labels on screen instead of blanking the
            // area. Clearing the current key lets a later camera change retry.
            if key == currentKey {
                currentKey = nil
            }
        }
    }

    private func publishDisplay() {
        guard let viewport = currentViewport else { return }

        var details = cache.values.map(\.detail)
        if let currentCellDetail {
            details.append(currentCellDetail)
        }

        let composed = StreetDetailComposer.compose(for: viewport, details: details)
        guard detail != composed else { return }
        detail = composed
    }

    private func fetchDetail(box: StreetDetailBounds) async throws -> StreetDetail {
        let bbox = box.coordinates

        let housesQuery = """
        [out:json][timeout:18];
        nwr["addr:housenumber"](\(bbox));
        out center tags;
        """

        let onewaysQuery = """
        [out:json][timeout:18];
        way["highway"]["oneway"](\(bbox));
        way["highway"]["junction"="roundabout"](\(bbox));
        out geom tags;
        """

        let houseData = try await request(housesQuery)
        let onewayData = try await request(onewaysQuery)

        let houses = try Self.parseHouses(houseData)
        let arrows = try Self.parseOneWays(onewayData)
        return StreetDetail(houseNumbers: houses, arrows: arrows)
    }

    private func request(_ query: String) async throws -> Data {
        var lastError: Error?

        for endpoint in endpoints {
            do {
                var request = URLRequest(url: endpoint)
                request.httpMethod = "POST"
                request.timeoutInterval = 20
                request.setValue(
                    "application/x-www-form-urlencoded; charset=utf-8",
                    forHTTPHeaderField: "Content-Type"
                )
                request.setValue(
                    "DeliveryStat/1.0 (iOS; street detail overlay)",
                    forHTTPHeaderField: "User-Agent"
                )

                let encoded = query.addingPercentEncoding(withAllowedCharacters: Self.formAllowed) ?? query
                request.httpBody = Data(("data=" + encoded).utf8)

                let (data, response) = try await URLSession.shared.data(for: request)

                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }

                // Overpass reports query errors as XML with a 200 status.
                if let prefix = String(data: data.prefix(240), encoding: .utf8) {
                    let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.hasPrefix("<") {
                        throw URLError(.cannotParseResponse)
                    }
                }

                return data
            } catch {
                lastError = error
            }
        }

        throw lastError ?? URLError(.cannotLoadFromNetwork)
    }

    // MARK: Parsing

    nonisolated static func parseHouses(_ data: Data) throws -> [StreetHouseNumber] {
        let response = try JSONDecoder().decode(OverpassResponse.self, from: data)
        var result: [StreetHouseNumber] = []
        var seen = Set<String>()

        for element in response.elements {
            guard let text = element.tags?["addr:housenumber"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else {
                continue
            }

            let coordinate: Coordinate?
            if let lat = element.lat, let lon = element.lon {
                coordinate = Coordinate(latitude: lat, longitude: lon)
            } else if let center = element.center {
                coordinate = Coordinate(latitude: center.lat, longitude: center.lon)
            } else if let geometry = element.geometry, !geometry.isEmpty {
                let count = Double(geometry.count)
                coordinate = Coordinate(
                    latitude: geometry.reduce(0) { $0 + $1.lat } / count,
                    longitude: geometry.reduce(0) { $0 + $1.lon } / count
                )
            } else {
                coordinate = nil
            }

            guard let coordinate else { continue }

            let key = "\(text)|\(String(format: "%.5f", coordinate.latitude)),\(String(format: "%.5f", coordinate.longitude))"
            guard seen.insert(key).inserted else { continue }

            result.append(
                StreetHouseNumber(
                    id: "\(element.type)/\(element.id)",
                    coordinate: coordinate,
                    text: text
                )
            )

            if result.count >= StreetDetailLimits.maximumParsedHouseNumbers { break }
        }

        return result
    }

    nonisolated static func parseOneWays(_ data: Data) throws -> [StreetArrow] {
        let response = try JSONDecoder().decode(OverpassResponse.self, from: data)
        var arrows: [StreetArrow] = []

        for element in response.elements {
            guard element.type == "way",
                  let tags = element.tags,
                  tags["highway"] != nil,
                  let geometry = element.geometry,
                  geometry.count > 1 else {
                continue
            }

            let oneway = tags["oneway"]
            let isRoundabout = tags["junction"] == "roundabout"
            let isOneWay = isRoundabout
                || oneway == "yes"
                || oneway == "1"
                || oneway == "true"
                || oneway == "-1"

            guard isOneWay else { continue }

            var coordinates = geometry.map {
                Coordinate(latitude: $0.lat, longitude: $0.lon)
            }
            if oneway == "-1" { coordinates.reverse() }

            arrows.append(contentsOf: Self.arrowPoints(
                for: coordinates,
                id: "way/\(element.id)",
                limit: StreetDetailLimits.maximumArrows - arrows.count
            ))

            if arrows.count >= StreetDetailLimits.maximumArrows { break }
        }

        return arrows
    }

    private static func clipped(_ detail: StreetDetail, within box: StreetDetailBounds) -> StreetDetail {
        StreetDetail(
            houseNumbers: StreetDetailComposer.selectHouseNumbers(
                detail.houseNumbers,
                within: box,
                limit: StreetDetailLimits.maximumCachedHouseNumbers
            ),
            arrows: Array(detail.arrows.prefix(StreetDetailLimits.maximumArrows))
        )
    }

    nonisolated static func arrowPoints(
        for coordinates: [Coordinate],
        id: String,
        limit: Int
    ) -> [StreetArrow] {
        guard limit > 0 else { return [] }

        var arrows: [StreetArrow] = []
        var nextAt = StreetDetailLimits.arrowSpacing * 0.5
        var travelled = 0.0

        for index in 1..<coordinates.count {
            let start = coordinates[index - 1]
            let end = coordinates[index]
            let segment = start.distance(to: end)

            guard segment > 0.5 else { continue }

            while nextAt <= travelled + segment {
                let t = (nextAt - travelled) / segment
                let coordinate = Coordinate(
                    latitude: start.latitude + (end.latitude - start.latitude) * t,
                    longitude: start.longitude + (end.longitude - start.longitude) * t
                )

                arrows.append(
                    StreetArrow(
                        id: "\(id)-\(arrows.count)",
                        coordinate: coordinate,
                        bearing: bearing(from: start, to: end)
                    )
                )

                if arrows.count >= limit { return arrows }
                nextAt += StreetDetailLimits.arrowSpacing
            }

            travelled += segment
        }

        return arrows
    }

    nonisolated static func bearing(from start: Coordinate, to end: Coordinate) -> Double {
        let lat1 = start.latitude * .pi / 180
        let lat2 = end.latitude * .pi / 180
        let deltaLon = (end.longitude - start.longitude) * .pi / 180

        let y = sin(deltaLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(deltaLon)
        let degrees = atan2(y, x) * 180 / .pi

        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    // MARK: Disk cache

    private func loadCache() {
        guard let cacheURL,
              let data = try? Data(contentsOf: cacheURL),
              let decoded = try? JSONDecoder().decode([String: CacheEntry].self, from: data) else {
            return
        }

        let now = Date()
        cache = decoded.filter { $0.value.expiresAt > now }
    }

    private func persistCache() {
        guard let cacheURL else { return }
        let snapshot = cache

        Task.detached(priority: .background) {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: cacheURL, options: .atomic)
        }
    }

    private func trimCache() {
        let now = Date()
        cache = cache.filter { $0.value.expiresAt > now }

        guard cache.count > StreetDetailLimits.maximumCacheEntries else { return }

        let overflow = cache.count - StreetDetailLimits.maximumCacheEntries
        let oldest = cache.sorted { $0.value.storedAt < $1.value.storedAt }

        for (key, _) in oldest.prefix(overflow) {
            cache[key] = nil
        }
    }
}
