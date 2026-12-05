import SwiftUI

struct SettingsView: View {
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(
                    eyebrow: "Make it yours",
                    title: "Settings",
                    trailingIcon: "gearshape"
                )

                ProfileCard()

                SettingsGroup(title: "Delivery") {
                    SettingsRow(
                        icon: "bicycle",
                        title: "Vehicle",
                        detail: "Delivery profile",
                        value: "E-bike",
                        tint: AppTheme.amber
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "clock.fill",
                        title: "Working hours",
                        detail: "Your usual availability",
                        value: "08:00 – 18:00",
                        tint: AppTheme.green
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "map.fill",
                        title: "Service area",
                        detail: "Where you accept offers",
                        value: "Central",
                        tint: AppTheme.green
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "creditcard.fill",
                        title: "Payout account",
                        detail: "Weekly payout",
                        value: "•••• 4821",
                        tint: AppTheme.amber
                    )
                }

                SettingsGroup(title: "Preferences") {
                    SettingsRow(
                        icon: "bell.fill",
                        title: "Notifications",
                        detail: "New offers and route updates",
                        value: "On",
                        tint: AppTheme.amber
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "speaker.wave.2.fill",
                        title: "Sound & haptics",
                        detail: "Feedback for key actions",
                        value: "On",
                        tint: AppTheme.green
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "moon.fill",
                        title: "Appearance",
                        detail: "Dark-grey theme",
                        value: "Dark",
                        tint: AppTheme.green
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "ruler.fill",
                        title: "Units",
                        detail: "Distance and currency",
                        value: "km · EUR",
                        tint: AppTheme.amber
                    )

                    Hairline()
                        .padding(.leading, 47)

                    HStack(spacing: 13) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.green)
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(AppTheme.green.opacity(0.12))
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Auto-accept offers")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(AppTheme.textPrimary)

                            Text("Placeholder preference")
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(AppTheme.textTertiary)
                        }

                        Spacer()

                        StaticSwitch(isOn: false)
                    }
                    .padding(.vertical, 9)
                }

                SettingsGroup(title: "Support") {
                    SettingsRow(
                        icon: "questionmark.circle.fill",
                        title: "Help center",
                        detail: "FAQ and contact",
                        tint: AppTheme.green
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "lock.fill",
                        title: "Privacy & data",
                        detail: "How your data is handled",
                        tint: AppTheme.amber
                    )

                    Hairline()
                        .padding(.leading, 47)

                    SettingsRow(
                        icon: "info.circle.fill",
                        title: "About DeliveryStat",
                        detail: "Template placeholder",
                        value: "1.0",
                        tint: AppTheme.green
                    )
                }

                Text("Template settings · No actions connected")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
    }
}

// MARK: - Profile

private struct ProfileCard: View {
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [AppTheme.green, AppTheme.greenDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                Circle()
                    .stroke(Color.white.opacity(0.14), lineWidth: 1)

                Text("AD")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.background)
            }
            .frame(width: 58, height: 58)

            VStack(alignment: .leading, spacing: 5) {
                Text("Alex Driver")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("Courier · Central district")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)

                StatusBadge(text: "Pro driver", tint: AppTheme.amber, icon: "bolt.fill")
            }

            Spacer(minLength: 6)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .cardSurface()
    }
}

// MARK: - Group

private struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(AppTheme.textTertiary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                content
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
}

// MARK: - Preview

#Preview {
    SettingsView()
        .background(AppTheme.background)
        .preferredColorScheme(.dark)
}
