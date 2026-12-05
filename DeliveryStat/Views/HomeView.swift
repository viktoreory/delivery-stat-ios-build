import SwiftUI

struct HomeView: View {
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(
                    eyebrow: "Saturday, 5 December",
                    title: "Home",
                    trailingIcon: "bell"
                )

                RoutePreviewCard()

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "Delivery offers", detail: "3 nearby")

                    HStack(spacing: 12) {
                        OfferCard(
                            icon: "shippingbox.fill",
                            value: "3",
                            title: "Open offers",
                            subtitle: "Within 2.5 km",
                            tint: AppTheme.amber
                        )

                        OfferCard(
                            icon: "bicycle",
                            value: "#4821",
                            title: "Active delivery",
                            subtitle: "On the way",
                            tint: AppTheme.green
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(title: "Today at a glance", detail: "On track")

                    TodaySummaryCard()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
    }
}

// MARK: - Route preview

private struct RoutePreviewCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "map.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.green)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(AppTheme.green.opacity(0.12))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("Today's route")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("4 stops · 2h 14m remaining")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer(minLength: 8)

                StatusBadge(
                    text: "Live preview",
                    tint: AppTheme.amber,
                    icon: "dot.radiowaves.left.and.right"
                )
            }

            ZStack(alignment: .bottom) {
                RouteMapPlaceholder()
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                HStack(spacing: 12) {
                    RouteStopBadge(
                        icon: "flag.fill",
                        label: "Start",
                        value: "Warehouse",
                        tint: AppTheme.green
                    )

                    Spacer(minLength: 0)

                    RouteStopBadge(
                        icon: "bicycle",
                        label: "Next stop",
                        value: "12 min",
                        tint: AppTheme.amber
                    )
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(AppTheme.background.opacity(0.88))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.border.opacity(0.8), lineWidth: 1)
                )
                .padding(10)
            }
        }
        .cardSurface(padding: 16)
    }
}

private struct RouteMapPlaceholder: View {
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size

            let route = Path { path in
                path.move(to: point(0.14, 0.60, in: size))
                path.addCurve(
                    to: point(0.35, 0.53, in: size),
                    control1: point(0.21, 0.50, in: size),
                    control2: point(0.26, 0.59, in: size)
                )
                path.addCurve(
                    to: point(0.56, 0.41, in: size),
                    control1: point(0.47, 0.52, in: size),
                    control2: point(0.47, 0.44, in: size)
                )
                path.addCurve(
                    to: point(0.83, 0.29, in: size),
                    control1: point(0.68, 0.36, in: size),
                    control2: point(0.72, 0.25, in: size)
                )
            }

            ZStack {
                LinearGradient(
                    colors: [Color(hex: 0x1D2B1E), Color(hex: 0x252E22), Color(hex: 0x171B15)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                MapGrid()

                Path { path in
                    path.move(to: point(0.48, 0.0, in: size))
                    path.addCurve(
                        to: point(0.35, 1.0, in: size),
                        control1: point(0.67, 0.30, in: size),
                        control2: point(0.22, 0.66, in: size)
                    )
                    path.addLine(to: point(0.58, 1.0, in: size))
                    path.addCurve(
                        to: point(0.67, 0.0, in: size),
                        control1: point(0.40, 0.62, in: size),
                        control2: point(0.82, 0.31, in: size)
                    )
                    path.closeSubpath()
                }
                .fill(AppTheme.green.opacity(0.055))

                route
                    .stroke(
                        AppTheme.green.opacity(0.18),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round, lineJoin: .round)
                    )

                route
                    .stroke(
                        AppTheme.green,
                        style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                    )

                MapPin(icon: "shippingbox.fill", tint: AppTheme.amber)
                    .position(point(0.14, 0.60, in: size))

                MapPin(icon: "bicycle", tint: AppTheme.green, isActive: true)
                    .position(point(0.56, 0.41, in: size))

                MapPin(icon: "house.fill", tint: AppTheme.green)
                    .position(point(0.83, 0.29, in: size))

                VStack {
                    HStack {
                        Text("CITY CENTER")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .tracking(1.4)
                            .foregroundStyle(AppTheme.textSecondary.opacity(0.75))

                        Spacer()

                        Text("LIVE")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .tracking(1)
                            .foregroundStyle(AppTheme.green)
                    }

                    Spacer()
                }
                .padding(12)
            }
        }
        .accessibilityLabel("Stylized route map placeholder")
    }

    private func point(_ x: CGFloat, _ y: CGFloat, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width * x, y: size.height * y)
    }
}

private struct MapGrid: View {
    var body: some View {
        Canvas { context, size in
            var grid = Path()

            for x in stride(from: 0, through: size.width, by: 38) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }

            for y in stride(from: 0, through: size.height, by: 38) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }

            context.stroke(
                grid,
                with: .color(Color.white.opacity(0.045)),
                lineWidth: 1
            )

            var mainRoad = Path()
            mainRoad.move(to: CGPoint(x: 0, y: size.height * 0.34))
            mainRoad.addCurve(
                to: CGPoint(x: size.width, y: size.height * 0.63),
                control1: CGPoint(x: size.width * 0.34, y: size.height * 0.20),
                control2: CGPoint(x: size.width * 0.62, y: size.height * 0.82)
            )
            context.stroke(
                mainRoad,
                with: .color(Color.white.opacity(0.055)),
                lineWidth: 8
            )

            var sideRoad = Path()
            sideRoad.move(to: CGPoint(x: size.width * 0.72, y: 0))
            sideRoad.addLine(to: CGPoint(x: size.width * 0.52, y: size.height))
            context.stroke(
                sideRoad,
                with: .color(Color.white.opacity(0.04)),
                lineWidth: 5
            )
        }
    }
}

private struct MapPin: View {
    let icon: String
    let tint: Color
    var isActive = false

    var body: some View {
        ZStack {
            Circle()
                .fill(tint.opacity(0.16))
                .frame(width: isActive ? 48 : 42, height: isActive ? 48 : 42)

            Circle()
                .fill(AppTheme.background)
                .frame(width: 32, height: 32)
                .overlay(Circle().stroke(tint, lineWidth: 2))

            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
        }
        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
    }
}

private struct RouteStopBadge: View {
    let icon: String
    let label: String
    let value: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)

            VStack(alignment: .leading, spacing: 1) {
                Text(label.uppercased())
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(AppTheme.textTertiary)

                Text(value)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)
            }
        }
    }
}

// MARK: - Offers

private struct OfferCard: View {
    let icon: String
    let value: String
    let title: String
    let subtitle: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(tint.opacity(0.12))
                    )

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.textTertiary)
            }

            Text(value)
                .font(.system(size: 25, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text(subtitle)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 146, alignment: .leading)
        .cardSurface(cornerRadius: 20, padding: 14)
    }
}

// MARK: - Today summary

private struct TodaySummaryCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Daily goal")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("4 more deliveries to reach your target")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer(minLength: 8)

                StatusBadge(text: "75%", tint: AppTheme.green, icon: "arrow.up.right")
            }

            HStack(spacing: 12) {
                SummaryMetric(value: "€86.40", label: "Earnings", tint: AppTheme.amber)
                MetricSeparator()
                SummaryMetric(value: "12", label: "Deliveries", tint: AppTheme.green)
                MetricSeparator()
                SummaryMetric(value: "47 km", label: "Distance", tint: AppTheme.green)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(AppTheme.surfaceRaised)

                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [AppTheme.green, AppTheme.greenDeep],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(8, proxy.size.width * 0.75))
                }
            }
            .frame(height: 8)

            HStack {
                Text("Goal: 16 deliveries")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)

                Spacer()

                Text("12 / 16")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .cardSurface()
    }
}

private struct SummaryMetric: View {
    let value: String
    let label: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(label)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MetricSeparator: View {
    var body: some View {
        Rectangle()
            .fill(AppTheme.border.opacity(0.8))
            .frame(width: 1, height: 34)
    }
}

// MARK: - Preview

#Preview {
    HomeView()
        .background(AppTheme.background)
        .preferredColorScheme(.dark)
}
