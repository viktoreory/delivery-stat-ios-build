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
}
