import MapKit
import SwiftUI
import UIKit

// MARK: - History

struct HistoryView: View {
    @EnvironmentObject private var appState: AppState

    @State private var filter: HistoryFilter = .all
    @State private var showManualShiftSheet = false

    enum HistoryFilter: String, CaseIterable, Identifiable {
        case all
        case active
        case completed

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "Mind"
            case .active: return "Aktív"
            case .completed: return "Lezárt"
            }
        }
    }

    private var filteredShifts: [Shift] {
        let shifts = appState.state.allShifts.sorted { $0.startDate > $1.startDate }

        switch filter {
        case .all: return shifts
        case .active: return shifts.filter(\.isActive)
        case .completed: return shifts.filter { !$0.isActive }
        }
    }

    private var groupedShifts: [MonthGroup] {
        let calendar = AppFormat.calendar

        let grouped = Dictionary(grouping: filteredShifts) { shift -> Date in
            let components = calendar.dateComponents([.year, .month], from: shift.startDate)
            return calendar.date(from: components) ?? calendar.startOfDay(for: shift.startDate)
        }

        return grouped
            .map { MonthGroup(month: $0.key, shifts: $0.value.sorted { $0.startDate > $1.startDate }) }
            .sorted { $0.month > $1.month }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(
                        eyebrow: "Műszaknapló",
                        title: "Előzmények",
                        trailingIcon: "calendar"
                    )

                    filterBar

                    Button {
                        showManualShiftSheet = true
                    } label: {
                        Label("Kimaradt műszak", systemImage: "plus.circle.fill")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.amber)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(AppTheme.amber.opacity(0.12)))
                            .overlay(Capsule().stroke(AppTheme.amber.opacity(0.30), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Kézzel felvett, lezárt műszak hozzáadása")

                    if filteredShifts.isEmpty {
                        emptyState
                    } else {
                        ForEach(groupedShifts) { group in
                            monthHeader(group)
                            historyGroup(group.shifts)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, AppLayout.scrollBottomInset)
            }
            .background(AppBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Shift.self) { shift in
                ShiftDetailView(shift: shift)
            }
            .sheet(isPresented: $showManualShiftSheet) {
                ManualShiftSheet()
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ForEach(HistoryFilter.allCases) { option in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        filter = option
                    }
                } label: {
                    FilterChip(title: option.title, isSelected: filter == option)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "map")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(AppTheme.green)

            Text("Még nincs műszakod")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)

            Text("Indíts egy műszakot a térképen, és itt fog megjelenni az útvonal, a leadások és a bevétel.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 22)
        .cardSurface()
    }

    private func monthHeader(_ group: MonthGroup) -> some View {
        let drops = group.shifts.reduce(0) { $0 + $1.dropCount }
        let earnings = group.shifts.reduce(0) { $0 + $1.earnings }

        return HStack(alignment: .firstTextBaseline) {
            Text(AppFormat.monthYear(group.month))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)

            Spacer()

            Text("\(drops) leadás · \(earnings > 0 ? AppFormat.money(earnings) : "—")")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .padding(.top, 2)
    }

    private func historyGroup(_ shifts: [Shift]) -> some View {
        VStack(spacing: 0) {
            ForEach(shifts) { shift in
                NavigationLink(value: shift) {
                    HistoryShiftRow(shift: shift)
                }
                .buttonStyle(.plain)

                if shift.id != shifts.last?.id {
                    Hairline()
                        .padding(.leading, 72)
                }
            }
        }
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(AppTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(AppTheme.border.opacity(0.75), lineWidth: 1)
        )
    }
}

// MARK: - Models

private struct MonthGroup: Identifiable {
    let month: Date
    let shifts: [Shift]

    var id: Date { month }
}

// MARK: - Row

private struct HistoryShiftRow: View {
    let shift: Shift

    private var dayTitle: String {
        let calendar = AppFormat.calendar
        if calendar.isDateInToday(shift.startDate) { return "Ma" }
        if calendar.isDateInYesterday(shift.startDate) { return "Tegnap" }
        return AppFormat.weekday(shift.startDate)
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(dayTitle)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(shift.isActive ? AppTheme.green : AppTheme.textPrimary)

                Text(AppFormat.dayMonth(shift.startDate))
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textSecondary)

                Text(timeRange)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .frame(width: 78, alignment: .leading)

            Capsule()
                .fill(shift.isActive ? AppTheme.green : AppTheme.border)
                .frame(width: 2, height: 48)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label("\(shift.dropCount) leadás", systemImage: "checkmark.circle")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textSecondary)

                    Spacer(minLength: 4)

                    Text(shift.hasPayout ? AppFormat.money(shift.earnings) : "—")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.amber)
                }

                HStack(spacing: 8) {
                    Label(AppFormat.km(shift.distanceMeters), systemImage: "road.lanes")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)

                    Spacer(minLength: 4)

                    Text(shift.isActive ? "Folyamatban" : "Lezárva")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(shift.isActive ? AppTheme.green : AppTheme.textTertiary)
                }
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(AppTheme.textTertiary.opacity(0.8))
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var timeRange: String {
        let start = AppFormat.time(shift.startDate)
        if let end = shift.endDate {
            return "\(start) – \(AppFormat.time(end))"
        }
        return "\(start) – folyamatban"
    }
}

// MARK: - Detail

struct ShiftDetailView: View {
    let shift: Shift

    @EnvironmentObject private var appState: AppState
    @State private var showDeleteConfirmation = false
    @State private var payoutText = ""
    @State private var payoutCommitTask: Task<Void, Never>?
    @FocusState private var payoutFocused: Bool
    @FocusState private var focusedRestaurantEventID: UUID?
    @State private var focusedEventID: UUID?
    @State private var focusNonce = 0
    @State private var eventAddresses: [UUID: String] = [:]
    @State private var addressCoordinates: [UUID: Coordinate] = [:]
    @State private var loadedRoutePoints: [TrackPoint] = []
    @State private var restaurantDrafts: [UUID: String] = [:]
    @State private var restaurantCommitTasks: [UUID: Task<Void, Never>] = [:]
    @State private var editorRoute: EditorRoute?

    private enum EditorRoute: Identifiable {
        case event(OrderEvent)
        case shiftTime

        var id: String {
            switch self {
            case .event(let event): return "event-\(event.id.uuidString)"
            case .shiftTime: return "shift-time"
            }
        }
    }

    private var current: Shift {
        appState.state.allShifts.first { $0.id == shift.id } ?? shift
    }

    private var events: [OrderEvent] {
        current.events.sorted { $0.timestamp > $1.timestamp }
    }

    /// Closed shift routes live in their own file and are loaded lazily when
    /// the detail view opens (#47). The active shift already has its points in
    /// memory for tracking.
    private var routePoints: [TrackPoint] {
        current.points.isEmpty ? loadedRoutePoints : current.points
    }

    @MainActor
    private func loadRouteIfNeeded() async {
        guard current.points.isEmpty else {
            loadedRoutePoints = []
            return
        }
        let shiftID = current.id
        loadedRoutePoints = []
        let task: Task<[TrackPoint], Never> = Task.detached(priority: .userInitiated) {
            SharedStore.loadRoute(for: shiftID)
        }
        let points = await task.value
        guard !Task.isCancelled, current.id == shiftID else { return }
        loadedRoutePoints = points
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    summaryCard
                    ShiftRouteMap(
                        points: routePoints,
                        events: current.events,
                        focusedEventID: focusedEventID,
                        focusNonce: focusNonce
                    )
                    .id("routeMap")
                    .frame(height: 270)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(AppTheme.border.opacity(0.8), lineWidth: 1)
                    )

                    metricsGrid

                    eventsSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, AppLayout.scrollBottomInset)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: focusNonce) { _, _ in
                guard focusedEventID != nil else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo("routeMap", anchor: .top)
                }
            }
        }
        .background(AppBackground())
        .navigationTitle(AppFormat.dayMonth(current.startDate))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(AppTheme.danger)
                }
                .accessibilityLabel("Műszak törlése")
            }
        }
        .confirmationDialog(
            "Műszak törlése",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Törlés", role: .destructive) {
                appState.deleteShift(id: current.id)
                dismiss()
            }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("Az útvonal és a hozzá tartozó leadások véglegesen törlődnek.")
        }
        .sheet(item: $editorRoute) { route in
            switch route {
            case .event(let event):
                EventEditSheet(event: event, shift: current)
            case .shiftTime:
                ShiftTimeEditSheet(shift: current)
            }
        }
        .onAppear {
            // Display only: writing back here used to bump `updatedAt` and
            // re-upload the shift just by opening its details.
            payoutText = Payout.format(current.payout)
        }
        .onChange(of: payoutText) { _, _ in
            schedulePayoutCommit()
        }
        .onChange(of: payoutFocused) { _, focused in
            if focused {
                // Edit raw digits; grouping separators would fight the cursor.
                payoutText = current.payout.map { String($0) } ?? ""
                return
            }
            commitPayout()
            payoutText = Payout.format(current.payout)
        }
        .onChange(of: focusedRestaurantEventID) { previous, newValue in
            guard let previous, previous != newValue else { return }
            finishRestaurantEditing(for: previous)
        }
        .onDisappear {
            commitPayout()
            for eventID in Array(restaurantDrafts.keys) {
                finishRestaurantEditing(for: eventID)
            }
        }
        .task(id: addressTaskKey) {
            await resolveEventAddresses()
        }
        .task(id: current.id) {
            await loadRouteIfNeeded()
        }
    }

    // MARK: Editing

    /// The payout field is local text; the model is only updated after a short
    /// pause or on focus loss, so typing does not start a sync per keystroke.
    @MainActor
    private func schedulePayoutCommit() {
        payoutCommitTask?.cancel()
        payoutCommitTask = Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if Task.isCancelled { return }
            commitPayout()
        }
    }

    @MainActor
    private func commitPayout() {
        payoutCommitTask?.cancel()
        payoutCommitTask = nil

        let parsed = Payout.parse(payoutText)
        guard parsed != current.payout else { return }
        appState.setPayout(parsed, shiftID: current.id)
    }

    @MainActor
    private func scheduleRestaurantCommit(for eventID: UUID) {
        restaurantCommitTasks[eventID]?.cancel()
        restaurantCommitTasks[eventID] = Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if Task.isCancelled { return }
            persistRestaurantDraft(for: eventID)
        }
    }

    /// Saves the current draft to the model while the field stays in edit mode.
    /// The draft is kept on purpose: dropping it after the debounce would
    /// replace the text with the trimmed model value and swallow the space
    /// between two words (#50).
    @MainActor
    private func persistRestaurantDraft(for eventID: UUID) {
        restaurantCommitTasks[eventID]?.cancel()
        restaurantCommitTasks[eventID] = nil

        guard let draft = restaurantDrafts[eventID] else { return }
        let stored = current.events.first { $0.id == eventID }?.restaurantName
        let value = ShiftEngine.normalizedRestaurant(draft)
        guard value != ShiftEngine.normalizedRestaurant(stored) else { return }
        appState.setEventRestaurant(value, eventID: eventID)
    }

    /// Ends editing: saves the draft trimmed, then drops it so the field shows
    /// the stored value from now on. Trimming only happens at this point.
    @MainActor
    private func finishRestaurantEditing(for eventID: UUID) {
        persistRestaurantDraft(for: eventID)
        restaurantDrafts[eventID] = nil
    }

    /// Re-resolves addresses whenever an event is added, removed, moved or
    /// gets a new timestamp (the key includes the id and the coordinate).
    private var addressTaskKey: String {
        current.events
            .map { "\($0.id.uuidString):\($0.latitude):\($0.longitude)" }
            .joined(separator: "|")
    }

    @MainActor
    private func resolveEventAddresses() async {
        for event in events {
            if Task.isCancelled { return }

            // The cached address belongs to the same coordinate: nothing to do.
            if addressCoordinates[event.id] == event.coordinate, eventAddresses[event.id] != nil {
                continue
            }

            if let cached = AddressResolver.shared.cachedAddress(for: event.coordinate) {
                addressCoordinates[event.id] = event.coordinate
                eventAddresses[event.id] = cached
                continue
            }

            addressCoordinates[event.id] = event.coordinate
            eventAddresses[event.id] = nil

            let address = await AddressResolver.shared.address(for: event.coordinate)
            if Task.isCancelled { return }

            // The event may have moved again while the geocoder was running.
            guard current.events.first(where: { $0.id == event.id })?.coordinate == event.coordinate else {
                continue
            }

            eventAddresses[event.id] = address
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    @Environment(\.dismiss) private var dismiss

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                StatusBadge(
                    text: current.isActive ? "Aktív műszak" : "Lezárt műszak",
                    tint: current.isActive ? AppTheme.green : AppTheme.textSecondary,
                    icon: current.isActive ? "dot.radiowaves.left.and.right" : "checkmark"
                )

                Spacer()

                HStack(spacing: 5) {
                    TextField("—", text: $payoutText)
                        .keyboardType(.numberPad)
                        .focused($payoutFocused)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.amber)
                        .frame(width: 104)

                    Text("Ft")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.amber)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(AppTheme.amber.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(AppTheme.amber.opacity(0.30), lineWidth: 1)
                )
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppFormat.fullDate(current.startDate))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text(timeRange)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer(minLength: 8)

                Button {
                    editorRoute = .shiftTime
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(0.06)))
                        .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Műszak kezdetének és végének szerkesztése")
            }

            Text("A bevételt műszakonként te adod meg. Üresen hagyva a napi összegből kimarad.")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardSurface()
    }

    private var metricsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            detailMetric(
                icon: "road.lanes",
                title: "Megtett táv",
                value: AppFormat.km(current.distanceMeters),
                tint: AppTheme.green
            )

            detailMetric(
                icon: "checkmark.circle.fill",
                title: "Leadások",
                value: "\(current.dropCount)",
                tint: AppTheme.green
            )

            detailMetric(
                icon: "clock.fill",
                title: "Időtartam",
                value: AppFormat.duration(current.duration()),
                tint: AppTheme.textPrimary
            )

            detailMetric(
                icon: "bolt.fill",
                title: "Bevétel / óra",
                value: current.hasPayout && current.duration() > 180 ? AppFormat.hour(hourlyRate) : "—",
                tint: AppTheme.amber
            )
        }
    }

    private func detailMetric(icon: String, title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)

            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(title)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppTheme.border.opacity(0.75), lineWidth: 1)
        )
    }

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Rendelések", detail: "\(current.dropCount) leadás")

            if events.isEmpty {
                Text("Ehhez a műszakhoz még nem rögzítettél rendelést.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface()
            } else {
                VStack(spacing: 0) {
                    ForEach(events) { event in
                        eventCell(event)

                        if event.id != events.last?.id {
                            Hairline()
                                .padding(.leading, 46)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .background(
                    GlassBackground(cornerRadius: 22, tint: AppTheme.green)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(AppTheme.green.opacity(0.16), lineWidth: 1)
                )
            }

            if current.manualDrops > 0 {
                Text("Tartalmaz \(current.manualDrops) kézzel megadott leadást.")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
    }

    private func eventCell(_ event: OrderEvent) -> some View {
        VStack(spacing: 0) {
            eventRow(event)

            HStack(spacing: 8) {
                Image(systemName: event.kind.placeFieldIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(event.kind.tint)

                TextField(event.kind.placeFieldTitle, text: restaurantBinding(for: event))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focusedRestaurantEventID, equals: event.id)
                    .onSubmit {
                        finishRestaurantEditing(for: event.id)
                        focusedRestaurantEventID = nil
                    }
                    .accessibilityLabel(event.kind.placeFieldTitle)

                if event.restaurant != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(event.kind.tint.opacity(0.85))
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .glassSurface(cornerRadius: 13, tint: event.kind.tint)
            .padding(.leading, 46)
            .padding(.bottom, 10)
        }
    }

    private func restaurantBinding(for event: OrderEvent) -> Binding<String> {
        Binding(
            get: {
                if let draft = restaurantDrafts[event.id] {
                    return draft
                }
                return current.events.first { $0.id == event.id }?.restaurantName ?? ""
            },
            set: { value in
                restaurantDrafts[event.id] = value
                scheduleRestaurantCommit(for: event.id)
            }
        )
    }

    private func eventRow(_ event: OrderEvent) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: event.kind.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(event.kind.tint)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(event.kind.tint.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(event.kind.shortTitle)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    if let restaurant = event.restaurant {
                        Text(restaurant)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.amber)
                            .lineLimit(1)
                    }

                    EventAddressLine(address: eventAddresses[event.id], tint: event.kind.tint)

                    Text(AppFormat.hungaryDateTime(event.timestamp))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textTertiary)

                    Text(AppFormat.coordinate(event.coordinate))
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textTertiary.opacity(0.85))
                }

                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                focusedEventID = event.id
                focusNonce += 1
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(event.kind.shortTitle), \(event.restaurant ?? event.kind.missingPlaceLabel), \(AppFormat.hungaryDateTime(event.timestamp)), \(AppFormat.coordinate(event.coordinate))")
            .accessibilityHint("Megjeleníti a jelölő helyét a térképen")

            Button {
                editorRoute = .event(event)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.06)))
                    .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Esemény szerkesztése")
        }
        .padding(.vertical, 10)
    }

    private var timeRange: String {
        let start = AppFormat.time(current.startDate)
        if let end = current.endDate {
            return "\(start) – \(AppFormat.time(end))"
        }
        return "\(start) – folyamatban"
    }

    private var hourlyRate: Double {
        let hours = current.duration() / 3600
        guard hours > 0 else { return 0 }
        return Double(current.earnings) / hours
    }
}

// MARK: - Address line

private struct EventAddressLine: View {
    let address: String?
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(tint.opacity(0.9))

            Text(address ?? "Cím betöltése…")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(address == nil ? AppTheme.textTertiary : AppTheme.textSecondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Editor parts

private struct EditorHeader: View {
    let icon: String
    let title: String
    let tint: Color
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(0.13))
                )

            Text(title)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 0)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(.ultraThinMaterial)
                            .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Bezárás")
        }
    }
}

private struct EditorActions: View {
    let saveTitle: String
    let tint: Color
    let isSaveDisabled: Bool
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Text("Mégse")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button(action: onSave) {
                Label(saveTitle, systemImage: "checkmark")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(GlassBackground(cornerRadius: 16, tint: tint))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(tint.opacity(0.35), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(isSaveDisabled)
            .opacity(isSaveDisabled ? 0.45 : 1)
        }
    }
}

private func editorFieldLabel(_ title: String) -> some View {
    Text(title)
        .font(.system(size: 10, weight: .bold, design: .rounded))
        .tracking(0.8)
        .textCase(.uppercase)
        .foregroundStyle(AppTheme.textTertiary)
}

private func editorErrorText(_ message: String) -> some View {
    HStack(alignment: .top, spacing: 6) {
        Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 10, weight: .semibold))

        Text(message)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(AppTheme.danger)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(AppTheme.danger.opacity(0.10))
    )
    .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(AppTheme.danger.opacity(0.28), lineWidth: 1)
    )
}

// MARK: - Event editor

private struct EventEditSheet: View {
    let event: OrderEvent
    let shift: Shift

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var timestamp: Date
    @State private var coordinate: Coordinate
    @State private var position: MapCameraPosition
    @State private var errorMessage: String?

    init(event: OrderEvent, shift: Shift) {
        self.event = event
        self.shift = shift
        _timestamp = State(initialValue: event.timestamp)
        _coordinate = State(initialValue: event.coordinate)
        _position = State(initialValue: MapCameraPosition.region(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: event.latitude, longitude: event.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)
            )
        ))
        _errorMessage = State(initialValue: nil)
    }

    private var latestAllowed: Date {
        let now = Date()
        guard let end = shift.endDate else { return now }
        return min(end, now)
    }

    private var dateRange: ClosedRange<Date> {
        let lower = shift.startDate
        let upper = max(lower, latestAllowed)
        return lower...upper
    }

    private var hasChanges: Bool {
        timestamp != event.timestamp || coordinate != event.coordinate
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                EditorHeader(
                    icon: event.kind.icon,
                    title: "\(event.kind.shortTitle) szerkesztése",
                    tint: event.kind.tint
                ) {
                    dismiss()
                }

                Text("Az időpont és a térképen jelölt pozíció is módosítható. A módosítás a műszak többi adatát nem érinti.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                timeCard
                positionCard

                if let errorMessage {
                    editorErrorText(errorMessage)
                }

                EditorActions(
                    saveTitle: "Mentés",
                    tint: event.kind.tint,
                    isSaveDisabled: !hasChanges,
                    onCancel: { dismiss() },
                    onSave: { save() }
                )
            }
            .padding(20)
        }
        .background(AppBackground())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.background)
    }

    private var timeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            editorFieldLabel("Időpont")

            DatePicker(
                "Időpont",
                selection: $timestamp,
                in: dateRange,
                displayedComponents: [.date, .hourAndMinute]
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            .environment(\.locale, AppFormat.locale)
            .environment(\.timeZone, AppFormat.timeZone)

            Text("Eredeti: \(AppFormat.hungaryDateTime(event.timestamp))")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 18, padding: 14)
    }

    private var positionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            editorFieldLabel("Pozíció")

            Text("Koppints a térképre az új hely megadásához.")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)

            positionPicker
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(AppTheme.border.opacity(0.8), lineWidth: 1)
                )

            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(event.kind.tint)

                Text(AppFormat.coordinate(coordinate))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer(minLength: 4)

                if coordinate != event.coordinate {
                    Text("módosítva")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(event.kind.tint)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(cornerRadius: 18, padding: 14)
    }

    private var positionPicker: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom]) {
                Annotation("", coordinate: coordinate.clLocation, anchor: .bottom) {
                    OrderMapPin(kind: event.kind)
                }
                .annotationTitles(.hidden)
            }
            .mapStyle(
                .standard(
                    elevation: .flat,
                    pointsOfInterest: .excludingAll,
                    showsTraffic: false
                )
            )
            .onTapGesture { location in
                guard let tapped = proxy.convert(location, from: .local) else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    coordinate = Coordinate(latitude: tapped.latitude, longitude: tapped.longitude)
                    errorMessage = nil
                }
            }
        }
    }

    private func save() {
        let changedTime = timestamp != event.timestamp
        let changedCoordinate = coordinate != event.coordinate
        guard changedTime || changedCoordinate else { return }

        let saved = appState.updateEvent(
            eventID: event.id,
            timestamp: changedTime ? timestamp : nil,
            coordinate: changedCoordinate ? coordinate : nil
        )
        if saved {
            dismiss()
        } else {
            errorMessage = "A módosítás nem menthető: az időpontnak a műszak intervallumán belül kell lennie."
        }
    }
}

// MARK: - Shift time editor

private struct ShiftTimeEditSheet: View {
    let shift: Shift

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var startDate: Date
    @State private var endDate: Date
    @State private var errorMessage: String?

    init(shift: Shift) {
        self.shift = shift
        let now = Date()
        _startDate = State(initialValue: shift.startDate)
        _endDate = State(initialValue: shift.endDate ?? max(shift.startDate, now))
        _errorMessage = State(initialValue: nil)
    }

    private var isActive: Bool { shift.endDate == nil }

    private var earliestEventDate: Date? {
        shift.events.map(\.timestamp).min()
    }

    private var latestEventDate: Date? {
        shift.events.map(\.timestamp).max()
    }

    private var hasChanges: Bool {
        startDate != shift.startDate || (!isActive && endDate != shift.endDate)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                EditorHeader(
                    icon: "clock.fill",
                    title: "Műszak ideje",
                    tint: AppTheme.green
                ) {
                    dismiss()
                }

                Text("A kezdet és a lezárt műszaknál a vége is módosítható. A rögzített rendeléseknek az új intervallumon belül kell maradniuk.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 12) {
                    editorFieldLabel("Kezdet")
                    DatePicker(
                        "Kezdet",
                        selection: $startDate,
                        in: Date.distantPast...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .environment(\.locale, AppFormat.locale)
                    .environment(\.timeZone, AppFormat.timeZone)

                    if isActive {
                        Text("A műszak még tart, a vége a leállításnál rögzül.")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.textTertiary)
                    } else {
                        Hairline()
                        editorFieldLabel("Vége")
                        DatePicker(
                            "Vége",
                            selection: $endDate,
                            in: Date.distantPast...Date(),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .environment(\.locale, AppFormat.locale)
                        .environment(\.timeZone, AppFormat.timeZone)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(cornerRadius: 18, padding: 14)

                if let errorMessage {
                    editorErrorText(errorMessage)
                }

                EditorActions(
                    saveTitle: "Mentés",
                    tint: AppTheme.green,
                    isSaveDisabled: !hasChanges,
                    onCancel: { dismiss() },
                    onSave: { save() }
                )
            }
            .padding(20)
        }
        .background(AppBackground())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.background)
    }

    private func save() {
        errorMessage = nil

        guard hasChanges else {
            dismiss()
            return
        }

        let now = Date()
        if startDate > now {
            errorMessage = "A műszak kezdete nem lehet jövőbeli."
            return
        }
        if let earliestEventDate, startDate > earliestEventDate {
            errorMessage = "A műszak kezdete nem lehet későbbi az első eseménynél (\(AppFormat.hungaryDateTime(earliestEventDate)))."
            return
        }
        if !isActive {
            if endDate <= startDate {
                errorMessage = "A műszak vége legyen későbbi a kezdeténél."
                return
            }
            if endDate > now {
                errorMessage = "A műszak vége nem lehet jövőbeli."
                return
            }
            if let latestEventDate, endDate < latestEventDate {
                errorMessage = "A műszak vége nem lehet korábbi az utolsó eseménynél (\(AppFormat.hungaryDateTime(latestEventDate)))."
                return
            }
        }

        let saved = appState.updateShiftInterval(
            shiftID: shift.id,
            start: startDate,
            end: isActive ? nil : endDate
        )
        if saved {
            dismiss()
        } else {
            errorMessage = "A módosítás nem menthető ezekkel az adatokkal."
        }
    }
}

// MARK: - Manual shift

private struct ManualShiftSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var startDate: Date
    @State private var endDate: Date
    @State private var payoutText = ""
    @State private var distanceText = ""
    @State private var dropsText = ""
    @State private var errorMessage: String?

    init() {
        let now = Date()
        _endDate = State(initialValue: now)
        _startDate = State(initialValue: now.addingTimeInterval(-2 * 3600))
        _errorMessage = State(initialValue: nil)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                EditorHeader(
                    icon: "plus.circle.fill",
                    title: "Kimaradt műszak",
                    tint: AppTheme.amber
                ) {
                    dismiss()
                }

                Text("Kézzel rögzített, lezárt műszak. Útvonal és rendelésjelölők nélkül kerül be; a megadott idő, táv, leadásszám és bevétel számít a statisztikában.")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 12) {
                    editorFieldLabel("Kezdet")
                    DatePicker(
                        "Kezdet",
                        selection: $startDate,
                        in: Date.distantPast...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .environment(\.locale, AppFormat.locale)
                    .environment(\.timeZone, AppFormat.timeZone)

                    Hairline()

                    editorFieldLabel("Vége")
                    DatePicker(
                        "Vége",
                        selection: $endDate,
                        in: Date.distantPast...Date(),
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    .labelsHidden()
                    .environment(\.locale, AppFormat.locale)
                    .environment(\.timeZone, AppFormat.timeZone)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(cornerRadius: 18, padding: 14)

                VStack(alignment: .leading, spacing: 12) {
                    manualField(
                        title: "Bevétel (Ft)",
                        placeholder: "pl. 12000",
                        text: $payoutText,
                        keyboard: .numberPad
                    )
                    Hairline()
                    manualField(
                        title: "Megtett táv (km)",
                        placeholder: "pl. 42,5",
                        text: $distanceText,
                        keyboard: .decimalPad
                    )
                    Hairline()
                    manualField(
                        title: "Leadások száma",
                        placeholder: "pl. 12",
                        text: $dropsText,
                        keyboard: .numberPad
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardSurface(cornerRadius: 18, padding: 14)

                if let errorMessage {
                    editorErrorText(errorMessage)
                }

                EditorActions(
                    saveTitle: "Hozzáadás",
                    tint: AppTheme.amber,
                    isSaveDisabled: false,
                    onCancel: { dismiss() },
                    onSave: { save() }
                )
            }
            .padding(20)
        }
        .background(AppBackground())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.background)
        .scrollDismissesKeyboard(.interactively)
    }

    private func manualField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        keyboard: UIKeyboardType
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            editorFieldLabel(title)

            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(AppTheme.border.opacity(0.8), lineWidth: 1)
                )
        }
    }

    private func parseDistanceMeters(_ raw: String) -> Double? {
        let normalized = raw
            .replacingOccurrences(of: "km", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return 0 }
        guard let value = Double(normalized), value.isFinite, value >= 0 else { return nil }
        return min(value, 10_000) * 1_000
    }

    private func parseDrops(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        let digits = String(trimmed.filter { "0123456789".contains($0) })
        guard !digits.isEmpty, let value = Int(digits) else { return nil }
        return min(value, ShiftEngine.maximumManualDropCount)
    }

    private func save() {
        errorMessage = nil
        let now = Date()

        guard endDate > startDate else {
            errorMessage = "A műszak vége legyen későbbi a kezdeténél."
            return
        }
        guard endDate <= now else {
            errorMessage = "A műszak vége nem lehet jövőbeli."
            return
        }

        let payout = Payout.parse(payoutText)
        if !payoutText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, payout == nil {
            errorMessage = "A bevétel csak szám lehet (Ft)."
            return
        }
        guard let distanceMeters = parseDistanceMeters(distanceText) else {
            errorMessage = "A megtett táv csak nem negatív szám lehet (km)."
            return
        }
        guard let drops = parseDrops(dropsText) else {
            errorMessage = "A leadásszám csak nem negatív egész szám lehet."
            return
        }

        let shift = appState.addManualShift(
            start: startDate,
            end: endDate,
            payout: payout,
            distanceMeters: distanceMeters,
            manualDropCount: drops > 0 ? drops : nil
        )
        if shift != nil {
            dismiss()
        } else if errorMessage == nil {
            errorMessage = "A műszak nem hozható létre ezekkel az adatokkal."
        }
    }
}

// MARK: - Preview

#Preview {
    HistoryView()
        .environmentObject(AppState())
        .preferredColorScheme(.dark)
}
