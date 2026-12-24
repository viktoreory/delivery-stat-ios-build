import Foundation

// MARK: - Shared configuration

enum SharedConfig {
    /// Change this in both entitlements files if you change the bundle identifier.
    static let appGroupID = "group.com.negahadan.deliverystat"
    static let stateKey = "deliveryStat.sharedState.v1"
    static let stateFileName = "deliveryStat-state.json"
    static let changeTokenKey = "deliveryStat.changeToken.v1"
}

// MARK: - Coordinates

struct Coordinate: Codable, Hashable {
    var latitude: Double
    var longitude: Double

    /// Great-circle distance in metres. Kept free of CoreLocation so the
    /// Live Activity extension can use the exact same logic as the app.
    func distance(to other: Coordinate) -> Double {
        let earthRadius = 6_371_000.0
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let deltaLat = (other.latitude - latitude) * .pi / 180
        let deltaLon = (other.longitude - longitude) * .pi / 180

        let a = sin(deltaLat / 2) * sin(deltaLat / 2)
            + cos(lat1) * cos(lat2) * sin(deltaLon / 2) * sin(deltaLon / 2)
        let clamped = min(1, max(0, a))
        return 2 * earthRadius * asin(sqrt(clamped))
    }
}

// MARK: - Orders

enum OrderKind: String, Codable, CaseIterable, Identifiable {
    case pickup
    case dropoff

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pickup: return "Rendelés felvétele"
        case .dropoff: return "Rendelés leadása"
        }
    }

    var shortTitle: String {
        switch self {
        case .pickup: return "Felvétel"
        case .dropoff: return "Leadás"
        }
    }

    var icon: String {
        switch self {
        case .pickup: return "shippingbox.fill"
        case .dropoff: return "checkmark.circle.fill"
        }
    }

    /// Label and icon of the optional place field under a recorded event.
    /// Pickups store the restaurant; drop-offs store the handover place.
    var placeFieldTitle: String {
        switch self {
        case .pickup: return "Étterem neve"
        case .dropoff: return "Átadás helye"
        }
    }

    var placeFieldIcon: String {
        switch self {
        case .pickup: return "fork.knife"
        case .dropoff: return "house"
        }
    }

    var missingPlaceLabel: String {
        switch self {
        case .pickup: return "nincs étterem"
        case .dropoff: return "nincs átadási hely"
        }
    }
}

struct OrderEvent: Codable, Identifiable, Hashable {
    var id: UUID
    var kind: OrderKind
    var latitude: Double
    var longitude: Double
    var timestamp: Date
    var restaurantName: String?

    init(
        id: UUID = UUID(),
        kind: OrderKind,
        latitude: Double,
        longitude: Double,
        timestamp: Date,
        restaurantName: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
        self.restaurantName = restaurantName
    }

    init(
        id: UUID = UUID(),
        kind: OrderKind,
        coordinate: Coordinate,
        timestamp: Date,
        restaurantName: String? = nil
    ) {
        self.init(
            id: id,
            kind: kind,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            timestamp: timestamp,
            restaurantName: restaurantName
        )
    }

    var coordinate: Coordinate {
        Coordinate(latitude: latitude, longitude: longitude)
    }

    /// Trimmed restaurant label, or nil when the user has not set one.
    var restaurant: String? {
        guard let restaurantName else { return nil }
        let trimmed = restaurantName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

// MARK: - Route

struct TrackPoint: Codable, Identifiable, Hashable {
    var id: UUID
    var latitude: Double
    var longitude: Double
    var timestamp: Date
    /// Marks a deliberate jump (for example a DevMode teleport) that starts a
    /// new route segment. Optional keeps older saved shifts decodable.
    var isJump: Bool?

    init(
        id: UUID = UUID(),
        latitude: Double,
        longitude: Double,
        timestamp: Date,
        isJump: Bool? = nil
    ) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
        self.isJump = isJump
    }

    init(id: UUID = UUID(), coordinate: Coordinate, timestamp: Date, isJump: Bool? = nil) {
        self.init(
            id: id,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            timestamp: timestamp,
            isJump: isJump
        )
    }

    var coordinate: Coordinate {
        Coordinate(latitude: latitude, longitude: longitude)
    }
}

/// State of the GPS noise filter and distance anchor for a running shift
/// (#48). Optional on `Shift` so older saved shifts keep decoding; cleared
/// when the shift is closed.
struct OdometerFilterState: Codable, Hashable {
    /// Exponentially smoothed position of the latest accepted fix.
    var filtered: Coordinate
    var filteredAt: Date
    /// Last smoothed position that moved the odometer by a counted segment.
    var anchor: Coordinate
    var anchorAt: Date
}

// MARK: - Shift

struct Shift: Codable, Identifiable, Hashable {
    var id: UUID
    var startDate: Date
    var endDate: Date?
    var startLatitude: Double?
    var startLongitude: Double?
    var points: [TrackPoint]
    var events: [OrderEvent]
    var distanceMeters: Double
    /// The amount the user earned during this shift, entered individually.
    /// `nil` means it has not been filled in yet.
    var payout: Int?
    /// Drop-offs entered by hand for a missed shift added manually. Kept
    /// separate from `events` so it never affects the recorded order invariant,
    /// while `dropCount` includes it for the statistics.
    var manualDropCount: Int?
    /// Last local modification used by the sync merge (LWW). Optional so
    /// stores written by older versions keep decoding; the decoder falls back
    /// to `endDate ?? startDate`.
    var updatedAt: Date?
    /// GPS filter state of the active shift (#48). Not uploaded; closed shifts
    /// and rows loaded from the cloud leave it empty.
    var odometerFilter: OdometerFilterState?

    init(
        id: UUID = UUID(),
        startDate: Date,
        endDate: Date? = nil,
        startLatitude: Double? = nil,
        startLongitude: Double? = nil,
        points: [TrackPoint] = [],
        events: [OrderEvent] = [],
        distanceMeters: Double = 0,
        payout: Int? = nil,
        manualDropCount: Int? = nil,
        updatedAt: Date? = nil,
        odometerFilter: OdometerFilterState? = nil
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.startLatitude = startLatitude
        self.startLongitude = startLongitude
        self.points = points
        self.events = events
        self.distanceMeters = distanceMeters
        self.payout = payout
        self.manualDropCount = manualDropCount
        self.updatedAt = updatedAt
        self.odometerFilter = odometerFilter
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case startDate
        case endDate
        case startLatitude
        case startLongitude
        case points
        case events
        case distanceMeters
        case payout
        case manualDropCount
        case updatedAt
        case odometerFilter
        /// Legacy stores saved a fixed per-drop fee. Kept only for decoding so
        /// old shifts migrate to a single payout value instead of being lost.
        case feePerDrop
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        startDate = try container.decode(Date.self, forKey: .startDate)
        endDate = try container.decodeIfPresent(Date.self, forKey: .endDate)
        startLatitude = try container.decodeIfPresent(Double.self, forKey: .startLatitude)
        startLongitude = try container.decodeIfPresent(Double.self, forKey: .startLongitude)
        points = try container.decodeIfPresent([TrackPoint].self, forKey: .points) ?? []
        let decodedEvents = try container.decodeIfPresent([OrderEvent].self, forKey: .events) ?? []
        events = decodedEvents
        distanceMeters = try container.decodeIfPresent(Double.self, forKey: .distanceMeters) ?? 0

        let storedPayout = try container.decodeIfPresent(Int.self, forKey: .payout)
        let legacyFee = try container.decodeIfPresent(Int.self, forKey: .feePerDrop)

        if let storedPayout {
            payout = storedPayout
        } else if let legacyFee {
            let drops = decodedEvents.filter { $0.kind == .dropoff }.count
            payout = legacyFee * drops
        } else {
            payout = nil
        }

        let storedManualDrops = try container.decodeIfPresent(Int.self, forKey: .manualDropCount)
        manualDropCount = storedManualDrops.map { max(0, $0) }

        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
            ?? endDate
            ?? startDate
        odometerFilter = try container.decodeIfPresent(OdometerFilterState.self, forKey: .odometerFilter)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(startDate, forKey: .startDate)
        try container.encodeIfPresent(endDate, forKey: .endDate)
        try container.encodeIfPresent(startLatitude, forKey: .startLatitude)
        try container.encodeIfPresent(startLongitude, forKey: .startLongitude)
        if !points.isEmpty {
            try container.encode(points, forKey: .points)
        }
        try container.encode(events, forKey: .events)
        try container.encode(distanceMeters, forKey: .distanceMeters)
        try container.encodeIfPresent(payout, forKey: .payout)
        try container.encodeIfPresent(manualDropCount, forKey: .manualDropCount)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try container.encodeIfPresent(odometerFilter, forKey: .odometerFilter)
    }

    var isActive: Bool { endDate == nil }

    /// Timestamp used for last-write-wins comparisons.
    var syncTimestamp: Date { updatedAt ?? endDate ?? startDate }

    /// Number of recorded pickups.
    var pickupCount: Int {
        events.reduce(into: 0) { count, event in
            if event.kind == .pickup { count += 1 }
        }
    }

    /// Drop-offs recorded as order events. Pickups are map pins only.
    /// The `pickupCount >= eventDropCount` invariant is checked against this
    /// value; manually entered drops of a missed shift are not part of the
    /// recorded order sequence.
    var eventDropCount: Int {
        events.reduce(into: 0) { count, event in
            if event.kind == .dropoff { count += 1 }
        }
    }

    /// Drop-offs entered by hand for a manually added shift.
    var manualDrops: Int { max(0, manualDropCount ?? 0) }

    /// Every completed drop-off: recorded drop-off events plus the manually
    /// entered count of a missed shift. This is what the statistics display.
    var dropCount: Int {
        eventDropCount + manualDrops
    }

    /// Pickups that have not been delivered yet. A drop-off is only valid when
    /// this is positive: `pickupCount >= eventDropCount >= 0`.
    var pendingDropCount: Int {
        max(0, pickupCount - eventDropCount)
    }

    var canDropoff: Bool {
        eventDropCount < pickupCount
    }

    /// Whether the user has entered an amount for this shift.
    var hasPayout: Bool { payout != nil }

    var earnings: Int { max(0, payout ?? 0) }

    var startCoordinate: Coordinate? {
        guard let startLatitude, let startLongitude else { return nil }
        return Coordinate(latitude: startLatitude, longitude: startLongitude)
    }

    func duration(at date: Date = Date()) -> TimeInterval {
        max(0, (endDate ?? date).timeIntervalSince(startDate))
    }

    /// Copy of the shift with a specific route attached (or stripped when
    /// `points` is empty). Used when route points live in their own file (#47).
    func withRoutePoints(_ points: [TrackPoint]) -> Shift {
        var copy = self
        copy.points = points
        return copy
    }

    /// Copy without route points, for metadata-only comparisons.
    func withoutRoutePoints() -> Shift {
        withRoutePoints([])
    }
}

// MARK: - Settings

struct AppSettings: Codable, Hashable {
    var hapticsEnabled: Bool

    init(hapticsEnabled: Bool = true) {
        self.hapticsEnabled = hapticsEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case hapticsEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        hapticsEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
    }

    static let standard = AppSettings()
}

// MARK: - Shared state

struct SharedState: Codable {
    var activeShift: Shift?
    var shifts: [Shift]
    /// Shifts left on the device by a previous account. They are kept (not
    /// deleted), but they are not part of `allShifts`: the history, the
    /// statistics and the map must not show another account's data, and the
    /// sync must never upload them into the current account.
    var quarantinedShifts: [Shift]
    var settings: AppSettings
    var lastLocation: TrackPoint?
    /// Incremented by structural changes (start, stop, order, settings) so
    /// the app can detect a Live Activity action while it is tracking in the
    /// background. Route points do not change the token.
    var changeToken: Int

    init(
        activeShift: Shift? = nil,
        shifts: [Shift] = [],
        quarantinedShifts: [Shift] = [],
        settings: AppSettings = .standard,
        lastLocation: TrackPoint? = nil,
        changeToken: Int = 0
    ) {
        self.activeShift = activeShift
        self.shifts = shifts
        self.quarantinedShifts = quarantinedShifts
        self.settings = settings
        self.lastLocation = lastLocation
        self.changeToken = changeToken
    }

    private enum CodingKeys: String, CodingKey {
        case activeShift
        case shifts
        case quarantinedShifts
        case settings
        case lastLocation
        case changeToken
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeShift = try container.decodeIfPresent(Shift.self, forKey: .activeShift)
        shifts = try container.decodeIfPresent([Shift].self, forKey: .shifts) ?? []
        quarantinedShifts = try container.decodeIfPresent([Shift].self, forKey: .quarantinedShifts) ?? []
        settings = try container.decodeIfPresent(AppSettings.self, forKey: .settings) ?? .standard
        lastLocation = try container.decodeIfPresent(TrackPoint.self, forKey: .lastLocation)
        changeToken = try container.decodeIfPresent(Int.self, forKey: .changeToken) ?? 0
    }

    var allShifts: [Shift] {
        if let activeShift {
            return [activeShift] + shifts
        }
        return shifts
    }

    static var placeholder: SharedState {
        let now = Date()
        let points = [
            TrackPoint(latitude: 47.4979, longitude: 19.0402, timestamp: now.addingTimeInterval(-3600)),
            TrackPoint(latitude: 47.5012, longitude: 19.0458, timestamp: now.addingTimeInterval(-2700)),
            TrackPoint(latitude: 47.5074, longitude: 19.0512, timestamp: now.addingTimeInterval(-1800)),
            TrackPoint(latitude: 47.5121, longitude: 19.0587, timestamp: now.addingTimeInterval(-900))
        ]
        let events = [
            OrderEvent(kind: .pickup, latitude: 47.5012, longitude: 19.0458, timestamp: now.addingTimeInterval(-2600), restaurantName: "Bamba Marha Burger Bar"),
            OrderEvent(kind: .dropoff, latitude: 47.5074, longitude: 19.0512, timestamp: now.addingTimeInterval(-1700), restaurantName: "Vapiano"),
            OrderEvent(kind: .pickup, latitude: 47.5090, longitude: 19.0540, timestamp: now.addingTimeInterval(-1200), restaurantName: "Menza"),
            OrderEvent(kind: .dropoff, latitude: 47.5121, longitude: 19.0587, timestamp: now.addingTimeInterval(-800), restaurantName: "Menza")
        ]
        let shift = Shift(
            startDate: now.addingTimeInterval(-3600),
            startLatitude: 47.4979,
            startLongitude: 19.0402,
            points: points,
            events: events,
            distanceMeters: 12_400,
            payout: 5_600
        )
        return SharedState(activeShift: shift)
    }
}
