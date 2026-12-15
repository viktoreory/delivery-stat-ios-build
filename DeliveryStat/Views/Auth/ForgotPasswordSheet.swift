import SwiftUI
import UIKit

// MARK: - Forgot password

struct ForgotPasswordSheet: View {
    static let supportEmail = "viktor.eory@protonmail.com"

    @Environment(\.dismiss) private var dismiss
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "key.horizontal.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.amber)
                    .frame(width: 38, height: 38)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.amber.opacity(0.13))
                    )

                Text("Elfelejtett jelszó")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Spacer(minLength: 0)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(AppTheme.textTertiary)
                        .frame(width: 28, height: 28)
                        .background(
                            Circle()
                                .fill(.ultraThinMaterial)
                                .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bezárás")
            }

            Text("Az 1.0-ban az automata jelszó-visszaállítás még nem elérhető! Írj a 'viktor.eory@protonmail.com' címre a regisztrált emailcímedről és segítünk manuálisan új jelszót beállítani. 🔐\n\nFIGYELEM! Új regisztráció csak másik emailcímmel lehetséges és a korábbi fiók műszakjait nem áll módunkban áthelyezni!")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                UIPasteboard.general.string = Self.supportEmail
                withAnimation(.easeOut(duration: 0.2)) { didCopy = true }
            } label: {
                Label(didCopy ? "Email cím másolva ✅" : "Email cím másolása", systemImage: "doc.on.doc.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.green)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(GlassBackground(cornerRadius: 16, tint: AppTheme.green))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(AppTheme.green.opacity(0.35), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            Button {
                dismiss()
            } label: {
                Text("Bezárás")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
            }
            .buttonStyle(.plain)
        }
        .padding(20)
        .background(AppBackground())
        .presentationDetents([.height(430)])
        .presentationDragIndicator(.visible)
        .presentationBackground(AppTheme.background)
    }
}

// MARK: - Preview

#Preview {
    ForgotPasswordSheet()
        .preferredColorScheme(.dark)
}
