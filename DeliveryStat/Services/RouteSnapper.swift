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

    private static let gapDistance: CLLocationDistance = 50

    private static var cache: [String: [CLLocationCoordinate2D]] = [:]
    private static var inFlight: Set<String> = []
    private static var failures: [String: Date] = [:]
    private static let retryDelay: TimeInterval = 60

    func update(points: [TrackPoint]) {
        let base = Self.makeSegments(from: points).map { segment -> SnappedRouteSegment in
            guard let key = segment.gapKey,
                  let cached = Self.cache[key] else {
                return segment
            }

            var resolved = segment
            resolved.coordinates = cached
            return resolved
        }

        segments = base

        for segment in base {
            guard let key = segment.gapKey,
                  Self.cache[key] == nil,
                  let from = segment.coordinates.first,
                  let to = segment.coordinates.last else {
                continue
            }

            Self.requestRoute(from: from, to: to, key: key) { [weak self] coordinates in
                self?.applyRoute(coordinates, forKey: key)
            }
        }
    }

    private func applyRoute(_ coordinates: [CLLocationCoordinate2D], forKey key: String) {
        guard coordinates.count > 1 else { return }

        for index in segments.indices where segments[index].gapKey == key {
            segments[index].coordinates = coordinates
        }
    }

    // MARK: Segmentation

    private static func makeSegments(from points: [TrackPoint]) -> [SnappedRouteSegment] {
        guard points.count > 1 else { return [] }

        var segments: [SnappedRouteSegment] = []
        var run: [CLLocationCoordinate2D] = [points[0].coordinate.clLocation]

        for index in 1..<points.count {
            let previous = points[index - 1]
            let current = points[index]
            let distance = previous.coordinate.distance(to: current.coordinate)
            let isGap = current.isJump == true || distance > gapDistance

            if isGap {
                if run.count > 1 {
                    segments.append(
                        SnappedRouteSegment(
                            id: segments.count,
                            coordinates: run,
                            kind: .traveled,
                            gapKey: nil
                        )
                    )
                }

                let from = previous.coordinate.clLocation
                let to = current.coordinate.clLocation

                segments.append(
                    SnappedRouteSegment(
                        id: segments.count,
                        coordinates: [from, to],
                        kind: .jump,
                        gapKey: cacheKey(from: from, to: to)
                    )
                )
                run = [to]
            } else {
                run.append(current.coordinate.clLocation)
            }
        }

        if run.count > 1 {
            segments.append(
                SnappedRouteSegment(
                    id: segments.count,
                    coordinates: run,
                    kind: .traveled,
                    gapKey: nil
                )
            )
        }

        return segments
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
                cache[key] = coordinates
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
