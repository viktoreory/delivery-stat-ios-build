import Foundation

// MARK: - Remote shift

/// PostgREST row for `public.shifts`.
///
/// The column names are explicit so the app never depends on the client's key
/// encoding strategy. Dates are encoded by supabase-swift as ISO-8601 strings.
struct RemoteShift: Codable, Identifiable, Hashable {
    var id: UUID
    var userID: UUID
    var startedAt: Date
    var endedAt: Date?
    var startLat: Double?
    var startLon: Double?
    var distanceMeters: Double
    var payout: Int?
    var manualDropCount: Int?
    var events: [OrderEvent]
    var route: [TrackPoint]?
    var routePoints: Int
    var updatedAt: Date?
    var deletedAt: Date?

    private enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case startLat = "start_lat"
        case startLon = "start_lon"
        case distanceMeters = "distance_meters"
        case payout
        case manualDropCount = "manual_drop_count"
        case events
        case route
        case routePoints = "route_points"
        case updatedAt = "updated_at"
        case deletedAt = "deleted_at"
    }

    init(shift: Shift, userID: UUID, deletedAt: Date? = nil) {
        id = shift.id
        self.userID = userID
        startedAt = shift.startDate
        endedAt = shift.endDate
        startLat = shift.startLatitude
        startLon = shift.startLongitude
        distanceMeters = shift.distanceMeters
        payout = shift.payout
        manualDropCount = shift.manualDropCount
        events = shift.events
        route = shift.points
        routePoints = shift.points.count
        updatedAt = shift.syncTimestamp
        self.deletedAt = deletedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        userID = try container.decode(UUID.self, forKey: .userID)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
        startLat = try container.decodeIfPresent(Double.self, forKey: .startLat)
        startLon = try container.decodeIfPresent(Double.self, forKey: .startLon)
        distanceMeters = try container.decodeIfPresent(Double.self, forKey: .distanceMeters) ?? 0
        payout = try container.decodeIfPresent(Int.self, forKey: .payout)
        manualDropCount = try container.decodeIfPresent(Int.self, forKey: .manualDropCount)
        events = try container.decodeIfPresent([OrderEvent].self, forKey: .events) ?? []
        route = try container.decodeIfPresent([TrackPoint].self, forKey: .route)
        routePoints = try container.decodeIfPresent(Int.self, forKey: .routePoints) ?? (route?.count ?? 0)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
    }

    var shift: Shift {
        var value = Shift(
            id: id,
            startDate: startedAt,
            endDate: endedAt,
            startLatitude: startLat,
            startLongitude: startLon,
            points: route ?? [],
            events: events,
            distanceMeters: distanceMeters,
            payout: payout,
            manualDropCount: manualDropCount,
            updatedAt: updatedAt ?? endedAt ?? startedAt
        )
        value.updatedAt = updatedAt ?? endedAt ?? startedAt
        return value
    }
}

/// Partial update used for soft deletes.
struct RemoteShiftDeletion: Encodable {
    let deletedAt: Date

    private enum CodingKeys: String, CodingKey {
        case deletedAt = "deleted_at"
    }
}
