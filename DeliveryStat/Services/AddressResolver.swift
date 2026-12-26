import CoreLocation
import Foundation

// MARK: - Address resolver

/// Reverse-geocodes a coordinate into a short address line and shares the
/// results between map callouts and history rows.
final class AddressResolver {
    static let shared = AddressResolver()

    private let lock = NSLock()
    private var cache: [String: String] = [:]
    private var inFlight: [String: Task<String, Never>] = [:]
    /// Tail of the serialized reverse-geocoding chain. Row views resolve their
    /// own addresses, so requests are queued here instead of firing many
    /// `CLGeocoder` calls at once.
    private var lastRequest: Task<Void, Never>?

    func cachedAddress(for coordinate: Coordinate) -> String? {
        let key = Self.key(for: coordinate)
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func address(for coordinate: Coordinate) async -> String {
        let key = Self.key(for: coordinate)

        lock.lock()

        if let cached = cache[key] {
            lock.unlock()
            return cached
        }

        if let task = inFlight[key] {
            lock.unlock()
            return await task.value
        }

        let previous = lastRequest
        let task = Task<String, Never> {
            if let previous {
                await previous.value
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            return await Self.resolve(coordinate)
        }
        inFlight[key] = task
        lastRequest = Task { _ = await task.value }
        lock.unlock()

        let value = await task.value

        lock.lock()
        if !Self.isFailure(value) {
            cache[key] = value
        }
        inFlight[key] = nil
        lock.unlock()

        return value
    }

    private static func isFailure(_ value: String) -> Bool {
        value == "A cím nem érhető el" || value == "A cím most nem érhető el"
    }

    // MARK: Resolution

    private static func resolve(_ coordinate: Coordinate) async -> String {
        let location = CLLocation(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )

        do {
            let placemarks = try await CLGeocoder().reverseGeocodeLocation(
                location,
                preferredLocale: AppFormat.locale
            )

            guard let placemark = placemarks.first else {
                return "A cím nem érhető el"
            }

            return addressLine(for: placemark)
        } catch {
            return "A cím most nem érhető el"
        }
    }

    private static func addressLine(for placemark: CLPlacemark) -> String {
        if let road = placemark.thoroughfare {
            if let number = placemark.subThoroughfare {
                return "\(road) \(number)."
            }
            return road
        }

        let fallback = [placemark.name, placemark.locality]
            .compactMap { $0 }
            .filter { !$0.isEmpty }

        return fallback.isEmpty ? "A cím nem érhető el" : fallback.joined(separator: ", ")
    }

    private static func key(for coordinate: Coordinate) -> String {
        String(format: "%.5f,%.5f", coordinate.latitude, coordinate.longitude)
    }
}
