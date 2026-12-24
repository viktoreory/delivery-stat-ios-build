import AuthenticationServices
import SwiftUI
import UIKit

// MARK: - Auth

struct AuthView: View {
    enum Mode {
        case gate
        case settings
    }

    let mode: Mode
    var onFinished: @MainActor (Bool) -> Void = { _ in }

    @EnvironmentObject private var accountStore: AccountStore

    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isSignUp = false
    @State private var showPassword = false
    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var showOfflineWarning = false
    @State private var showForgotPassword = false
    @State private var showAppleUnavailableAlert = false
    @State private var failedAttempts = 0
    @State private var cooldownRemaining = 0
    @State private var cooldownTask: Task<Void, Never>?
    @State private var didFinish = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case email
        case password
        case confirmPassword
    }

    // Design constants from the final preview.
    private let contentWidth: CGFloat = 324
    private let actionWidth: CGFloat = 235
    private let actionHeight: CGFloat = 35
    private let actionRadius: CGFloat = 10.5
    private let fieldHeight: CGFloat = 45
    private let fieldRadius: CGFloat = 13.5

    private let loginGreen = Color(hex: 0x7FD44A)
    private let registerGreen = Color(hex: 0x7AD44A)
    private let forgotColor = Color(hex: 0x6F786A)

    private var isConfigured: Bool { accountStore.isConfigured }

    /// Flip to true once the Apple Developer "Sign in with Apple" capability is
    /// enabled and the Supabase Apple provider is configured again.
    private static let isAppleSignInAvailable = false

    private var isGoogleConfigured: Bool { SupabaseConfig.isGoogleConfigured }

    private var emailIssue: String? {
        guard !email.isEmpty else { return nil }
        return AuthValidator.emailError(email)
    }

    private var passwordIssue: String? {
        guard !password.isEmpty else { return nil }
        return AuthValidator.passwordError(password, isSignUp: isSignUp)
    }

    private var confirmationIssue: String? {
        guard isSignUp, !confirmPassword.isEmpty else { return nil }
        return AuthValidator.passwordConfirmationError(
            password: password,
            confirmation: confirmPassword
        )
    }

    private var canSubmit: Bool {
        isConfigured
            && !isBusy
            && cooldownRemaining == 0
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
            && emailIssue == nil
            && passwordIssue == nil
            && (!isSignUp || (!confirmPassword.isEmpty && confirmationIssue == nil))
    }

    private var topPadding: CGFloat {
        mode == .gate ? 80 : 24
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    brandLogo
                        .padding(.top, topPadding)

                    brandTitle
                        .padding(.top, 15)

                    modeTitle
                        .padding(.top, 2)

                    if !isConfigured {
                        notice(
                            "A felhőfiók nincs beállítva ebben a buildben. Az app bejelentkezés nélkül is teljesen használható.",
                            icon: "exclamationmark.triangle.fill",
                            tint: AppTheme.amber
                        )
                        .padding(.top, 12)
                    }

                    providerButtons
                        .padding(.top, 25)

                    authDivider
                        .padding(.top, 15)

                    emailField
                        .padding(.top, 15)

                    fieldIssue(emailIssue)

                    passwordField
                        .padding(.top, 10)

                    fieldIssue(passwordIssue)

                    if isSignUp {
                        confirmPasswordField
                            .padding(.top, 10)

                        fieldIssue(confirmationIssue)
                    }

                    forgotRow
                        .padding(.top, 5)

                    signInButton
                        .padding(.top, 10)

                    switchModeLink
                        .padding(.top, 12)

                    if let errorMessage {
                        notice(errorMessage, icon: "exclamationmark.triangle.fill", tint: AppTheme.danger)
                            .padding(.top, 12)
                    }

                    if cooldownRemaining > 0 {
                        Text("Túl sok hibás próba. Várj \(cooldownRemaining) másodpercet, majd próbáld újra.")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.amber)
                            .multilineTextAlignment(.center)
                            .padding(.top, 8)
                    }

                    if mode == .gate {
                        skipButton
                            .padding(.top, 20)
                    }

                    footerNote
                        .padding(.top, mode == .gate ? 10 : 20)

                    Color.clear
                        .frame(height: 40)
                }
                .frame(width: contentWidth)
                .frame(maxWidth: .infinity)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .ignoresSafeArea(edges: mode == .gate ? .top : [])
        .background(AppBackground())
        .preferredColorScheme(.dark)
        .overlay(alignment: .topTrailing) {
            if mode == .settings {
                closeButton
            }
        }
        .sheet(isPresented: $showOfflineWarning) {
            OfflineWarningSheet(
                // The sheet only closes; put the cursor in the e-mail field so
                // the button actually leads somewhere (#27). The short delay
                // lets SwiftUI restore the form behind the dismissing sheet.
                onSignIn: {
                    if isSignUp { isSignUp = false }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        focusedField = .email
                    }
                },
                onSkip: { finish(skipped: true) }
            )
        }
        .sheet(isPresented: $showForgotPassword) {
            ForgotPasswordSheet()
        }
        .alert("Az Apple bejelentkezés jelenleg nem elérhető", isPresented: $showAppleUnavailableAlert) {
            Button("Rendben", role: .cancel) {}
        } message: {
            Text("Ez a funkció egyelőre nem használható. Használj emailes vagy Google bejelentkezést.")
        }
        .onChange(of: accountStore.isSignedIn) { _, isSignedIn in
            if isSignedIn {
                finish(skipped: false)
            }
        }
        .onAppear {
            // Load the hCaptcha WebView while the user is still typing, so the
            // challenge opens promptly after tapping the sign-in button.
            CaptchaService.shared.prepare()
        }
        .onDisappear {
            cooldownTask?.cancel()
        }
    }

    // MARK: Brand

    private var brandLogo: some View {
        Image("AppLogo")
            .resizable()
            .scaledToFit()
            .frame(width: 100, height: 100)
            .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 23, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.32), radius: 18, y: 8)
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
    }

    private var brandTitle: some View {
        Text("DeliveryStat")
            .font(.system(size: 30, weight: .bold, design: .rounded))
            .foregroundStyle(AppTheme.textPrimary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
    }

    /// The click target says what the form does right now, so the primary
    /// button never has to be "the other one" after a mode change.
    private var modeTitle: some View {
        Text(isSignUp ? "Új fiók létrehozása" : "Bejelentkezés")
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(AppTheme.textSecondary)
            .frame(maxWidth: .infinity)
    }

    // MARK: Providers

    private var providerButtons: some View {
        VStack(spacing: 10) {
            AppleSignInButton(isEnabled: isConfigured && !isBusy) {
                signInWithApple()
            }

            // Hidden entirely when the Google client IDs are missing: an active
            // button that can only fail with "not configured" is worse than no
            // button at all.
            if isGoogleConfigured {
                Button {
                    signInWithGoogle()
                } label: {
                    HStack(spacing: 9) {
                        Image("GoogleLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 18)
                            .accessibilityHidden(true)

                        Text("Google")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 45)
                    .background(GlassBackground(cornerRadius: 13.5, tint: AppTheme.textPrimary))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13.5, style: .continuous)
                            .stroke(Color.white.opacity(0.20), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!isConfigured || isBusy)
                .opacity(isConfigured && !isBusy ? 1 : 0.55)
                .accessibilityLabel("Bejelentkezés Google fiókkal")
            }
        }
        .frame(width: contentWidth)
    }

    private var authDivider: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(AppTheme.border.opacity(0.8))
                .frame(height: 1)

            Text("VAGY")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .tracking(1.2)
                .foregroundStyle(AppTheme.textTertiary)

            Rectangle()
                .fill(AppTheme.border.opacity(0.8))
                .frame(height: 1)
        }
        .frame(width: contentWidth, height: 13)
    }

    // MARK: Fields

    private var emailField: some View {
        TextField("email@pelda.hu", text: $email)
            .textContentType(.username)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: .email)
            .submitLabel(.next)
            .onSubmit { focusedField = .password }
            .multilineTextAlignment(.center)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 14)
            .frame(width: contentWidth, height: fieldHeight)
            .background(
                RoundedRectangle(cornerRadius: fieldRadius, style: .continuous)
                    .fill(AppTheme.background.opacity(0.62))
            )
            .overlay(
                RoundedRectangle(cornerRadius: fieldRadius, style: .continuous)
                    .stroke(AppTheme.border, lineWidth: 1)
            )
    }

    private var passwordField: some View {
        ZStack(alignment: .trailing) {
            Group {
                if showPassword {
                    TextField("Jelszó", text: $password)
                } else {
                    SecureField("Jelszó", text: $password)
                }
            }
            .textContentType(isSignUp ? .newPassword : .password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: .password)
            .submitLabel(.go)
            .onSubmit { submitEmail() }
            .multilineTextAlignment(.center)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 44)

            Button {
                showPassword.toggle()
            } label: {
                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.textTertiary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 12)
            .accessibilityLabel(showPassword ? "Jelszó elrejtése" : "Jelszó megjelenítése")
        }
        .frame(width: contentWidth, height: fieldHeight)
        .background(
            RoundedRectangle(cornerRadius: fieldRadius, style: .continuous)
                .fill(AppTheme.background.opacity(0.62))
        )
        .overlay(
            RoundedRectangle(cornerRadius: fieldRadius, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }

    /// Second password field for sign-up: a typo here would lock the user out
    /// of an account that has no self-service password reset yet.
    private var confirmPasswordField: some View {
        SecureField("Jelszó újra", text: $confirmPassword)
            .textContentType(.newPassword)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: .confirmPassword)
            .submitLabel(.go)
            .onSubmit { submitEmail() }
            .multilineTextAlignment(.center)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 14)
            .frame(width: contentWidth, height: fieldHeight)
            .background(
                RoundedRectangle(cornerRadius: fieldRadius, style: .continuous)
                    .fill(AppTheme.background.opacity(0.62))
            )
            .overlay(
                RoundedRectangle(cornerRadius: fieldRadius, style: .continuous)
                    .stroke(confirmationIssue == nil ? AppTheme.border : AppTheme.danger.opacity(0.7), lineWidth: 1)
            )
    }

    @ViewBuilder
    private func fieldIssue(_ message: String?) -> some View {
        if let message {
            Text(message)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.danger)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: contentWidth - 24)
                .padding(.top, 5)
        }
    }

    private var forgotRow: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)

            if isSignUp {
                Text("Legalább 8 karaktert használj.")
                    .font(.system(size: 10, weight: .regular, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
            } else {
                Button {
                    showForgotPassword = true
                } label: {
                    Text("Elfelejtettem a jelszavam")
                        .font(.system(size: 10, weight: .regular, design: .rounded))
                        .foregroundStyle(forgotColor)
                        .underline()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.trailing, 15)
        .frame(width: contentWidth, height: 20)
    }

    // MARK: Actions

    /// The only primary action. It always submits the form – it never just
    /// flips a mode switch (the reported "register does nothing" bug).
    private var signInButton: some View {
        authActionButton(
            title: isSignUp ? "Fiók létrehozása" : "Bejelentkezés",
            tint: loginGreen,
            backgroundOpacity: 0.15,
            borderOpacity: 0.42,
            isLoading: isBusy,
            isEnabled: canSubmit
        ) {
            submitEmail()
        }
    }

    /// The mode switch is a text link, visually distinct from the submit
    /// button, so the two can never be confused or "swap places".
    private var switchModeLink: some View {
        Button {
            isSignUp.toggle()
            confirmPassword = ""
            errorMessage = nil
            focusedField = nil
        } label: {
            Text(isSignUp ? "Már van fiókod? Jelentkezz be" : "Még nincs fiókod? Regisztrálj")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(isSignUp ? loginGreen : registerGreen)
                .underline()
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    private var skipButton: some View {
        Button {
            showOfflineWarning = true
        } label: {
            Text("Folytatás bejelentkezés nélkül")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
                .underline()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(width: 200, height: 20)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private var footerNote: some View {
        Text("A bejelentkezés opcionális. Az adataid alapból az eszközön maradnak; a fiók csak a felhőmentést és a szinkronizálást kapcsolja be.")
            .font(.system(size: 10, weight: .regular, design: .rounded))
            .foregroundStyle(AppTheme.textTertiary)
            .multilineTextAlignment(.center)
            .lineSpacing(2)
            .frame(width: 180)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private var closeButton: some View {
        Button {
            finish(skipped: true)
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(AppTheme.textTertiary)
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                )
        }
        .buttonStyle(.plain)
        .padding(.top, 16)
        .padding(.trailing, 20)
        .accessibilityLabel("Bezárás")
    }

    private func authActionButton(
        title: String,
        tint: Color,
        backgroundOpacity: Double,
        borderOpacity: Double,
        isLoading: Bool = false,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .tint(tint)
                }

                Text(title)
            }
            .font(.system(size: 15, weight: .heavy, design: .rounded))
            .foregroundStyle(tint)
            .frame(width: actionWidth, height: actionHeight)
            .background(
                RoundedRectangle(cornerRadius: actionRadius, style: .continuous)
                    .fill(tint.opacity(backgroundOpacity))
            )
            .overlay(
                RoundedRectangle(cornerRadius: actionRadius, style: .continuous)
                    .stroke(tint.opacity(borderOpacity), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.55)
        .frame(maxWidth: .infinity)
    }

    // MARK: Notice

    private func notice(_ text: String, icon: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)

            Text(text)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(tint.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(tint.opacity(0.25), lineWidth: 1)
        )
    }

    // MARK: Auth actions

    @MainActor
    private func submitEmail() {
        guard isConfigured else {
            errorMessage = "A felhőfiók nincs beállítva ebben a buildben."
            return
        }

        // Keyboard "Go" on an invalid field still lands here: say what is wrong
        // instead of silently doing nothing.
        guard canSubmit else {
            errorMessage = emailIssue ?? passwordIssue ?? confirmationIssue
                ?? "Várj egy pillanatot, majd próbáld újra."
            return
        }

        focusedField = nil
        isBusy = true
        errorMessage = nil

        Task {
            defer { isBusy = false }

            do {
                let captchaToken = try await CaptchaService.shared.token()

                if isSignUp {
                    try await accountStore.signUp(
                        email: email,
                        password: password,
                        captchaToken: captchaToken
                    )
                } else {
                    try await accountStore.signIn(
                        email: email,
                        password: password,
                        captchaToken: captchaToken
                    )
                }

                failedAttempts = 0

                // Success means "a session exists", not "the call didn't throw".
                guard accountStore.isSignedIn else {
                    errorMessage = "A bejelentkezés nem fejeződött be. Próbáld újra."
                    return
                }

                finish(skipped: false)
            } catch {
                failedAttempts += 1
                errorMessage = AccountStore.message(for: error)

                if failedAttempts >= 3 {
                    startCooldown()
                }
            }
        }
    }

    @MainActor
    private func signInWithApple() {
        // Sign in with Apple is not configured yet (Apple Developer capability
        // and the Supabase Apple provider are off). Keep the button tappable,
        // but only explain that the feature is unavailable instead of starting
        // a flow that would fail.
        guard Self.isAppleSignInAvailable else {
            showAppleUnavailableAlert = true
            return
        }

        guard isConfigured, !isBusy else { return }

        isBusy = true
        errorMessage = nil

        Task {
            defer { isBusy = false }

            do {
                let coordinator = AppleSignInCoordinator()
                let result = try await coordinator.signIn()
                try await accountStore.signInWithApple(
                    idToken: result.idToken,
                    nonce: result.nonce
                )

                guard accountStore.isSignedIn else {
                    errorMessage = "Az Apple bejelentkezés nem fejeződött be. Próbáld újra."
                    return
                }

                finish(skipped: false)
            } catch let error as AppleSignInError {
                if case .cancelled = error { return }
                errorMessage = error.localizedDescription
            } catch {
                if let authError = error as? ASAuthorizationError, authError.code == .canceled {
                    return
                }
                errorMessage = AccountStore.message(for: error)
            }
        }
    }

    @MainActor
    private func signInWithGoogle() {
        guard isConfigured, !isBusy else { return }

        isBusy = true
        errorMessage = nil

        Task {
            defer { isBusy = false }

            do {
                let credentials = try await GoogleSignInCoordinator.signIn()
                try await accountStore.signInWithGoogle(
                    idToken: credentials.idToken,
                    accessToken: credentials.accessToken
                )

                guard accountStore.isSignedIn else {
                    errorMessage = "A Google bejelentkezés nem fejeződött be. Próbáld újra."
                    return
                }

                finish(skipped: false)
            } catch let error as GoogleSignInError {
                if case .cancelled = error { return }
                errorMessage = error.localizedDescription
            } catch {
                let message = AccountStore.message(for: error)
                if message.contains("megszakítva") { return }
                errorMessage = message
            }
        }
    }

    @MainActor
    private func startCooldown() {
        cooldownTask?.cancel()
        cooldownRemaining = 30

        cooldownTask = Task {
            while cooldownRemaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                cooldownRemaining -= 1
            }
        }
    }

    @MainActor
    private func finish(skipped: Bool) {
        guard !didFinish else { return }
        didFinish = true

        // The presenter owns the dismissal: `onFinished` sets its own
        // `showAuth` / `showAuthGate` flag. Calling `dismiss()` here too would
        // close the same sheet twice (SwiftUI warning, flaky dismissal).
        onFinished(skipped)
    }
}

// MARK: - Preview

#Preview("Gate") {
    AuthView(mode: .gate)
        .environmentObject(AccountStore(client: nil))
        .preferredColorScheme(.dark)
}

#Preview("Settings") {
    AuthView(mode: .settings)
        .environmentObject(AccountStore(client: nil))
        .preferredColorScheme(.dark)
}
