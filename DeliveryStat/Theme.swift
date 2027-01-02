import SwiftUI

// MARK: - Palette

enum AppTheme {
    static let background = Color(hex: 0x111310)
    static let backgroundSoft = Color(hex: 0x171A15)
    static let surface = Color(hex: 0x1C201A)
    static let surfaceRaised = Color(hex: 0x252A22)
    static let border = Color(hex: 0x343A30)

    static let green = Color(hex: 0x9BD44A)
    static let greenDeep = Color(hex: 0x5B8D2C)
    static let amber = Color(hex: 0xF0B44A)
    static let amberDeep = Color(hex: 0xA56E1C)

    static let textPrimary = Color(hex: 0xF5F7F1)
    static let textSecondary = Color(hex: 0xA5AC9D)
    static let textTertiary = Color(hex: 0x6F786A)
    static let danger = Color(hex: 0xE47867)

    static let cornerRadius: CGFloat = 24
}

// MARK: - Layout

enum AppLayout {
    /// Space to reserve at the bottom of full-screen overlays so their content
    /// clears the floating glass tab bar.
    static let floatingTabBarClearance: CGFloat = 84
    /// Bottom padding for scroll views so the last row can scroll above the
    /// floating tab bar.
    static let scrollBottomInset: CGFloat = 112
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let red = Double((hex >> 16) & 0xFF) / 255
        let green = Double((hex >> 8) & 0xFF) / 255
        let blue = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }
}

// MARK: - Order accents

extension OrderKind {
    /// Amber for pickups, lime for completed drop-offs.
    var tint: Color {
        switch self {
        case .pickup: return AppTheme.amber
        case .dropoff: return AppTheme.green
        }
    }

    var pinIcon: String {
        switch self {
        case .pickup: return "mappin.and.ellipse"
        case .dropoff: return "mappin.circle.fill"
        }
    }
}

// MARK: - Hungarian formatting

enum AppFormat {
    static let locale = Locale(identifier: "hu_HU")
    static let timeZone = TimeZone(identifier: "Europe/Budapest") ?? .current

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        return calendar
    }

    // MARK: Cached formatters (#30)

    // The history list formats several values per row, so building a
    // `DateFormatter`/`NumberFormatter` for every call showed up as scroll
    // hiccups. These instances are created once, and the app formats on the
    // main thread only.
    private static let kilometerFormatter = makeNumberFormatter {
        $0.minimumFractionDigits = 1
        $0.maximumFractionDigits = 1
    }
    private static let moneyFormatter = makeNumberFormatter {
        $0.maximumFractionDigits = 0
    }
    private static let hourRateFormatter = makeNumberFormatter {
        $0.minimumFractionDigits = 0
        $0.maximumFractionDigits = 1
    }

    private static let timeFormatter = makeDateFormatter("HH:mm")
    private static let dateTimeFormatter = makeDateFormatter("yyyy. MMMM d., HH:mm:ss")
    private static let clockFormatter = makeDateFormatter("HH:mm:ss")
    private static let dayMonthFormatter = makeDateFormatter("MMM d.")
    private static let weekdayFormatter = makeDateFormatter("EEEE")
    private static let monthYearFormatter = makeDateFormatter("yyyy. MMMM")
    private static let fullDateFormatter = makeDateFormatter("yyyy. MMMM d., EEEE")
    private static let weekdayLetterFormatter = makeDateFormatter("EEE")

    private static func makeDateFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    private static func makeNumberFormatter(
        _ configure: (NumberFormatter) -> Void
    ) -> NumberFormatter {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        configure(formatter)
        return formatter
    }

    static func km(_ meters: Double) -> String {
        let value = kilometerFormatter.string(from: NSNumber(value: meters / 1000)) ?? "0"
        return "\(value) km"
    }

    static func money(_ value: Int) -> String {
        "\(grouped(value)) Ft"
    }

    /// Grouped digits without the currency suffix, e.g. 1 234. Shared with the
    /// payout field so both group the same way (#38).
    static func grouped(_ value: Int) -> String {
        moneyFormatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    static func duration(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int(interval / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60

        if hours > 0 {
            return "\(hours) ó \(minutes) p"
        }
        return "\(minutes) p"
    }

    static func shortDuration(_ interval: TimeInterval) -> String {
        let totalMinutes = max(0, Int(interval / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return String(format: "%d:%02d", hours, minutes)
    }

    /// Live elapsed time during recording, e.g. 01:24:09.
    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
    }

    static func time(_ date: Date) -> String {
        timeFormatter.string(from: date)
    }

    /// Exact timestamp in Hungary local time, including seconds.
    static func hungaryDateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    static func hungaryTime(_ date: Date) -> String {
        clockFormatter.string(from: date)
    }

    static func coordinate(_ coordinate: Coordinate) -> String {
        String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
    }

    static func dayMonth(_ date: Date) -> String {
        dayMonthFormatter.string(from: date)
    }

    static func weekday(_ date: Date) -> String {
        weekdayFormatter.string(from: date).capitalized
    }

    static func monthYear(_ date: Date) -> String {
        monthYearFormatter.string(from: date).capitalized
    }

    static func fullDate(_ date: Date) -> String {
        fullDateFormatter.string(from: date).capitalized
    }

    static func weekdayLetter(_ date: Date) -> String {
        weekdayLetterFormatter.string(from: date).capitalized
    }

    static func hour(_ value: Double) -> String {
        let number = hourRateFormatter.string(from: NSNumber(value: value)) ?? "0"
        return "\(number) Ft/ó"
    }
}

// MARK: - Background

struct AppBackground: View {
    var body: some View {
        ZStack {
            AppTheme.background.ignoresSafeArea()

            RadialGradient(
                colors: [AppTheme.green.opacity(0.09), .clear],
                center: .topTrailing,
                startRadius: 20,
                endRadius: 420
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [AppTheme.amber.opacity(0.06), .clear],
                center: .bottomLeading,
                startRadius: 10,
                endRadius: 340
            )
            .ignoresSafeArea()
        }
    }
}

// MARK: - Reusable surface

extension View {
    func cardSurface(
        cornerRadius: CGFloat = AppTheme.cornerRadius,
        padding: CGFloat = 18
    ) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppTheme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(AppTheme.border.opacity(0.75), lineWidth: 1)
            )
    }

    /// Native Liquid Glass surface.
    func glassSurface(
        cornerRadius: CGFloat = 22,
        tint: Color = AppTheme.green
    ) -> some View {
        self.glassEffect(
            .regular.tint(tint),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
    }

    /// Native Liquid Glass circle for compact icon controls and map pins.
    func glassCircle(
        tint: Color = AppTheme.green,
        interactive: Bool = false
    ) -> some View {
        self.glassEffect(
            interactive ? .regular.tint(tint).interactive() : .regular.tint(tint),
            in: Circle()
        )
    }

    /// Native Liquid Glass capsule for slider tracks and similar controls.
    func glassCapsule(
        tint: Color = AppTheme.green,
        interactive: Bool = false
    ) -> some View {
        self.glassEffect(
            interactive ? .regular.tint(tint).interactive() : .regular.tint(tint),
            in: Capsule(style: .continuous)
        )
    }
}

// MARK: - Liquid Glass style

/// Native Liquid Glass background for labels, chips and other surfaces that
/// apply their glass through `.background(...)`.
struct GlassBackground: View {
    var cornerRadius: CGFloat = 22
    var tint: Color = AppTheme.green
    var interactive: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.clear
            .glassEffect(glass, in: shape)
    }

    private var glass: Glass {
        interactive ? .regular.tint(tint).interactive() : .regular.tint(tint)
    }
}

struct GlassWideButtonStyle: ButtonStyle {
    var tint: Color = AppTheme.green

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .glassEffect(
                .regular.tint(tint).interactive(),
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(tint.opacity(0.35), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct GlassCardButtonStyle: ButtonStyle {
    var tint: Color = AppTheme.green

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .glassEffect(
                .regular.tint(tint).interactive(),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(tint.opacity(0.30), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
