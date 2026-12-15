import SwiftUI

// MARK: - Sync status bubble

/// Faint status bubble shown at the top of the main app on a cold launch.
///
/// The unsigned-in case is not an error: the app is fully usable without an
/// account, so it gets a neutral "local mode" message instead of a red
/// "sign-in failed" one (#28).
struct SyncStatusBubble: View {
    let isSignedIn: Bool
    let onTap: @MainActor () -> Void

    private var tint: Color { isSignedIn ? AppTheme.green : AppTheme.amber }
    private var icon: String { isSignedIn ? "checkmark.circle.fill" : "icloud.slash" }

    private var title: String {
        if isSignedIn {
            return "Sikeres bejelentkezés! Mentés és szinkronizálás aktív! ✅"
        }
        return "Helyi mód – az adatok ezen az eszközön vannak 🔒"
    }

    private var detail: String {
        "Ha felhőben is szeretnéd menteni, jelentkezz be: Beállítások → Felhasználó → Bejelentkezés."
    }

    private var accessibilityText: String {
        if isSignedIn {
            return "Sikeres bejelentkezés. Mentés és szinkronizálás aktív."
        }
        return "Helyi mód. Az adatok ezen az eszközön vannak, felhőmentés nincs bekapcsolva. Jelentkezz be a Beállítások, Felhasználó menüpontban."
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: false, vertical: true)

                if !isSignedIn {
                    Text(detail)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.amber.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(tint.opacity(0.14))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(tint.opacity(0.38), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        AppBackground()
        VStack(spacing: 16) {
            SyncStatusBubble(isSignedIn: true) {}
            SyncStatusBubble(isSignedIn: false) {}
        }
        .padding()
    }
    .preferredColorScheme(.dark)
}
