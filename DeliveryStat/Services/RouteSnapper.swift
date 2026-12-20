import Combine
import CoreLocation
import Foundation
import MapKit

// MARK: - Route segment

struct SnappedRouteSegment: Identifiable {
    enum Kind: Equatable {
        case traveled
        case jump
    }

    let id: Int
    var coordinates: [CLLocationCoordinate2D]
    let kind: Kind
    /// Stable lookup key for a routed gap. `nil` for recorded runs.
    var gapKey: String?

    var isJump: Bool { kind == .jump }
}

// MARK: - Route snapper

/// Splits a shift track into continuously recorded runs and gaps. Gaps are
/// replaced with a real driving route from MapKit, cached by their endpoints.
@MainActor
final class RouteSnapper: ObservableObject {
    @Published private(set) var segments: [SnappedRouteSegment] = []

    /// When true the published segments are simplified for drawing. The
    /// read-only history map turns this on for long shifts; the live map keeps
    /// the full detail. Stored route points are never modified.
    var simplifiesSegments = false

    private static let gapDistance: CLLocationDistance = 50
    private static let simplificationToleranceMeters = 3.5
    private static let simplificationMaxPoints = 1_500

    /// Bounded route cache. A long shift produces many gaps, and before this
    /// the dictionary lived for the whole app session (#31).
    private static var cache: [String: [CLLocationCoordinate2D]] = [:]
    private static var cacheOrder: [String] = []
    private static let cacheLimit = 64
    private static var inFlight: Set<String> = []
    private static var failures: [String: Date] = [:]
    private static let retryDelay: TimeInterval = 60

    /// Incremental segmentation state. Re-segmenting the whole track for every
    /// new point was quadratic on a long shift (#31).
    private struct Segmentation {
        var processedIDs: [UUID] = []
        var closed: [SnappedRouteSegment] = []
        var openRun: [CLLocationCoordinate2D] = []
        var openRunID = -1
        var lastPoint: TrackPoint?
        var nextID = 0
    }

    private var segmentation = Segmentation()

    func update(points: [TrackPoint]) {
        Self.pruneFailures()

        if isExtension(matching: points) {
            for point in points.dropFirst(segmentation.processedIDs.count) {
                ingest(point)
            }
        } else {
            // The track was replaced (deleted point, reloaded shift): start over.
            segmentation = Segmentation()
            for point in points {
                ingest(point)
            }
        }

        publish()
    }

    private func publish() {
        let resolved = displaySegments().map { segment -> SnappedRouteSegment in
            var resolved = segment
            if let key = segment.gapKey,
               let cached = Self.cache[key] {
                resolved.coordinates = cached
            }

            if simplifiesSegments, resolved.kind == .traveled, resolved.coordinates.count > 2 {
                resolved.coordinates = Self.simplified(resolved.coordinates)
            }
            return resolved
        }

        segments = resolved

        for segment in resolved {
            guard let key = segment.gapKey,
                  Self.cache[key] == nil,
                  let from = segment.coordinates.first,
                  let to = segment.coordinates.last else {
                continue
            }

            Self.requestRoute(from: from, to: to, key: key) { [weak self] _ in
                // The route is in the cache now; re-publishing resolves the gap.
                self?.publish()
            }
        }
    }

    private func displaySegments() -> [SnappedRouteSegment] {
        var result = segmentation.closed

        if segmentation.openRun.count > 1 {
            result.append(
                SnappedRouteSegment(
                    id: segmentation.openRunID,
                    coordinates: segmentation.openRun,
                    kind: .traveled,
                    gapKey: nil
                )
            )
        }

        return result
    }

    /// True when `points` starts with exactly the ids already processed, i.e.
    /// only new samples were appended.
    private func isExtension(matching points: [TrackPoint]) -> Bool {
        guard !segmentation.processedIDs.isEmpty,
              points.count >= segmentation.processedIDs.count else {
            return false
        }

        for (index, id) in segmentation.processedIDs.enumerated() where points[index].id != id {
            return false
        }

        return true
    }

    private func ingest(_ point: TrackPoint) {
        guard let previous = segmentation.lastPoint else {
            segmentation.openRunID = segmentation.nextID
            segmentation.nextID += 1
            segmentation.openRun = [point.coordinate.clLocation]
            segmentation.lastPoint = point
            segmentation.processedIDs.append(point.id)
            return
        }

        let distance = previous.coordinate.distance(to: point.coordinate)
        let isGap = point.isJump == true || distance > Self.gapDistance
        let from = previous.coordinate.clLocation
        let to = point.coordinate.clLocation

        if isGap {
            if segmentation.openRun.count > 1 {
                segmentation.closed.append(
                    SnappedRouteSegment(
                        id: segmentation.openRunID,
                        coordinates: segmentation.openRun,
                        kind: .traveled,
                        gapKey: nil
                    )
                )
            }

            segmentation.closed.append(
                SnappedRouteSegment(
                    id: segmentation.nextID,
                    coordinates: [from, to],
                    kind: .jump,
                    gapKey: Self.cacheKey(from: from, to: to)
                )
            )
            segmentation.nextID += 1

            segmentation.openRunID = segmentation.nextID
            segmentation.nextID += 1
            segmentation.openRun = [to]
        } else {
            segmentation.openRun.append(to)
        }

        segmentation.lastPoint = point
        segmentation.processedIDs.append(point.id)
    }

    // MARK: Directions

    private static func cacheKey(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D
    ) -> String {
        String(
            format: "%.5f,%.5f-%.5f,%.5f",
            from.latitude, from.longitude,
            to.latitude, to.longitude
        )
    }

    /// Least-recently-used insertion, capped at `cacheLimit` entries (#31).
    private static func storeRoute(_ coordinates: [CLLocationCoordinate2D], forKey key: String) {
        cache[key] = coordinates
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)

        while cacheOrder.count > cacheLimit {
            let evicted = cacheOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
    }

    /// Failure timestamps older than `retryDelay` are useless: drop them so the
    /// dictionary cannot grow with every failed gap.
    private static func pruneFailures() {
        let now = Date()
        failures = failures.filter { now.timeIntervalSince($0.value) < retryDelay }
    }

    private static func requestRoute(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D,
        key: String,
        onSuccess: @escaping ([CLLocationCoordinate2D]) -> Void
    ) {
        guard cache[key] == nil,
              !inFlight.contains(key),
              !(failures[key].map { Date().timeIntervalSince($0) < retryDelay } ?? false) else {
            return
        }

        inFlight.insert(key)

        Task {
            defer {
                inFlight.remove(key)
            }

            do {
                let coordinates = try await route(from: from, to: to)
                guard coordinates.count > 1 else { return }

                failures[key] = nil
                storeRoute(coordinates, forKey: key)
                onSuccess(coordinates)
            } catch {
                // Keep the straight fallback segment and retry later.
                failures[key] = Date()
            }
        }
    }

    private static func route(
        from: CLLocationCoordinate2D,
        to: CLLocationCoordinate2D
    ) async throws -> [CLLocationCoordinate2D] {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: from))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: to))
        request.transportType = .automobile
        request.requestsAlternateRoutes = false

        let directions = MKDirections(request: request)

        let response: MKDirections.Response = try await withCheckedThrowingContinuation { continuation in
            directions.calculate { response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                guard let response else {
                    continuation.resume(throwing: RouteSnapperError.noResponse)
                    return
                }

                continuation.resume(returning: response)
            }
        }

        guard let polyline = response.routes.first?.polyline else {
            throw RouteSnapperError.noRoute
        }

        return polyline.routeCoordinates
    }

    private static func simplified(_ coordinates: [CLLocationCoordinate2D]) -> [CLLocationCoordinate2D] {
        let simplified = PolylineSimplifier.simplify(
            coordinates.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) },
            toleranceMeters: simplificationToleranceMeters,
            maximumPoints: simplificationMaxPoints
        )
        return simplified.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }
}

// MARK: - Polyline simplification

/// Reduces the number of points of a recorded route for drawing. Stored route
/// points are never modified; this only produces the coordinates handed to
/// `MapPolyline`.
enum PolylineSimplifier {
    /// Douglas-Peucker simplification in local metres. The first and last
    /// coordinates are always kept.
    static func simplify(
        _ coordinates: [Coordinate],
        toleranceMeters: Double
    ) -> [Coordinate] {
        guard coordinates.count > 2, toleranceMeters > 0 else { return coordinates }

        let keep = keepMask(coordinates, toleranceMeters: toleranceMeters)
        return coordinates.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }

    /// Simplifies with `toleranceMeters` and loosens the tolerance step by
    /// step if a very long route would still exceed `maximumPoints`.
    static func simplify(
        _ coordinates: [Coordinate],
        toleranceMeters: Double,
        maximumPoints: Int
    ) -> [Coordinate] {
        guard coordinates.count > maximumPoints, maximumPoints > 2 else {
            return simplify(coordinates, toleranceMeters: toleranceMeters)
        }

        var tolerance = max(toleranceMeters, 0.5)
        var result = simplify(coordinates, toleranceMeters: tolerance)
        while result.count > maximumPoints, tolerance < 64 {
            tolerance *= 1.5
            result = simplify(coordinates, toleranceMeters: tolerance)
        }
        return result
    }

    private static func keepMask(
        _ coordinates: [Coordinate],
        toleranceMeters: Double
    ) -> [Bool] {
        var keep = [Bool](repeating: false, count: coordinates.count)
        keep[0] = true
        keep[coordinates.count - 1] = true
        var stack: [(Int, Int)] = [(0, coordinates.count - 1)]
        let referenceLatitude = coordinates[coordinates.count / 2].latitude

        while let item = stack.popLast() {
            let (start, end) = item
            guard end - start > 1 else { continue }

            let first = projected(coordinates[start], referenceLatitude: referenceLatitude)
            let last = projected(coordinates[end], referenceLatitude: referenceLatitude)
            var farthestIndex = -1
            var farthestDistance = 0.0

            for index in (start + 1)..<end {
                let point = projected(coordinates[index], referenceLatitude: referenceLatitude)
                let distance = distanceToSegment(point, from: first, to: last)
                if distance > farthestDistance {
                    farthestDistance = distance
                    farthestIndex = index
                }
            }

            if farthestIndex >= 0, farthestDistance > toleranceMeters {
                keep[farthestIndex] = true
                stack.append((start, farthestIndex))
                stack.append((farthestIndex, end))
            }
        }

        return keep
    }

    private struct Point2D {
        var x: Double
        var y: Double
    }

    private static func projected(_ coordinate: Coordinate, referenceLatitude: Double) -> Point2D {
        let metersPerDegreeLatitude = 111_320.0
        let metersPerDegreeLongitude = metersPerDegreeLatitude * cos(referenceLatitude * .pi / 180)
        return Point2D(
            x: coordinate.longitude * metersPerDegreeLongitude,
            y: coordinate.latitude * metersPerDegreeLatitude
        )
    }

    private static func distanceToSegment(_ point: Point2D, from start: Point2D, to end: Point2D) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else {
            return hypot(point.x - start.x, point.y - start.y)
        }

        let t = min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared, 0), 1)
        let projectionX = start.x + t * dx
        let projectionY = start.y + t * dy
        return hypot(point.x - projectionX, point.y - projectionY)
    }
}

private enum RouteSnapperError: Error {
    case noResponse
    case noRoute
}

private extension MKPolyline {
    /// MapKit can hand back a polyline for the routed gap. Convert it into
    /// plain coordinates for `MapPolyline`.
    var routeCoordinates: [CLLocationCoordinate2D] {
        var coordinates = [CLLocationCoordinate2D](
            repeating: kCLLocationCoordinate2DInvalid,
            count: pointCount
        )
        getCoordinates(&coordinates, range: NSRange(location: 0, length: pointCount))
        return coordinates
    }
}
