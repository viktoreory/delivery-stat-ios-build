import SwiftUI

// MARK: - Statistics

struct StatisticsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var period: StatsPeriod = .week

    enum StatsPeriod: String, CaseIterable, Identifiable {
        case week
        case month
        case all

        var id: String { rawValue }

        var title: String {
            switch self {
            case .week: return "Hét"
            case .month: return "Hónap"
            case .all: return "Összes"
            }
        }
    }

    // MARK: Data

    private var filteredShifts: [Shift] {
        let calendar = AppFormat.calendar
        let now = Date()
        let shifts = appState.state.allShifts

        // A shift belongs to the period when it *overlaps* it, not only when it
        // starts inside it: a Sunday-night shift that ended on Monday still
        // contains work done in this week (#33).
        switch period {
        case .week:
            let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
            return shifts.filter { overlaps($0, from: start, to: now) }
        case .month:
            let start = calendar.dateInterval(of: .month, for: now)?.start ?? now
            return shifts.filter { overlaps($0, from: start, to: now) }
        case .all:
            return shifts
        }
    }

    private func overlaps(_ shift: Shift, from start: Date, to end: Date) -> Bool {
        let shiftStart = shift.startDate
        let shiftEnd = shift.endDate ?? Date()
        return shiftEnd >= start && shiftStart <= end
    }

    private var totalDistance: Double {
        filteredShifts.reduce(0) { $0 + $1.distanceMeters }
    }

    private var totalDrops: Int {
        filteredShifts.reduce(0) { $0 + $1.dropCount }
    }

    private var totalEarnings: Int {
        filteredShifts.reduce(0) { $0 + $1.earnings }
    }

    private var totalDuration: TimeInterval {
        filteredShifts.reduce(0) { $0 + $1.duration() }
    }

    private var hourlyRate: Double {
        // Only finished shifts count. Including the running one made the rate
        // sink on every tick and be incomparable with closed shifts (#33).
        let closed = filteredShifts.filter { $0.endDate != nil }
        let hours = closed.reduce(0) { $0 + $1.duration() } / 3600
        guard hours > 0 else { return 0 }
        let earnings = closed.reduce(0) { $0 + $1.earnings }
        return Double(earnings) / hours
    }

    private var averagePerDrop: Int {
        guard totalDrops > 0 else { return 0 }
        return totalEarnings / totalDrops
    }

    private var dailyStats: [DailyDrops] {
        let calendar = AppFormat.calendar
        let today = calendar.startOfDay(for: Date())

        return (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            let drops = appState.state.allShifts.reduce(0) { partial, shift in
                guard calendar.isDate(shift.startDate, inSameDayAs: day) else { return partial }
                return partial + shift.dropCount
            }
            return DailyDrops(date: day, drops: drops)
        }
    }

    private var bestDays: [BestDay] {
        let calendar = AppFormat.calendar

        let grouped = Dictionary(grouping: filteredShifts) { shift in
            calendar.startOfDay(for: shift.startDate)
        }

        return grouped
            .map { day, shifts in
                BestDay(
                    date: day,
                    drops: shifts.reduce(0) { $0 + $1.dropCount },
                    distance: shifts.reduce(0) { $0 + $1.distanceMeters },
                    earnings: shifts.reduce(0) { $0 + $1.earnings }
                )
            }
            .filter { $0.drops > 0 }
            .sorted {
                if $0.earnings == $1.earnings { return $0.drops > $1.drops }
                return $0.earnings > $1.earnings
            }
            .prefix(3)
            .map { $0 }
    }

    private var activeShiftCount: Int {
        filteredShifts.filter(\.isActive).count
    }

    // MARK: Body

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    eyebrow: "Teljesítmény",
                    title: "Statisztika",
                    trailingIcon: "chart.bar.xaxis"
                )

                periodSelector

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    MetricTile(
                        title: "Megtett táv",
                        value: AppFormat.km(totalDistance),
                        caption: periodCaption,
                        icon: "road.lanes",
                        tint: AppTheme.green
                    )

                    MetricTile(
                        title: "Leadások",
                        value: "\(totalDrops)",
                        caption: "csak leadás számít",
                        icon: "checkmark.circle.fill",
                        tint: AppTheme.green
                    )

                    MetricTile(
                        title: "Bevétel",
                        value: AppFormat.money(totalEarnings),
                        caption: "műszakonként megadva",
                        icon: "banknote.fill",
                        tint: AppTheme.amber
                    )

                    MetricTile(
                        title: "Bevétel / óra",
                        value: totalEarnings > 0 && totalDuration > 180 ? AppFormat.hour(hourlyRate) : "—",
                        caption: "átlagos órabér",
                        icon: "bolt.fill",
                        tint: AppTheme.amber
                    )
                }

                WeeklyDropsCard(days: dailyStats)

                summaryCard

                BestDaysCard(days: bestDays, periodLabel: periodCaption)

                if filteredShifts.isEmpty {
                    Text("Ebben az időszakban még nincs lezárt műszak. Indíts egyet a térképen.")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardSurface()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, AppLayout.scrollBottomInset)
        }
        .background(AppBackground())
    }

    private var periodCaption: String {
        switch period {
        case .week: return "ezen a héten"
        case .month: return "ebben a hónapban"
        case .all: return "összesen"
        }
    }

    private var periodSelector: some View {
        HStack(spacing: 4) {
            ForEach(StatsPeriod.allCases) { option in
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        period = option
                    }
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(period == option ? AppTheme.textPrimary : AppTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if period == option {
                                GlassBackground(cornerRadius: 12, tint: AppTheme.amber, interactive: true)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            GlassBackground(cornerRadius: 16, tint: AppTheme.amber)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.amber.opacity(0.18), lineWidth: 1)
        )
    }

    private var summaryCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(AppTheme.surfaceRaised, lineWidth: 9)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        LinearGradient(
                            colors: [AppTheme.green, AppTheme.greenDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 0) {
                    Text("\(totalDrops)")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("leadás")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }
            }
            .frame(width: 84, height: 84)

            VStack(alignment: .leading, spacing: 6) {
                Text("Műszak összegzés")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("\(filteredShifts.count) műszak · \(activeShiftCount) aktív")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)

                HStack(spacing: 8) {
                    StatusBadge(
                        text: totalEarnings > 0 ? AppFormat.money(averagePerDrop) + " / leadás" : "nincs bevétel",
                        tint: AppTheme.amber
                    )
                    StatusBadge(
                        text: AppFormat.duration(totalDuration),
                        tint: AppTheme.green,
                        icon: "clock.fill"
                    )
                }
            }

            Spacer(minLength: 0)
        }
        .cardSurface()
    }

    private var progress: Double {
        let target = 20.0
        return min(1, Double(totalDrops) / target)
    }
}

// MARK: - Models

private struct DailyDrops: Identifiable {
    let date: Date
    let drops: Int
    var id: Date { date }
}

private struct BestDay: Identifiable {
    let date: Date
    let drops: Int
    let distance: Double
    let earnings: Int
    var id: Date { date }
}

// MARK: - Weekly chart

private struct WeeklyDropsCard: View {
    let days: [DailyDrops]

    private var maxValue: Int {
        max(days.map(\.drops).max() ?? 0, 1)
    }

    private var average: Double {
        guard !days.isEmpty else { return 0 }
        return Double(days.reduce(0) { $0 + $1.drops }) / Double(days.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Napi leadások")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("Átlag \(String(format: "%.1f", average)) leadás / nap")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer(minLength: 8)

                StatusBadge(text: "Utolsó 7 nap", tint: AppTheme.green, icon: "calendar")
            }

            VStack(spacing: 10) {
                ZStack(alignment: .bottom) {
                    VStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { _ in
                            Rectangle()
                                .fill(Color.white.opacity(0.055))
                                .frame(height: 1)

                            Spacer(minLength: 0)
                        }
                    }

                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(days) { day in
                            VStack(spacing: 6) {
                                Text("\(day.drops)")
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                                    .foregroundStyle(
                                        isToday(day.date) ? AppTheme.amber : AppTheme.textTertiary
                                    )

                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: isToday(day.date)
                                                ? [AppTheme.amber, AppTheme.amberDeep]
                                                : [AppTheme.green, AppTheme.greenDeep],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(height: barHeight(for: day.drops))
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 154, alignment: .bottom)
                }
                .frame(height: 154)

                HStack(spacing: 8) {
                    ForEach(days) { day in
                        Text(AppFormat.weekdayLetter(day.date))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(
                                isToday(day.date) ? AppTheme.amber : AppTheme.textTertiary
                            )
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .cardSurface()
    }

    private func isToday(_ date: Date) -> Bool {
        AppFormat.calendar.isDateInToday(date)
    }

    private func barHeight(for value: Int) -> CGFloat {
        guard maxValue > 0 else { return 8 }
        let ratio = Double(value) / Double(maxValue)
        return max(8, CGFloat(ratio) * 128)
    }
}

// MARK: - Best days

private struct BestDaysCard: View {
    let days: [BestDay]
    /// The period the ranking is limited to, so the card never claims "all
    /// time" while the selector says "this week".
    let periodLabel: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Legjobb napok")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text(periodLabel)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer()

                Text("BEVÉTEL")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(AppTheme.textTertiary)
            }

            if days.isEmpty {
                Text("Még nincs leadás, amiből rangsort készíthetnénk.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(days.indices, id: \.self) { index in
                        BestDayRow(rank: index + 1, day: days[index])

                        if index < days.count - 1 {
                            Hairline()
                        }
                    }
                }
            }
        }
        .cardSurface(padding: 16)
    }
}

private struct BestDayRow: View {
    let rank: Int
    let day: BestDay

    private var rankColor: Color {
        rank == 1 ? AppTheme.amber : AppTheme.green
    }

    var body: some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(rankColor)
                .frame(width: 28, height: 28)
                .background(Circle().fill(rankColor.opacity(0.12)))
                .overlay(Circle().stroke(rankColor.opacity(0.22), lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                Text(AppFormat.weekday(day.date))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("\(AppFormat.dayMonth(day.date)) · \(AppFormat.km(day.distance))")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(day.drops)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text(day.earnings > 0 ? AppFormat.money(day.earnings) : "—")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.amber)
            }
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Preview

#Preview {
    StatisticsView()
        .environmentObject(AppState())
        .preferredColorScheme(.dark)
}
