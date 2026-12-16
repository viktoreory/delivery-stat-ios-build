import SwiftUI

// MARK: - History

struct HistoryView: View {
    @EnvironmentObject private var appState: AppState

    @State private var filter: HistoryFilter = .all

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
    @State private var focusedEventID: UUID?
    @State private var focusNonce = 0
    @State private var eventAddresses: [UUID: String] = [:]
    @State private var restaurantDrafts: [UUID: String] = [:]
    @State private var restaurantCommitTasks: [UUID: Task<Void, Never>] = [:]

    private var current: Shift {
        appState.state.allShifts.first { $0.id == shift.id } ?? shift
    }

    private var events: [OrderEvent] {
        current.events.sorted { $0.timestamp > $1.timestamp }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    summaryCard
                    ShiftRouteMap(
                        points: current.points,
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
        .onDisappear {
            commitPayout()
            for eventID in Array(restaurantDrafts.keys) {
                commitRestaurant(for: eventID)
            }
        }
        .task(id: current.id) {
            await resolveEventAddresses()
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
            commitRestaurant(for: eventID)
        }
    }

    @MainActor
    private func commitRestaurant(for eventID: UUID) {
        restaurantCommitTasks[eventID]?.cancel()
        restaurantCommitTasks[eventID] = nil

        guard let draft = restaurantDrafts[eventID] else { return }
        restaurantDrafts[eventID] = nil

        let stored = current.events.first { $0.id == eventID }?.restaurant
        let value = ShiftEngine.normalizedRestaurant(draft)
        guard value != stored else { return }
        appState.setEventRestaurant(value, eventID: eventID)
    }

    @MainActor
    private func resolveEventAddresses() async {
        for event in events {
            if Task.isCancelled { return }

            if let cached = AddressResolver.shared.cachedAddress(for: event.coordinate) {
                eventAddresses[event.id] = cached
                continue
            }

            let address = await AddressResolver.shared.address(for: event.coordinate)
            if Task.isCancelled { return }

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

            Text(AppFormat.fullDate(current.startDate))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)

            Text(timeRange)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)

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
        }
    }

    private func eventCell(_ event: OrderEvent) -> some View {
        VStack(spacing: 0) {
            eventRow(event)

            HStack(spacing: 8) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(event.kind.tint)

                TextField("Étterem neve", text: restaurantBinding(for: event))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { commitRestaurant(for: event.id) }
                    .accessibilityLabel("Étterem neve")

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

            Spacer()

            if event.kind == .dropoff {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.green.opacity(0.85))
            } else {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.amber.opacity(0.85))
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .onTapGesture {
            focusedEventID = event.id
            focusNonce += 1
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(event.kind.shortTitle), \(event.restaurant ?? "nincs étterem"), \(AppFormat.hungaryDateTime(event.timestamp)), \(AppFormat.coordinate(event.coordinate))")
        .accessibilityHint("Megjeleníti a jelölő helyét a térképen")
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

// MARK: - Preview

#Preview {
    HistoryView()
        .environmentObject(AppState())
        .preferredColorScheme(.dark)
}
