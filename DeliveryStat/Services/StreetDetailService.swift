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

// MARK: - Service

/// Loads house numbers and one-way street arrows for the visible map region
/// from Overpass and caches the result in memory and on disk.
@MainActor
final class StreetDetailService: ObservableObject {
    static let arrowMinZoom = 16.4
    static let houseMinZoom = 17.2

    @Published private(set) var detail: StreetDetail = .empty

    private struct BoundingBox {
        let south: Double
        let west: Double
        let north: Double
        let east: Double

        var key: String {
            String(format: "%.4f_%.4f_%.4f_%.4f", south, west, north, east)
        }

        var coordinates: String {
            String(format: "%.5f,%.5f,%.5f,%.5f", south, west, north, east)
        }
    }

    private struct CacheEntry: Codable {
        let detail: StreetDetail
        let expiresAt: Date
        let storedAt: Date
    }

    private struct OverpassResponse: Decodable {
        let elements: [Element]
    }

    private struct Element: Decodable {
        let type: String
        let id: Int
        let lat: Double?
        let lon: Double?
        let center: GeoPoint?
        let geometry: [GeoPoint]?
        let tags: [String: String]?
    }

    private struct GeoPoint: Decodable {
        let lat: Double
        let lon: Double
    }

    private static let cellStep = 0.004
    private static let maximumHouseNumbers = 160
    private static let maximumArrows = 260
    private static let arrowSpacing: Double = 42
    private static let cacheLifetime: TimeInterval = 7 * 24 * 3600
    private static let maximumCacheEntries = 24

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
            cancelPending()
            return
        }

        guard spanLatitude > 0, spanLongitude > 0,
              spanLatitude <= 0.03, spanLongitude <= 0.05 else {
            return
        }

        let box = gridBox(center: center, spanLatitude: spanLatitude, spanLongitude: spanLongitude)
        let key = box.key

        if key == currentKey { return }

        currentKey = key
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            await self?.load(box: box, key: key)
        }
    }

    // MARK: Geometry helpers

    private func gridBox(center: Coordinate, spanLatitude: Double, spanLongitude: Double) -> BoundingBox {
        let step = Self.cellStep
        let south = floor((center.latitude - spanLatitude / 2) / step) * step
        let north = ceil((center.latitude + spanLatitude / 2) / step) * step
        let west = floor((center.longitude - spanLongitude / 2) / step) * step
        let east = ceil((center.longitude + spanLongitude / 2) / step) * step

        return BoundingBox(
            south: south,
            west: west,
            north: north,
            east: east
        )
    }

    private func cancelPending() {
        loadTask?.cancel()
        loadTask = nil
        currentKey = nil
    }

    // MARK: Loading

    private func load(box: BoundingBox, key: String) async {
        if let entry = cache[key], entry.expiresAt > Date() {
            apply(entry.detail, key: key)
            return
        }

        if let stale = cache[key] {
            apply(stale.detail, key: key)
        }

        do {
            let detail = try await fetchDetail(box: box)

            // Cache the answer even if the camera moved meanwhile: the same
            // cell would otherwise be fetched again, and Overpass rate-limits
            // quickly (#32). Only the display is gated on the current key.
            let clipped = Self.clipped(detail)
            cache[key] = CacheEntry(
                detail: clipped,
                expiresAt: Date().addingTimeInterval(Self.cacheLifetime),
                storedAt: Date()
            )
            trimCache()
            persistCache()

            guard !Task.isCancelled, key == currentKey else { return }
            apply(clipped, key: key)
        } catch {
            if cache[key] == nil {
                apply(.empty, key: key)
            }

            // Allow a later camera change to retry the same cell.
            if key == currentKey {
                currentKey = nil
            }
        }
    }

    private func apply(_ detail: StreetDetail, key: String) {
        guard key == currentKey, self.detail != detail else { return }
        self.detail = detail
    }

    private func fetchDetail(box: BoundingBox) async throws -> StreetDetail {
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

        let houses = try parseHouses(houseData)
        let arrows = try parseOneWays(onewayData)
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

    private func parseHouses(_ data: Data) throws -> [StreetHouseNumber] {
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

            if result.count >= Self.maximumHouseNumbers { break }
        }

        return result
    }

    private func parseOneWays(_ data: Data) throws -> [StreetArrow] {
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
                limit: Self.maximumArrows - arrows.count
            ))

            if arrows.count >= Self.maximumArrows { break }
        }

        return arrows
    }

    private static func clipped(_ detail: StreetDetail) -> StreetDetail {
        StreetDetail(
            houseNumbers: Array(detail.houseNumbers.prefix(maximumHouseNumbers)),
            arrows: Array(detail.arrows.prefix(maximumArrows))
        )
    }

    private static func arrowPoints(
        for coordinates: [Coordinate],
        id: String,
        limit: Int
    ) -> [StreetArrow] {
        guard limit > 0 else { return [] }

        var arrows: [StreetArrow] = []
        var nextAt = arrowSpacing * 0.5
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
                nextAt += arrowSpacing
            }

            travelled += segment
        }

        return arrows
    }

    private static func bearing(from start: Coordinate, to end: Coordinate) -> Double {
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

        guard cache.count > Self.maximumCacheEntries else { return }

        let overflow = cache.count - Self.maximumCacheEntries
        let oldest = cache.sorted { $0.value.storedAt < $1.value.storedAt }

        for (key, _) in oldest.prefix(overflow) {
            cache[key] = nil
        }
    }
}
