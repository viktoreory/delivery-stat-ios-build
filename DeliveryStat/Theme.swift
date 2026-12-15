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

    static func km(_ meters: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        let value = formatter.string(from: NSNumber(value: meters / 1000)) ?? "0"
        return "\(value) km"
    }

    static func money(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        let number = formatter.string(from: NSNumber(value: value)) ?? "0"
        return "\(number) Ft"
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
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// Exact timestamp in Hungary local time, including seconds.
    static func hungaryDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy. MMMM d., HH:mm:ss"
        return formatter.string(from: date)
    }

    static func hungaryTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    static func coordinate(_ coordinate: Coordinate) -> String {
        String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
    }

    static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d."
        return formatter.string(from: date)
    }

    static func weekday(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date).capitalized
    }

    static func monthYear(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy. MMMM"
        return formatter.string(from: date).capitalized
    }

    static func fullDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy. MMMM d., EEEE"
        return formatter.string(from: date).capitalized
    }

    static func weekdayLetter(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEE"
        return formatter.string(from: date).capitalized
    }

    static func hour(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        let number = formatter.string(from: NSNumber(value: value)) ?? "0"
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

    /// Liquid Glass-style material built with public iOS 17 APIs.
    func glassSurface(
        cornerRadius: CGFloat = 22,
        tint: Color = AppTheme.green
    ) -> some View {
        self
            .background(
                GlassBackground(cornerRadius: cornerRadius, tint: tint)
            )
    }
}

// MARK: - Liquid Glass style

struct GlassBackground: View {
    var cornerRadius: CGFloat = 22
    var tint: Color = AppTheme.green

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        shape
            .fill(.ultraThinMaterial)
            .overlay(
                shape.fill(
                    LinearGradient(
                        colors: [
                            tint.opacity(0.16),
                            AppTheme.background.opacity(0.34)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.30),
                            tint.opacity(0.22),
                            Color.white.opacity(0.04)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .shadow(color: .black.opacity(0.34), radius: 18, y: 8)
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
            .background(GlassBackground(cornerRadius: 18, tint: tint))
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
            .background(GlassBackground(cornerRadius: 20, tint: tint))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(tint.opacity(0.30), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
