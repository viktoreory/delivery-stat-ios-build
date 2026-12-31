import MapKit
import SwiftUI
import UIKit

// MARK: - Live map screen

struct MapView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var routeSnapper = RouteSnapper()
    @StateObject private var streetDetailService = StreetDetailService()

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasCentered = false
    @State private var northLocked = true
    @State private var callout: MapCallout?
    @State private var mapZoom: Double = 14.4
    @State private var mapWidth: CGFloat = 390

    // DevMode controls
    @State private var devStepMeters: Double = 20
    @State private var teleportArmed = false
    @State private var pendingTeleport: Coordinate?

    private var shift: Shift? { appState.state.activeShift }

    var body: some View {
        ZStack(alignment: .top) {
            map
                .ignoresSafeArea()

            VStack(spacing: 10) {
                statusCard

                if !appState.isDevMode
                    && [.denied, .restricted].contains(appState.authorizationStatus) {
                    permissionCard
                }

                Spacer(minLength: 0)

                if appState.isDevMode {
                    if let pendingTeleport {
                        DevTeleportPrompt(
                            coordinate: pendingTeleport,
                            onTeleport: confirmTeleport,
                            onCancel: cancelTeleport
                        )
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }

                    DevMapPanel(
                        coordinate: appState.devLocation,
                        stepMeters: $devStepMeters,
                        teleportArmed: $teleportArmed,
                        onMove: moveDev,
                        onQuit: quitDevMode
                    )
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                actionArea
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, AppLayout.floatingTabBarClearance)

            if let toast = appState.toast {
                toastBanner(toast)
            }
        }
        .onAppear {
            centerInitial()
            appState.activate()
            routeSnapper.update(points: appState.state.activeShift?.points ?? [])
        }
        .onChange(of: appState.currentLocation) { _, _ in
            centerOnFirstFix()
        }
        .onChange(of: appState.state.activeShift?.points) { _, points in
            routeSnapper.update(points: points ?? [])
        }
        .onChange(of: appState.isDevMode) { _, active in
            if active {
                hasCentered = true
                teleportArmed = false
                pendingTeleport = nil
                if let coordinate = appState.devLocation {
                    withAnimation(.easeInOut(duration: 0.4)) {
                        cameraPosition = .region(Self.region(around: coordinate, span: 0.012))
                    }
                }
            } else {
                teleportArmed = false
                pendingTeleport = nil

                if let coordinate = appState.displayCoordinate
                    ?? appState.state.lastLocation?.coordinate {
                    withAnimation(.easeInOut(duration: 0.4)) {
                        cameraPosition = .region(Self.region(around: coordinate, span: 0.015))
                    }
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appState.isDevMode)
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: pendingTeleport)
    }

    // MARK: Map

    private var map: some View {
        MapReader { proxy in
            Map(
                position: $cameraPosition,
                interactionModes: northLocked ? [.pan, .zoom] : .all
            ) {
                districtOverlays

                streetDetailContent

                if appState.isDevMode, let devCoordinate = appState.devLocation {
                    Annotation("", coordinate: devCoordinate.clLocation) {
                        DevLocationPin()
                    }
                    .annotationTitles(.hidden)
                } else {
                    UserAnnotation()
                }

                if let pendingTeleport {
                    Annotation("", coordinate: pendingTeleport.clLocation) {
                        DevTeleportTarget()
                    }
                    .annotationTitles(.hidden)
                }

                if let shift {
                    ForEach(routeSnapper.segments) { segment in
                        MapPolyline(coordinates: segment.coordinates)
                            .stroke(
                                segment.isJump ? AppTheme.amber : AppTheme.green,
                                style: StrokeStyle(
                                    lineWidth: 5,
                                    lineCap: .round,
                                    lineJoin: .round,
                                    dash: segment.isJump ? [9, 7] : []
                                )
                            )
                    }

                    if let start = shift.startCoordinate {
                        Annotation("", coordinate: start.clLocation, anchor: .bottom) {
                            StartMapPin()
                                .onTapGesture {
                                    callout = MapCallout(
                                        title: "Műszak kezdete",
                                        icon: "flag.fill",
                                        tint: AppTheme.textPrimary,
                                        coordinate: start,
                                        date: shift.points.first?.timestamp ?? shift.startDate
                                    )
                                }
                        }
                        .annotationTitles(.hidden)
                    }

                    ForEach(shift.events) { event in
                        Annotation("", coordinate: event.coordinate.clLocation, anchor: .bottom) {
                            OrderMapPin(kind: event.kind)
                                .onTapGesture {
                                    callout = MapCallout(
                                        title: event.kind.title,
                                        icon: event.kind.icon,
                                        tint: event.kind.tint,
                                        coordinate: event.coordinate,
                                        date: event.timestamp,
                                        restaurant: event.restaurant
                                    )
                                }
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }
            .mapStyle(
                .standard(
                    elevation: .flat,
                    pointsOfInterest: .excludingAll,
                    showsTraffic: false
                )
            )
            .onMapCameraChange(frequency: .onEnd) { context in
                applyCamera(context.region)
            }
            .modifier(
                DevMapTapModifier(enabled: appState.isDevMode && teleportArmed) { location in
                    guard let coordinate = proxy.convert(location, from: .local) else { return }

                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        pendingTeleport = Coordinate(
                            latitude: coordinate.latitude,
                            longitude: coordinate.longitude
                        )
                    }
                    teleportArmed = false
                    callout = nil
                }
            )
        }
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear { mapWidth = geometry.size.width }
                    .onChange(of: geometry.size.width) { _, width in
                        mapWidth = width

                        if let region = cameraPosition.region {
                            applyCamera(region)
                        }
                    }
            }
        )
        .overlay(alignment: .trailing) {
            mapControls
                .padding(.trailing, 16)
        }
        .overlay(alignment: .top) {
            if let callout {
                MapCalloutCard(callout: callout) {
                    withAnimation(.easeOut(duration: 0.16)) { self.callout = nil }
                }
                .padding(.horizontal, 16)
                .padding(.top, 178)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: callout?.id)
    }

    @MapContentBuilder
    private var districtOverlays: some MapContent {
        ForEach(BudapestDistrictBoundaries.rings) { ring in
            MapPolygon(coordinates: ring.coordinates.map(\.clLocation))
                .foregroundStyle(
                    ring.districtIndex.isMultiple(of: 2)
                        ? AppTheme.green.opacity(0.035)
                        : AppTheme.amber.opacity(0.024)
                )
                .stroke(AppTheme.green.opacity(0.36), lineWidth: 1.1)
        }

        if DistrictLabelVisibility.isVisible(at: mapZoom) {
            ForEach(BudapestDistrictBoundaries.labels) { label in
                Annotation("", coordinate: label.coordinate.clLocation) {
                    DistrictMapLabel(name: label.name)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    // MARK: Street-level detail

    /// Apple's standard map already renders house numbers in some regions and
    /// may draw its own one-way hints. Flip these off if the custom overlays
    /// duplicate the native ones on a device.
    private static let showsCustomHouseNumbers = true
    private static let showsCustomOneWayArrows = true

    @MainActor
    @MapContentBuilder
    private var streetDetailContent: some MapContent {
        if Self.showsCustomOneWayArrows, mapZoom >= StreetDetailService.arrowMinZoom {
            ForEach(streetDetailService.detail.arrows) { arrow in
                Annotation("", coordinate: arrow.coordinate.clLocation) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .black))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .rotationEffect(.degrees(arrow.bearing - 90))
                        .shadow(color: .black.opacity(0.55), radius: 1, y: 0.5)
                        .allowsHitTesting(false)
                }
                .annotationTitles(.hidden)
            }
        }

        if Self.showsCustomHouseNumbers, mapZoom >= StreetDetailService.houseMinZoom {
            ForEach(streetDetailService.detail.houseNumbers) { number in
                Annotation("", coordinate: number.coordinate.clLocation) {
                    Text(number.text)
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .shadow(color: .black.opacity(0.9), radius: 1.5)
                        .allowsHitTesting(false)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    @MainActor
    private func applyCamera(_ region: MKCoordinateRegion) {
        let zoom = MapZoom.level(
            spanLongitude: region.span.longitudeDelta,
            viewWidth: mapWidth
        )

        if abs(zoom - mapZoom) > 0.01 {
            mapZoom = zoom
        }

        streetDetailService.update(
            center: Coordinate(
                latitude: region.center.latitude,
                longitude: region.center.longitude
            ),
            spanLatitude: region.span.latitudeDelta,
            spanLongitude: region.span.longitudeDelta,
            zoom: zoom
        )
    }

    private var mapControls: some View {
        VStack(spacing: 8) {
            mapControlButton("plus") { zoom(by: 0.55) }
                .accessibilityLabel("Nagyítás")
            mapControlButton("minus") { zoom(by: 1.8) }
                .accessibilityLabel("Kicsinyítés")
            mapControlButton("location.fill", tint: AppTheme.green) {
                recenter()
            }
            .accessibilityLabel("Térkép középre igazítása")
            mapControlButton(
                northLocked ? "location.north.fill" : "location.north",
                tint: northLocked ? AppTheme.green : AppTheme.textSecondary,
                active: northLocked
            ) {
                toggleNorthLock()
            }
            .accessibilityLabel(northLocked ? "Észak rögzítve" : "Szabad forgatás")
        }
    }

    private func mapControlButton(
        _ systemImage: String,
        tint: Color = AppTheme.textSecondary,
        active: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Circle().fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.16),
                                        (active ? tint : AppTheme.textSecondary).opacity(0.10),
                                        AppTheme.background.opacity(0.42)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        )
                )
                .overlay(
                    Circle().stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(active ? 0.34 : 0.24),
                                (active ? tint : AppTheme.border).opacity(active ? 0.55 : 0.75),
                                Color.white.opacity(0.04)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                )
                .shadow(color: .black.opacity(0.34), radius: 11, y: 5)
        }
        .buttonStyle(.plain)
    }

    // MARK: Status

    private var statusTint: Color {
        if appState.isDevMode { return AppTheme.amber }
        return shift == nil ? AppTheme.textSecondary : AppTheme.green
    }

    private var statusTitle: String {
        if appState.isDevMode { return "DevMode" }
        return shift == nil ? "Készen állsz" : "Műszak aktív"
    }

    private var statusCard: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusTint)
                    .frame(width: 8, height: 8)
                    .overlay {
                        if shift != nil || appState.isDevMode {
                            Circle()
                                .stroke(statusTint.opacity(0.35), lineWidth: 5)
                        }
                    }

                Text(statusTitle)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                if appState.isDevMode {
                    Text("SIMULATED GPS")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.amber)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AppTheme.amber.opacity(0.14)))
                        .overlay(Capsule().stroke(AppTheme.amber.opacity(0.30), lineWidth: 1))
                }

                Spacer(minLength: 4)

                if let shift {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(AppFormat.clock(shift.duration(at: context.date)))
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(appState.isDevMode ? AppTheme.amber : AppTheme.green)
                    }
                }
            }

            HStack(spacing: 0) {
                statusMetric(
                    value: AppFormat.km(shift?.distanceMeters ?? 0),
                    label: "megtett táv",
                    tint: AppTheme.green
                )

                statusDivider

                statusMetric(
                    value: "\(shift?.dropCount ?? 0)",
                    label: "leadás",
                    tint: AppTheme.green
                )

                statusDivider

                statusMetric(
                    value: shift?.hasPayout == true ? AppFormat.money(shift?.earnings ?? 0) : "—",
                    label: "bevétel",
                    tint: AppTheme.amber
                )
            }
        }
        .padding(14)
        .glassSurface(cornerRadius: 22, tint: statusTint)
    }

    private func statusMetric(value: String, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(label)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusDivider: some View {
        Rectangle()
            .fill(AppTheme.border.opacity(0.7))
            .frame(width: 1, height: 30)
            .padding(.horizontal, 10)
    }

    // MARK: Permission

    private var permissionCard: some View {
        HStack(spacing: 11) {
            Image(systemName: "location.slash.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(AppTheme.danger)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(AppTheme.danger.opacity(0.14))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("Helyhozzáférés kikapcsolva")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("Az útvonal rögzítéséhez engedélyezd a Beállításokban.")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }

            Spacer(minLength: 6)

            Button("Megnyitás") {
                appState.openSystemSettings()
            }
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(AppTheme.danger)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Capsule().fill(AppTheme.danger.opacity(0.14)))
        }
        .padding(11)
        .glassSurface(cornerRadius: 18, tint: AppTheme.danger)
    }

    // MARK: Actions

    private var undoButtonVisible: Bool {
        appState.state.activeShift?.events.isEmpty == false
    }

    @ViewBuilder
    private var actionArea: some View {
        VStack(spacing: 10) {
            if let shift = shift {
                if !shift.events.isEmpty {
                    Button {
                        appState.undoLastEvent()
                    } label: {
                        Label("Utolsó visszavonása", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(GlassBackground(cornerRadius: 14, tint: AppTheme.amber))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(AppTheme.amber.opacity(0.30), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Utolsó esemény visszavonása")
                }

                HStack(spacing: 10) {
                    PinActionButton(kind: .pickup) {
                        appState.addOrder(.pickup)
                    }

                    PinActionButton(kind: .dropoff, isEnabled: shift.canDropoff) {
                        appState.addOrder(.dropoff)
                    }
                }

                SlideToConfirm(
                    title: "Műszak befejezése",
                    systemImage: "stop.fill",
                    tint: AppTheme.danger
                ) {
                    appState.stopShift()
                }
                .id("stop")
            } else {
                SlideToConfirm(
                    title: "Műszak indítása",
                    systemImage: "play.fill",
                    tint: AppTheme.green
                ) {
                    appState.startShift()
                }
                .id("start")

                Text("Az első indításkor engedélyezd a helyhozzáférést.")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
    }

    // MARK: Toast

    private func toastBanner(_ text: String) -> some View {
        VStack {
            Spacer()

            Text(text)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .glassSurface(cornerRadius: 16, tint: AppTheme.green)
                .padding(.bottom, (appState.isDevMode ? 340 : 196) + (undoButtonVisible ? 52 : 0) + AppLayout.floatingTabBarClearance)
        }
        .allowsHitTesting(false)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: appState.toast)
    }

    // MARK: Camera

    private func centerInitial() {
        if let coordinate = appState.displayCoordinate
            ?? appState.state.lastLocation?.coordinate
            ?? appState.state.activeShift?.startCoordinate {
            hasCentered = true
            cameraPosition = .region(Self.region(around: coordinate, span: 0.018))
        } else {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: 47.4979, longitude: 19.0402),
                    span: MKCoordinateSpan(latitudeDelta: 0.06, longitudeDelta: 0.06)
                )
            )
        }
    }

    private func centerOnFirstFix() {
        guard !hasCentered, let coordinate = appState.displayCoordinate else { return }
        hasCentered = true

        withAnimation(.easeInOut(duration: 0.6)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: coordinate.clLocation,
                    span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
                )
            )
        }
    }

    private func recenter() {
        callout = nil
        if let coordinate = appState.displayCoordinate
            ?? appState.state.lastLocation?.coordinate {
            withAnimation(.easeInOut(duration: 0.4)) {
                cameraPosition = .region(Self.region(around: coordinate, span: 0.015))
            }
        } else {
            centerInitial()
        }
    }

    private func zoom(by factor: Double) {
        guard let region = cameraPosition.region else {
            recenter()
            return
        }

        let latitudeDelta = min(max(region.span.latitudeDelta * factor, 0.0015), 1.2)
        let longitudeDelta = min(max(region.span.longitudeDelta * factor, 0.0015), 1.2)

        withAnimation(.easeOut(duration: 0.22)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: region.center,
                    span: MKCoordinateSpan(
                        latitudeDelta: latitudeDelta,
                        longitudeDelta: longitudeDelta
                    )
                )
            )
        }
    }

    private func toggleNorthLock() {
        northLocked.toggle()

        if northLocked, let region = cameraPosition.region {
            // Re-applying a region resets any rotation and keeps north up.
            cameraPosition = .region(region)
        }
    }

    // MARK: DevMode

    private func moveDev(_ direction: DevMoveDirection) {
        appState.devMove(direction, stepMeters: devStepMeters)
        callout = nil

        guard let coordinate = appState.devLocation else { return }
        keepDevLocationVisible(coordinate)
    }

    /// Pans the camera only when the simulated position would leave the
    /// current viewport, so the zoom level the developer chose is preserved.
    private func keepDevLocationVisible(_ coordinate: Coordinate) {
        guard let region = cameraPosition.region else { return }

        let latitudeMargin = region.span.latitudeDelta / 2 * 0.9
        let longitudeMargin = region.span.longitudeDelta / 2 * 0.9
        let outside = abs(coordinate.latitude - region.center.latitude) > latitudeMargin
            || abs(coordinate.longitude - region.center.longitude) > longitudeMargin

        guard outside else { return }

        withAnimation(.easeInOut(duration: 0.3)) {
            cameraPosition = .region(
                MKCoordinateRegion(center: coordinate.clLocation, span: region.span)
            )
        }
    }

    private func confirmTeleport() {
        guard let coordinate = pendingTeleport else { return }

        appState.devTeleport(to: coordinate)
        pendingTeleport = nil
        teleportArmed = false
        callout = nil

        withAnimation(.easeInOut(duration: 0.35)) {
            if let region = cameraPosition.region {
                cameraPosition = .region(
                    MKCoordinateRegion(center: coordinate.clLocation, span: region.span)
                )
            } else {
                cameraPosition = .region(Self.region(around: coordinate, span: 0.008))
            }
        }
    }

    private func cancelTeleport() {
        withAnimation(.easeOut(duration: 0.18)) {
            pendingTeleport = nil
        }
        teleportArmed = false
    }

    private func quitDevMode() {
        pendingTeleport = nil
        teleportArmed = false
        appState.quitDevMode()
    }

    private static func region(around coordinate: Coordinate, span: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: coordinate.clLocation,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
        )
    }
}

// MARK: - DevMode map tap

/// Attaches a tap-to-coordinate gesture only while teleport targeting is
/// active, so normal pin taps keep working outside DevMode.
private struct DevMapTapModifier: ViewModifier {
    let enabled: Bool
    let onTap: (CGPoint) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.onTapGesture { location in
                onTap(location)
            }
        } else {
            content
        }
    }
}

// MARK: - DevMode map UI

/// Simulated position marker shown instead of the real `UserAnnotation`.
private struct DevLocationPin: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(AppTheme.amber.opacity(0.35), lineWidth: 2)
                .frame(width: 46, height: 46)
                .scaleEffect(pulse ? 1.18 : 0.88)
                .opacity(pulse ? 0 : 0.9)

            Circle()
                .fill(.ultraThinMaterial)
                .frame(width: 32, height: 32)
                .overlay(
                    Circle().fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.18),
                                AppTheme.amber.opacity(0.28),
                                AppTheme.background.opacity(0.62)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )
                .overlay(
                    Circle().stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.48),
                                AppTheme.amber.opacity(0.82),
                                Color.white.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.5
                    )
                )

            Image(systemName: "location.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(AppTheme.amber)
        }
        .shadow(color: .black.opacity(0.34), radius: 8, y: 3)
        .onAppear {
            withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
        .accessibilityLabel("Szimulált helyzet")
    }
}

/// Pending teleport target placed where the developer tapped the map.
private struct DevTeleportTarget: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(AppTheme.amber.opacity(0.16))
                .frame(width: 48, height: 48)

            Circle()
                .stroke(AppTheme.amber.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(width: 40, height: 40)

            Image(systemName: "scope")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(AppTheme.amber)
        }
        .shadow(color: .black.opacity(0.38), radius: 8, y: 3)
        .accessibilityLabel("Teleport célpont")
    }
}

/// Compact floating pad with arrow movement, step size, teleport and quit.
private struct DevMapPanel: View {
    let coordinate: Coordinate?
    @Binding var stepMeters: Double
    @Binding var teleportArmed: Bool
    let onMove: (DevMoveDirection) -> Void
    let onQuit: () -> Void

    private let steps: [Double] = [5, 20, 100]

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            arrowPad

            VStack(alignment: .leading, spacing: 9) {
                header

                stepPicker

                actionRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .glassSurface(cornerRadius: 22, tint: AppTheme.amber)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(AppTheme.amber.opacity(0.30), lineWidth: 1)
        )
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.amber)

                Text(teleportArmed ? "TAP THE MAP" : "SIMULATED GPS")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(AppTheme.amber)

                Spacer(minLength: 4)

                Text("\(Int(stepMeters)) m")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textTertiary)
            }

            Text(coordinate.map { AppFormat.coordinate($0) } ?? "Nincs pozíció")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private var stepPicker: some View {
        HStack(spacing: 5) {
            ForEach(steps, id: \.self) { step in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { stepMeters = step }
                } label: {
                    Text("\(Int(step)) m")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(stepMeters == step ? AppTheme.amber : AppTheme.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Capsule().fill(
                                stepMeters == step
                                    ? AppTheme.amber.opacity(0.16)
                                    : Color.white.opacity(0.05)
                            )
                        )
                        .overlay(
                            Capsule().stroke(
                                stepMeters == step
                                    ? AppTheme.amber.opacity(0.46)
                                    : Color.white.opacity(0.10),
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Lépés \(Int(step)) méter")
            }
        }
    }

    private var actionRow: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) { teleportArmed.toggle() }
            } label: {
                Label(teleportArmed ? "Tap map…" : "Teleport", systemImage: "scope")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(teleportArmed ? AppTheme.amber : AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        Capsule().fill(
                            teleportArmed
                                ? AppTheme.amber.opacity(0.18)
                                : Color.white.opacity(0.06)
                        )
                    )
                    .overlay(
                        Capsule().stroke(
                            teleportArmed
                                ? AppTheme.amber.opacity(0.52)
                                : Color.white.opacity(0.12),
                            lineWidth: 1
                        )
                    )
            }
            .buttonStyle(.plain)

            Button(role: .destructive, action: onQuit) {
                Label("Quit DevMode", systemImage: "xmark")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.danger)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(AppTheme.danger.opacity(0.13)))
                    .overlay(Capsule().stroke(AppTheme.danger.opacity(0.30), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var arrowPad: some View {
        VStack(spacing: 5) {
            arrowButton("chevron.up", direction: .north, label: "Észak")

            HStack(spacing: 5) {
                arrowButton("chevron.left", direction: .west, label: "Nyugat")

                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .frame(width: 32, height: 32)

                    Circle()
                        .stroke(AppTheme.amber.opacity(0.30), lineWidth: 1)

                    Image(systemName: "location.north.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AppTheme.amber)
                }

                arrowButton("chevron.right", direction: .east, label: "Kelet")
            }

            arrowButton("chevron.down", direction: .south, label: "Dél")
        }
    }

    private func arrowButton(
        _ systemImage: String,
        direction: DevMoveDirection,
        label: String
    ) -> some View {
        Button {
            onMove(direction)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(AppTheme.amber)
                .frame(width: 32, height: 32)
                .background(Circle().fill(.ultraThinMaterial))
                .overlay(Circle().stroke(AppTheme.amber.opacity(0.40), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mozgatás: \(label)")
    }
}

/// Glass card asking the developer to confirm a teleport target.
private struct DevTeleportPrompt: View {
    let coordinate: Coordinate
    let onTeleport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "scope")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(AppTheme.amber)

                Text("Teleport ide?")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer(minLength: 6)

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppTheme.textTertiary)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(.ultraThinMaterial)
                                .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mégse")
            }

            Text(AppFormat.coordinate(coordinate))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textSecondary)

            HStack(spacing: 8) {
                Button(action: onTeleport) {
                    Label("Teleport ide", systemImage: "location.fill")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.amber)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(GlassBackground(cornerRadius: 13, tint: AppTheme.amber))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(AppTheme.amber.opacity(0.40), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button(action: onCancel) {
                    Text("Mégse")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(13)
        .glassSurface(cornerRadius: 20, tint: AppTheme.amber)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(AppTheme.amber.opacity(0.32), lineWidth: 1)
        )
    }
}

// MARK: - Slide to confirm

/// A glassy slide-to-act switch used for starting and stopping a shift.
/// The knob follows the finger and the track fills behind it; releasing past
/// the completion threshold triggers the action with a soft settle animation.
struct SlideToConfirm: View {
    let title: String
    let systemImage: String
    let tint: Color
    let onConfirm: () -> Void

    @EnvironmentObject private var appState: AppState

    @State private var offset: CGFloat = 0
    @State private var isSettling = false
    @State private var completed = false
    @State private var shimmer = false

    private let controlHeight: CGFloat = 58
    private let knobInset: CGFloat = 5
    private let completionThreshold: CGFloat = 0.72

    var body: some View {
        GeometryReader { proxy in
            let knobSize = controlHeight - knobInset * 2
            let maxOffset = max(proxy.size.width - knobSize - knobInset * 2, 1)
            let progress = min(max(offset / maxOffset, 0), 1)
            let fillWidth = knobInset + knobSize + offset

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        tint.opacity(0.14),
                                        AppTheme.background.opacity(0.36)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.28),
                                        tint.opacity(0.22),
                                        Color.white.opacity(0.04)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )

                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.42), tint.opacity(0.12)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(fillWidth, knobSize + knobInset))
                    .opacity(0.35 + progress * 0.65)

                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.20), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 90)
                    .offset(x: shimmer ? proxy.size.width : -110)
                    .mask(Capsule(style: .continuous))
                    .allowsHitTesting(false)
                    .opacity(isSettling ? 0 : 1)

                Text(title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary.opacity(0.92))
                    .frame(maxWidth: .infinity)
                    .opacity(Double(1 - progress * 1.2))
                    .offset(x: progress * 18)
                    .allowsHitTesting(false)

                HStack(spacing: 0) {
                    Image(systemName: "chevron.compact.right")
                    Image(systemName: "chevron.compact.right")
                        .opacity(0.45)
                }
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 20)
                .opacity(Double(1 - progress * 1.5))
                .allowsHitTesting(false)

                knob(knobSize: knobSize)
                    .offset(x: knobInset + offset)
            }
            .frame(height: controlHeight)
            .shadow(color: tint.opacity(progress * 0.30), radius: 14)
            .contentShape(Capsule(style: .continuous))
            .gesture(dragGesture(maxOffset: maxOffset))
        }
        .frame(height: controlHeight)
        .onAppear {
            shimmer = false
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) {
                shimmer = true
            }
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityHint("Csúsztasd a végéhez")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onConfirm() }
    }

    private func knob(knobSize: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.86),
                            tint.opacity(0.44)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.9),
                            tint.opacity(0.5)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )

            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .black))
                .foregroundStyle(tint)
                .shadow(color: tint.opacity(0.45), radius: 5)
        }
        .frame(width: knobSize, height: knobSize)
        .shadow(color: .black.opacity(0.34), radius: 8, y: 4)
        .shadow(color: completed ? tint.opacity(0.65) : .clear, radius: completed ? 18 : 0)
        .scaleEffect(completed ? 1.12 : 1)
    }

    private func dragGesture(maxOffset: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !isSettling else { return }
                offset = min(max(0, value.translation.width), maxOffset)
            }
            .onEnded { _ in
                guard !isSettling else { return }
                finish(maxOffset: maxOffset)
            }
    }

    private func finish(maxOffset: CGFloat) {
        guard offset >= maxOffset * completionThreshold else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                offset = 0
            }
            return
        }

        isSettling = true
        completed = true

        withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
            offset = maxOffset
        }

        if appState.state.settings.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
            onConfirm()

            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                offset = 0
                completed = false
            }
            isSettling = false
        }
    }
}

// MARK: - Pin action button

struct PinActionButton: View {
    let kind: OrderKind
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .frame(width: 44, height: 44)

                    Circle()
                        .fill(kind.tint.opacity(0.15))
                        .frame(width: 44, height: 44)

                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.36),
                                    kind.tint.opacity(0.52),
                                    Color.white.opacity(0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                        .frame(width: 44, height: 44)

                    Image(systemName: kind.pinIcon)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(kind.tint)
                }
                .shadow(color: .black.opacity(0.24), radius: 7, y: 3)

                Text(kind.title)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
        }
        .buttonStyle(GlassCardButtonStyle(tint: kind.tint))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(kind.title)
        .accessibilityHint(isEnabled ? "" : "Előbb vidd fel a rendelést")
    }
}

// MARK: - Map pins

struct OrderMapPin: View {
    let kind: OrderKind

    var body: some View {
        VStack(spacing: -2) {
            ZStack {
                Circle()
                    .fill(kind.tint.opacity(0.16))
                    .frame(width: 38, height: 38)

                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 30, height: 30)
                    .overlay(
                        Circle().fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.18),
                                    kind.tint.opacity(0.20),
                                    AppTheme.background.opacity(0.64)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    )
                    .overlay(
                        Circle().stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.42),
                                    kind.tint.opacity(0.80),
                                    Color.white.opacity(0.08)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.4
                        )
                    )

                Image(systemName: kind.icon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(kind.tint)
            }
            .shadow(color: .black.opacity(0.38), radius: 7, y: 3)

            PinTip()
                .fill(kind.tint)
                .frame(width: 10, height: 7)
                .shadow(color: .black.opacity(0.3), radius: 3, y: 2)
        }
    }
}

struct StartMapPin: View {
    var body: some View {
        VStack(spacing: -2) {
            ZStack {
                Circle()
                    .fill(AppTheme.textPrimary.opacity(0.12))
                    .frame(width: 34, height: 34)

                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 26, height: 26)
                    .overlay(
                        Circle().fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.22),
                                    AppTheme.background.opacity(0.34),
                                    AppTheme.background.opacity(0.70)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    )
                    .overlay(
                        Circle().stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.58),
                                    AppTheme.textPrimary.opacity(0.40),
                                    Color.white.opacity(0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.3
                        )
                    )

                Image(systemName: "flag.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
            }
            .shadow(color: .black.opacity(0.34), radius: 6, y: 2)

            PinTip()
                .fill(AppTheme.textPrimary.opacity(0.7))
                .frame(width: 8, height: 6)
        }
    }
}

struct PinTip: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Pin callout

struct MapCallout: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let tint: Color
    let coordinate: Coordinate
    let date: Date
    var restaurant: String? = nil
}

struct MapCalloutCard: View {
    let callout: MapCallout
    let onClose: () -> Void

    @State private var address: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: callout.icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(callout.tint)

                Text(callout.title)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(callout.tint)
                    .textCase(.uppercase)
                    .tracking(0.6)

                Spacer(minLength: 6)

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppTheme.textTertiary)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle()
                                .fill(.ultraThinMaterial)
                                .overlay(Circle().fill(Color.white.opacity(0.06)))
                                .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bezárás")
            }

            if let restaurant = callout.restaurant {
                Text(restaurant)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.amber)
                    .lineLimit(1)
            }

            Text(address ?? "Cím betöltése…")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(address == nil ? AppTheme.textTertiary : AppTheme.textSecondary)
                .lineLimit(2)

            Text(AppFormat.coordinate(callout.coordinate))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)

            Text(AppFormat.hungaryDateTime(callout.date))
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textTertiary)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .glassSurface(cornerRadius: 18, tint: callout.tint)
        .task(id: callout.id) {
            address = nil
            let resolved = await AddressResolver.shared.address(for: callout.coordinate)
            if !Task.isCancelled {
                address = resolved
            }
        }
    }
}

// MARK: - Read-only route map

struct ShiftRouteMap: View {
    let points: [TrackPoint]
    let events: [OrderEvent]
    var focusedEventID: UUID? = nil
    var focusNonce: Int = 0

    @StateObject private var routeSnapper = RouteSnapper()
    @State private var position: MapCameraPosition = .automatic
    @State private var callout: MapCallout?
    @State private var mapZoom: Double = 14.4
    @State private var mapWidth: CGFloat = 390

    /// Cheap change key for the route array: comparing thousands of
    /// `TrackPoint` values on every map update is expensive. Route updates
    /// always change the count or an endpoint, which is enough to trigger the
    /// snapper refresh.
    private struct RouteSignature: Equatable {
        let count: Int
        let firstID: UUID?
        let lastID: UUID?
        let firstTimestamp: Date?
        let lastTimestamp: Date?
    }

    private var routeSignature: RouteSignature {
        RouteSignature(
            count: points.count,
            firstID: points.first?.id,
            lastID: points.last?.id,
            firstTimestamp: points.first?.timestamp,
            lastTimestamp: points.last?.timestamp
        )
    }

    @MapContentBuilder
    private var districtOverlays: some MapContent {
        ForEach(BudapestDistrictBoundaries.rings) { ring in
            MapPolygon(coordinates: ring.coordinates.map(\.clLocation))
                .foregroundStyle(
                    ring.districtIndex.isMultiple(of: 2)
                        ? AppTheme.green.opacity(0.035)
                        : AppTheme.amber.opacity(0.024)
                )
                .stroke(AppTheme.green.opacity(0.36), lineWidth: 1.1)
        }

        if DistrictLabelVisibility.isVisible(at: mapZoom) {
            ForEach(BudapestDistrictBoundaries.labels) { label in
                Annotation("", coordinate: label.coordinate.clLocation) {
                    DistrictMapLabel(name: label.name)
                }
                .annotationTitles(.hidden)
            }
        }
    }

    var body: some View {
        Map(position: $position, interactionModes: [.pan, .zoom]) {
            districtOverlays

            ForEach(routeSnapper.segments) { segment in
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(
                        segment.isJump ? AppTheme.amber : AppTheme.green,
                        style: StrokeStyle(
                            lineWidth: 4,
                            lineCap: .round,
                            lineJoin: .round,
                            dash: segment.isJump ? [8, 6] : []
                        )
                    )
            }

            if let first = points.first {
                Annotation("", coordinate: first.coordinate.clLocation, anchor: .bottom) {
                    StartMapPin()
                        .onTapGesture {
                            callout = MapCallout(
                                title: "Műszak kezdete",
                                icon: "flag.fill",
                                tint: AppTheme.textPrimary,
                                coordinate: first.coordinate,
                                date: first.timestamp
                            )
                        }
                }
                .annotationTitles(.hidden)
            }

            ForEach(events) { event in
                Annotation("", coordinate: event.coordinate.clLocation, anchor: .bottom) {
                    OrderMapPin(kind: event.kind)
                        .onTapGesture {
                            callout = MapCallout(
                                title: event.kind.title,
                                icon: event.kind.icon,
                                tint: event.kind.tint,
                                coordinate: event.coordinate,
                                date: event.timestamp,
                                restaurant: event.restaurant
                            )
                        }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(
            .standard(
                elevation: .flat,
                pointsOfInterest: .excludingAll,
                showsTraffic: false
            )
        )
        .onMapCameraChange(frequency: .onEnd) { context in
            updateZoom(context.region)
        }
        .background(
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        mapWidth = geometry.size.width
                        if let region = position.region {
                            updateZoom(region)
                        }
                    }
                    .onChange(of: geometry.size.width) { _, width in
                        mapWidth = width
                        if let region = position.region {
                            updateZoom(region)
                        }
                    }
            }
        )
        .overlay(alignment: .top) {
            if let callout {
                MapCalloutCard(callout: callout) {
                    withAnimation(.easeOut(duration: 0.16)) { self.callout = nil }
                }
                .padding(10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: callout?.id)
        .onAppear {
            let region = Self.region(points: points, events: events)
            position = .region(region)
            updateZoom(region)
            routeSnapper.simplifiesSegments = true
            routeSnapper.update(points: points)
        }
        .onChange(of: routeSignature) { oldSignature, newSignature in
            routeSnapper.update(points: points)
            if oldSignature.count == 0, newSignature.count > 0 {
                position = .region(Self.region(points: points, events: events))
            }
        }
        .onChange(of: focusNonce) { _, _ in
            guard let focusedEventID,
                  let event = events.first(where: { $0.id == focusedEventID }) else { return }

            callout = MapCallout(
                title: event.kind.title,
                icon: event.kind.icon,
                tint: event.kind.tint,
                coordinate: event.coordinate,
                date: event.timestamp,
                restaurant: event.restaurant
            )

            withAnimation(.easeInOut(duration: 0.35)) {
                position = .region(
                    MKCoordinateRegion(
                        center: event.coordinate.clLocation,
                        span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                    )
                )
            }
        }
    }

    private func updateZoom(_ region: MKCoordinateRegion) {
        let zoom = MapZoom.level(
            spanLongitude: region.span.longitudeDelta,
            viewWidth: mapWidth
        )

        if abs(zoom - mapZoom) > 0.01 {
            mapZoom = zoom
        }
    }

    static func region(points: [TrackPoint], events: [OrderEvent]) -> MKCoordinateRegion {
        let coordinates = points.map(\.coordinate) + events.map(\.coordinate)

        guard let first = coordinates.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 47.4979, longitude: 19.0402),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        }

        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude

        for coordinate in coordinates {
            minLat = min(minLat, coordinate.latitude)
            maxLat = max(maxLat, coordinate.latitude)
            minLon = min(minLon, coordinate.longitude)
            maxLon = max(maxLon, coordinate.longitude)
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.5, 0.004),
            longitudeDelta: max((maxLon - minLon) * 1.5, 0.004)
        )

        return MKCoordinateRegion(center: center, span: span)
    }
}

// MARK: - Shared map helpers

enum MapZoom {
    static func level(spanLongitude: Double, viewWidth: CGFloat) -> Double {
        guard spanLongitude > 0, viewWidth > 0 else { return 0 }

        let worldPoints = Double(viewWidth) * 360.0 / spanLongitude
        return min(max(log2(worldPoints / 256.0), 0), 22)
    }
}

/// Subtle, non-interactive district name rendered over the district polygons.
private struct DistrictMapLabel: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.62))
            .shadow(color: .black.opacity(0.85), radius: 2, y: 0.5)
            .allowsHitTesting(false)
    }
}

// MARK: - Conversion

extension Coordinate {
    var clLocation: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Preview

#Preview {
    MapView()
        .environmentObject(AppState())
        .preferredColorScheme(.dark)
}
