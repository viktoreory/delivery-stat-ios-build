import SwiftUI

struct StatisticsView: View {
    private let weeklyValues: [Double] = [12, 18, 16, 9, 14, 10, 17]
    private let weeklyLabels = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(
                    eyebrow: "This week",
                    title: "Statistics",
                    trailingIcon: "chart.bar.xaxis"
                )

                PeriodSelector()

                HStack(spacing: 10) {
                    MetricTile(
                        title: "Distance",
                        value: "412.8",
                        caption: "km this week",
                        icon: "road.lanes",
                        tint: AppTheme.green
                    )

                    MetricTile(
                        title: "Deliveries",
                        value: "96",
                        caption: "packages",
                        icon: "shippingbox.fill",
                        tint: AppTheme.green
                    )

                    MetricTile(
                        title: "Earnings",
                        value: "€4,350",
                        caption: "this week",
                        icon: "eurosign.circle.fill",
                        tint: AppTheme.amber
                    )
                }

                WeeklyChartCard(values: weeklyValues, labels: weeklyLabels)

                PerformanceCard()

                TopDaysCard()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
    }
}

// MARK: - Period selector

private struct PeriodSelector: View {
    private let periods = ["Week", "Month", "Year"]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(periods, id: \.self) { period in
                Text(period)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(period == "Week" ? AppTheme.background : AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if period == "Week" {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AppTheme.amber)
                        }
                    }
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.border.opacity(0.75), lineWidth: 1)
        )
        .accessibilityLabel("Statistics period placeholder")
    }
}

// MARK: - Weekly chart

private struct WeeklyChartCard: View {
    let values: [Double]
    let labels: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Daily deliveries")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("Average 13.7 per day")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer(minLength: 8)

                StatusBadge(text: "+12%", tint: AppTheme.green, icon: "arrow.up.right")
            }

            DailyBarChart(values: values, labels: labels)
        }
        .cardSurface()
    }
}

private struct DailyBarChart: View {
    let values: [Double]
    let labels: [String]

    private var maxValue: Double {
        values.max() ?? 1
    }

    var body: some View {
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
                    ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                        VStack(spacing: 6) {
                            Text("\(Int(value))")
                                .font(.system(size: 9, weight: .semibold, design: .rounded))
                                .foregroundStyle(
                                    index == values.count - 1
                                        ? AppTheme.amber
                                        : AppTheme.textTertiary
                                )

                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: index == values.count - 1
                                            ? [AppTheme.amber, AppTheme.amberDeep]
                                            : [AppTheme.green, AppTheme.greenDeep],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(height: barHeight(for: value))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 154, alignment: .bottom)
            }
            .frame(height: 154)

            HStack(spacing: 8) {
                ForEach(Array(labels.enumerated()), id: \.offset) { _, label in
                    Text(label)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityLabel("Weekly deliveries bar chart placeholder")
    }

    private func barHeight(for value: Double) -> CGFloat {
        let ratio = value / maxValue
        return max(10, CGFloat(ratio) * 128)
    }
}

// MARK: - Performance

private struct PerformanceCard: View {
    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(AppTheme.surfaceRaised, lineWidth: 10)

                Circle()
                    .trim(from: 0, to: 0.94)
                    .stroke(
                        LinearGradient(
                            colors: [AppTheme.green, AppTheme.greenDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 0) {
                    Text("94%")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("on time")
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }
            }
            .frame(width: 88, height: 88)

            VStack(alignment: .leading, spacing: 7) {
                Text("Performance")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("A strong week so far. Keep your acceptance rate above 85% to stay on track.")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    StatusBadge(text: "88% accepted", tint: AppTheme.amber)
                    StatusBadge(text: "4.9 rating", tint: AppTheme.green, icon: "star.fill")
                }
            }

            Spacer(minLength: 0)
        }
        .cardSurface()
    }
}

// MARK: - Top days

private struct TopDaysCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Top days")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer()

                Text("DELIVERIES")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(AppTheme.textTertiary)
            }

            VStack(spacing: 0) {
                TopDayRow(
                    rank: 1,
                    day: "Tuesday",
                    date: "Dec 1",
                    deliveries: 18,
                    earnings: "€148.60"
                )

                Hairline()

                TopDayRow(
                    rank: 2,
                    day: "Wednesday",
                    date: "Dec 2",
                    deliveries: 16,
                    earnings: "€132.40"
                )

                Hairline()

                TopDayRow(
                    rank: 3,
                    day: "Friday",
                    date: "Dec 4",
                    deliveries: 14,
                    earnings: "€115.80"
                )
            }
        }
        .cardSurface(padding: 16)
    }
}

private struct TopDayRow: View {
    let rank: Int
    let day: String
    let date: String
    let deliveries: Int
    let earnings: String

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
                Text(day)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text(date)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(deliveries)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text(earnings)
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
        .background(AppTheme.background)
        .preferredColorScheme(.dark)
}
