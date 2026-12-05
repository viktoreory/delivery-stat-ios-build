import SwiftUI

struct HistoryView: View {
    private let decemberDays: [HistoryDay] = [
        HistoryDay(
            day: "Today",
            date: "Dec 5",
            time: "10:42 – 15:18",
            stops: 12,
            distance: "47 km",
            earnings: "€86.40",
            isToday: true
        ),
        HistoryDay(
            day: "Friday",
            date: "Dec 4",
            time: "09:15 – 13:42",
            stops: 7,
            distance: "24.8 km",
            earnings: "€61.20"
        ),
        HistoryDay(
            day: "Thursday",
            date: "Dec 3",
            time: "08:50 – 14:10",
            stops: 11,
            distance: "38.1 km",
            earnings: "€94.60"
        ),
        HistoryDay(
            day: "Wednesday",
            date: "Dec 2",
            time: "10:05 – 15:55",
            stops: 8,
            distance: "29.6 km",
            earnings: "€72.30"
        ),
        HistoryDay(
            day: "Tuesday",
            date: "Dec 1",
            time: "09:30 – 13:20",
            stops: 6,
            distance: "21.4 km",
            earnings: "€54.80"
        )
    ]

    private let novemberDays: [HistoryDay] = [
        HistoryDay(
            day: "Monday",
            date: "Nov 30",
            time: "11:20 – 16:04",
            stops: 10,
            distance: "35.7 km",
            earnings: "€88.10"
        ),
        HistoryDay(
            day: "Sunday",
            date: "Nov 29",
            time: "10:00 – 14:48",
            stops: 7,
            distance: "26.9 km",
            earnings: "€63.50"
        ),
        HistoryDay(
            day: "Saturday",
            date: "Nov 28",
            time: "09:05 – 15:12",
            stops: 12,
            distance: "41.2 km",
            earnings: "€102.40"
        )
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    eyebrow: "Your activity",
                    title: "History",
                    trailingIcon: "calendar"
                )

                SearchBarPlaceholder()

                HStack(spacing: 8) {
                    FilterChip(title: "All", isSelected: true)
                    FilterChip(title: "Completed")
                    FilterChip(title: "Cancelled")
                    Spacer(minLength: 0)
                }

                HistorySectionHeader(
                    title: "December",
                    summary: "44 deliveries · €369.30"
                )

                HistoryGroup(days: decemberDays)

                HistorySectionHeader(
                    title: "November",
                    summary: "84 deliveries · €1,284.20"
                )

                HistoryGroup(days: novemberDays)

                Text("More history will appear here")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
    }
}

// MARK: - Models

private struct HistoryDay: Identifiable {
    let id = UUID()
    let day: String
    let date: String
    let time: String
    let stops: Int
    let distance: String
    let earnings: String
    var isToday = false
}

// MARK: - Sections

private struct HistorySectionHeader: View {
    let title: String
    let summary: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)

            Spacer()

            Text(summary)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .padding(.top, 2)
    }
}

private struct HistoryGroup: View {
    let days: [HistoryDay]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                HistoryDayRow(day: day)

                if index < days.count - 1 {
                    Hairline()
                        .padding(.leading, 96)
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

private struct HistoryDayRow: View {
    let day: HistoryDay

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(day.day)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(day.isToday ? AppTheme.green : AppTheme.textPrimary)

                Text(day.date)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textSecondary)

                Text(day.time)
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }
            .frame(width: 84, alignment: .leading)

            Capsule()
                .fill(day.isToday ? AppTheme.green : AppTheme.border)
                .frame(width: 2, height: 46)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Label("\(day.stops) stops", systemImage: "shippingbox")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textSecondary)

                    Spacer(minLength: 4)

                    Text(day.earnings)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.amber)
                }

                HStack(spacing: 8) {
                    Label(day.distance, systemImage: "road.lanes")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)

                    Spacer(minLength: 4)

                    Text(day.isToday ? "In progress" : "Completed")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(day.isToday ? AppTheme.green : AppTheme.textTertiary)
                }
            }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Preview

#Preview {
    HistoryView()
        .background(AppTheme.background)
        .preferredColorScheme(.dark)
}
