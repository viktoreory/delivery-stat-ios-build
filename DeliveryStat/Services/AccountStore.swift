import Foundation
import Supabase

// MARK: - Auth validation

/// Client-side validation for the email/password form. Kept free of SwiftUI and
/// networking so the rules can be unit-tested and reused by the preview mock.
enum AuthValidator {
    static let minimumPasswordLength = 8
    /// bcrypt (used by Supabase Auth) ignores anything past 72 bytes.
    static let maximumPasswordLength = 72

    static func normalizedEmail(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Returns a user-facing Hungarian message, or nil when the address is valid.
    static func emailError(_ raw: String) -> String? {
        let email = normalizedEmail(raw)
        if email.isEmpty {
            return "Add meg az email címedet."
        }
        guard isValidEmail(email) else {
            return "Érvénytelen email cím. Példa: nev@pelda.hu"
        }
        return nil
    }

    /// Deliberately strict-but-simple: exactly one `@`, a non-empty local part,
    /// a dotted domain with at least one letter in the TLD and no whitespace.
    /// Supabase validates again on the server.
    static func isValidEmail(_ email: String) -> Bool {
        guard !email.isEmpty, email.count <= 254 else { return false }
        guard !email.contains(where: { $0.isWhitespace }) else { return false }

        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }

        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty, local.count <= 64 else { return false }

        let localAllowed = CharacterSet.alphanumerics.union(
            CharacterSet(charactersIn: ".!#$%&'*+/=?^_`{|}~-")
        )
        guard local.unicodeScalars.allSatisfy({ localAllowed.contains($0) }),
              !local.hasPrefix("."),
              !local.hasSuffix("."),
              !local.contains("..") else {
            return false
        }

        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.last!.count >= 2 else { return false }

        let domainAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        for label in labels {
            guard !label.isEmpty,
                  !label.hasPrefix("-"),
                  !label.hasSuffix("-"),
                  label.unicodeScalars.allSatisfy({ domainAllowed.contains($0) }) else {
                return false
            }
        }

        // A TLD made only of digits is an IP-ish address, not a mailbox.
        guard labels.last!.contains(where: { $0.isLetter }) else { return false }
        return true
    }

    static func passwordError(_ raw: String, isSignUp: Bool) -> String? {
        if raw.isEmpty {
            return "Add meg a jelszavadat."
        }
        guard isSignUp else { return nil }
        if raw.count < minimumPasswordLength {
            return "A jelszó legalább \(minimumPasswordLength) karakter legyen."
        }
        if raw.count > maximumPasswordLength {
            return "A jelszó legfeljebb \(maximumPasswordLength) karakter lehet."
        }
        return nil
    }

    static func passwordConfirmationError(password: String, confirmation: String) -> String? {
        if confirmation.isEmpty {
            return "Add meg a jelszót még egyszer."
        }
        guard password == confirmation else {
            return "A két jelszó nem egyezik."
        }
        return nil
    }
}

// MARK: - DevMode policy

/// Client-side access rule for Developer Mode. Kept Foundation-only so it can
/// be unit-tested. The real protection is the tester account credentials: only
/// a signed-in user with `app_metadata.dev_mode == true` is eligible.
enum DevModePolicy {
    static let appMetadataKey = "dev_mode"

    /// Only a signed-in tester account is eligible. Guests never are.
    static func isEligible(userID: UUID?, isTester: Bool) -> Bool {
        userID != nil && isTester
    }

    /// After a restart or session change, only restore the enabled state when
    /// the same user returned and is still eligible.
    static func shouldRestoreEnabled(
        currentUserID: UUID?,
        eligible: Bool,
        enabledForUserID: UUID?
    ) -> Bool {
        guard eligible, let currentUserID, let enabledForUserID else { return false }
        return currentUserID == enabledForUserID
    }
}

// MARK: - Account errors

enum AccountError: LocalizedError {
    case notConfigured
    case busy
    case missingIDToken
    /// The server returned a state this app does not support (for example
    /// `Confirm email` was enabled, so sign-up produced a user without a
    /// session). Surfaced as an error instead of a fake success screen.
    case serverMisconfigured
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "A felhőfiók nincs beállítva ebben a buildben."
        case .busy:
            return "Folyamatban van egy másik művelet. Várj egy pillanatot, majd próbáld újra."
        case .missingIDToken:
            return "A szolgáltató nem adott vissza azonosító tokent. Próbáld újra."
        case .serverMisconfigured:
            return "A regisztráció nem fejeződött be. Próbáld újra, vagy jelezd a támogatásnak."
        case .message(let message):
            return message
        }
    }
}

private struct DeleteAccountResponse: Decodable {
    let ok: Bool
}

// MARK: - Account store

/// Owns the Supabase auth session and the auth operations used by the UI.
/// The rest of the app never talks to Supabase Auth directly.
@MainActor
final class AccountStore: ObservableObject {
    @Published private(set) var session: Session?
    @Published private(set) var isRestoring = true
    @Published private(set) var isBusy = false
    @Published private(set) var lastError: String?
    /// True when a stored session could not be refreshed and was dropped, so
    /// the UI can ask the user to sign in again instead of pretending to be
    /// signed in while every sync fails.
    @Published private(set) var sessionExpired = false

    let client: SupabaseClient?

    /// Called when the signed-in user changes (sign in, restore, sign out).
    var onSessionChanged: ((Session?) -> Void)?

    private var observationTask: Task<Void, Never>?
    private var lastNotifiedUserID: UUID?
    private var didRestore = false

    init(client: SupabaseClient?) {
        self.client = client
        if let client {
            observeAuthChanges(client)
        }
    }

    // MARK: Derived values

    var isConfigured: Bool { client != nil }

    var isSignedIn: Bool { session != nil }

    /// True only when the signed-in user's `app_metadata.dev_mode` is the
    /// literal JSON boolean `true`. Guests and all other accounts are false.
    var isDevModeTester: Bool {
        session?.user.appMetadata[DevModePolicy.appMetadataKey]?.boolValue == true
    }

    var email: String? { session?.user.email }

    var providerName: String {
        let provider = session?.user.identities?.first?.provider ?? "email"
        switch provider {
        case "apple": return "Apple"
        case "google": return "Google"
        case "email": return "Email"
        default: return provider.capitalized
        }
    }

    // MARK: Session lifecycle

    /// Restores the persisted session once at launch. Safe to call repeatedly.
    func restoreSession() async {
        guard !didRestore else { return }
        didRestore = true

        defer {
            isRestoring = false
            notifySessionIfNeeded()
        }

        guard let client else { return }

        if let current = client.auth.currentSession {
            apply(current)
        }

        do {
            let valid = try await client.auth.session
            sessionExpired = false
            apply(valid)

            // One refresh at launch so an app_metadata change made on the
            // Dashboard (dev_mode tester flag) is effective on the next launch.
            if let refreshed = try? await client.auth.refreshSession() {
                apply(refreshed)
            }
        } catch {
            // Offline launch must not sign the user out when a stored session
            // still exists. A revoked or expired refresh token, however, is an
            // auth failure: keeping it would leave the UI "signed in" while
            // every sync fails, with no guidance for the user.
            guard Self.isAuthFailure(error) else { return }

            try? await client.auth.signOut()
            sessionExpired = true
            lastError = "A munkamenet lejárt. Jelentkezz be újra."
            apply(nil)
        }
    }

    private func observeAuthChanges(_ client: SupabaseClient) {
        observationTask = Task { [weak self] in
            for await (event, newSession) in client.auth.authStateChanges {
                guard let self else { return }

                // The initial event may contain an expired local session and
                // is superseded by `restoreSession()`.
                if case .initialSession = event { continue }
                self.apply(newSession)
            }
        }
    }

    private func apply(_ newSession: Session?) {
        session = newSession

        // During launch restore the stored session may still be expired; wait
        // for `auth.session` to refresh it before notifying the sync layer.
        guard !isRestoring else { return }
        notifySessionIfNeeded()
    }

    private func notifySessionIfNeeded() {
        let newUserID = session?.user.id
        guard newUserID != lastNotifiedUserID else { return }
        lastNotifiedUserID = newUserID
        onSessionChanged?(session)
    }

    // MARK: Email auth

    func signIn(email: String, password: String, captchaToken: String?) async throws {
        guard let client else { throw AccountError.notConfigured }
        // A silent `return` here made the caller believe the sign-in succeeded.
        guard !isBusy else { throw AccountError.busy }

        isBusy = true
        lastError = nil
        defer { isBusy = false }

        do {
            let newSession = try await client.auth.signIn(
                email: AuthValidator.normalizedEmail(email),
                password: password,
                captchaToken: captchaToken
            )
            sessionExpired = false
            apply(newSession)
        } catch {
            let message = Self.message(for: error)
            lastError = message
            throw AccountError.message(message)
        }
    }

    func signUp(email: String, password: String, captchaToken: String?) async throws {
        guard let client else { throw AccountError.notConfigured }
        guard !isBusy else { throw AccountError.busy }

        isBusy = true
        lastError = nil
        defer { isBusy = false }

        let address = AuthValidator.normalizedEmail(email)

        do {
            let response = try await client.auth.signUp(
                email: address,
                password: password,
                captchaToken: captchaToken
            )

            switch response {
            case .session(let newSession):
                sessionExpired = false
                apply(newSession)
            case .user:
                // Email confirmation is mandatory OFF in this project, so
                // Supabase must return a session on sign-up. A bare user means
                // the project is misconfigured; do not pretend the registration
                // succeeded (the old code showed a "confirm your email" screen
                // for a flow that does not exist).
                NSLog("[AccountStore] signUp returned .user: the Supabase project has Confirm email enabled. It must be OFF.")
                throw AccountError.serverMisconfigured
            }
        } catch {
            let message = Self.message(for: error)
            lastError = message
            throw AccountError.message(message)
        }
    }

    // MARK: Provider auth

    func signInWithApple(idToken: String, nonce: String) async throws {
        guard let client else { throw AccountError.notConfigured }
        guard !isBusy else { throw AccountError.busy }

        isBusy = true
        lastError = nil
        defer { isBusy = false }

        do {
            let newSession = try await client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(
                    provider: .apple,
                    idToken: idToken,
                    nonce: nonce
                )
            )
            sessionExpired = false
            apply(newSession)
        } catch {
            let message = Self.message(for: error)
            lastError = message
            throw AccountError.message(message)
        }
    }

    func signInWithGoogle(idToken: String, accessToken: String?) async throws {
        guard let client else { throw AccountError.notConfigured }
        guard !isBusy else { throw AccountError.busy }

        isBusy = true
        lastError = nil
        defer { isBusy = false }

        do {
            let newSession = try await client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(
                    provider: .google,
                    idToken: idToken,
                    accessToken: accessToken
                )
            )
            sessionExpired = false
            apply(newSession)
        } catch {
            let message = Self.message(for: error)
            lastError = message
            throw AccountError.message(message)
        }
    }

    // MARK: Sign out / delete

    func signOut() async {
        isBusy = true
        defer { isBusy = false }

        if let client {
            try? await client.auth.signOut()
        }

        GoogleSignInCoordinator.signOut()
        apply(nil)
    }

    /// Deletes the remote auth user via the `delete-account` Edge Function.
    /// Local shifts deliberately stay on the device.
    func deleteAccount() async throws {
        guard let client else { throw AccountError.notConfigured }

        isBusy = true
        lastError = nil
        defer { isBusy = false }

        do {
            let response: DeleteAccountResponse = try await client.functions.invoke("delete-account")
            guard response.ok else {
                throw AccountError.message("A szerver nem erősítette meg a felhasználó törlését.")
            }
            try? await client.auth.signOut()
            GoogleSignInCoordinator.signOut()
            apply(nil)
        } catch {
            let message = "A felhasználó törlése nem sikerült. \(error.localizedDescription)"
            lastError = message
            throw AccountError.message(message)
        }
    }

    /// True only when the auth layer says the stored credential itself is dead
    /// (revoked/expired refresh token). Everything else – offline launch,
    /// timeouts, unknown transport errors – keeps the stored session.
    nonisolated private static func isAuthFailure(_ error: Error) -> Bool {
        guard let authError = error as? AuthError else { return false }

        switch authError.errorCode.rawValue {
        case "refresh_token_not_found", "refresh_token_already_used",
             "invalid_refresh_token", "invalid_grant", "session_not_found",
             "session_expired":
            return true
        default:
            break
        }

        let text = authError.message.lowercased()
        return text.contains("refresh token") || text.contains("invalid grant")
    }

    // MARK: Error mapping

    nonisolated static func message(for error: Error) -> String {
        if let accountError = error as? AccountError {
            return accountError.localizedDescription
        }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .timedOut:
                return "Nincs internetkapcsolat. Ellenőrizd a hálózatot és próbáld újra."
            default:
                return "Hálózati hiba történt. Próbáld újra."
            }
        }

        if let authError = error as? AuthError {
            let code = authError.errorCode.rawValue
            switch code {
            case "email_exists", "user_already_exists":
                return "Ezzel az email címmel már létezik fiók. Jelentkezz be."
            case "weak_password":
                return "A jelszó túl gyenge. Használj legalább 8 karaktert."
            case "over_request_rate_limit", "over_email_send_rate_limit":
                return "Túl sok próbálkozás. Várj egy kicsit, majd próbáld újra."
            case "captcha_failed":
                return "A captcha ellenőrzés nem sikerült. Próbáld újra."
            case "signup_disabled":
                return "A regisztráció jelenleg ki van kapcsolva a szerveren."
            case "user_banned":
                return "Ez a fiók le van tiltva."
            case "session_not_found", "session_expired":
                return "A munkamenet lejárt. Jelentkezz be újra."
            default:
                break
            }

            let text = authError.message.lowercased()
            if text.contains("invalid login credentials") {
                return "Hibás email cím vagy jelszó."
            }
            if text.contains("email not confirmed") {
                // Should be impossible: the project has Confirm email OFF. If it
                // still happens, the project configuration drifted.
                NSLog("[AccountStore] 'email not confirmed': the Supabase project must have Confirm email OFF.")
                return "A fiók állapota nem teszi lehetővé a belépést. Jelezd a támogatásnak."
            }
            if text.contains("captcha") {
                return "A captcha ellenőrzés nem sikerült. Próbáld újra."
            }
            if text.contains("rate limit") || text.contains("too many") {
                return "Túl sok próbálkozás. Várj egy kicsit, majd próbáld újra."
            }
            return authError.message
        }

        let text = error.localizedDescription.lowercased()
        if text.contains("canceled") || text.contains("cancelled") {
            return "A bejelentkezés megszakítva."
        }
        if text.contains("network") || text.contains("offline") {
            return "Nincs internetkapcsolat. Ellenőrizd a hálózatot és próbáld újra."
        }

        return error.localizedDescription
    }
}
