import SwiftUI

// MARK: - Offline warning

struct OfflineWarningSheet: View {
    let onSignIn: @MainActor () -> Void
    let onSkip: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "icloud.slash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.danger)
                    .frame(width: 38, height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.danger.opacity(0.13))
                    )

                Text("Bejelentkezés nélkül folytatod?")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer(minLength: 0)
            }

            Text("A műszakok, útvonalak és bevételek csak ezen az eszközön lesznek tárolva. Ha elveszíted az eszközt, törlöd az appot, újratelepíted, vagy adathiba történik, az adatok nem állíthatók vissza. Később a Beállításokban bármikor bejelentkezhetsz, és a helyi adataid feltölthetők lesznek.")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 9) {
                Button {
                    dismiss()
                    onSignIn()
                } label: {
                    Text("Inkább bejelentkezem ✅")
                }
                .buttonStyle(GlassWideButtonStyle(tint: AppTheme.green))

                Button {
                    dismiss()
                    onSkip()
                } label: {
                    Text("Bejelentkezés kihagyása 🚫")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(AppTheme.danger.opacity(0.09))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(AppTheme.danger.opacity(0.28), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .background(AppBackground())
        .presentationDetents([.height(360)])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.background)
    }
}

// MARK: - Preview

#Preview {
    OfflineWarningSheet(onSignIn: {}, onSkip: {})
        .preferredColorScheme(.dark)
}
