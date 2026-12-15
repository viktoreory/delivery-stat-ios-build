import Foundation
import Supabase

// MARK: - Supabase configuration

/// Reads the public Supabase / Google / hCaptcha configuration injected into
/// `Info.plist` from `Config/Secrets.xcconfig`.
///
/// Everything is optional: the app remains fully usable offline when the
/// secrets have not been filled in, and the auth UI degrades gracefully.
enum SupabaseConfig {
    static var supabaseURLString: String? {
        string(for: "SUPABASE_URL")
    }

    static var supabaseKey: String? {
        string(for: "SUPABASE_KEY")
    }

    static var googleIOSClientID: String? {
        string(for: "GIDClientID")
    }

    static var googleServerClientID: String? {
        string(for: "GOOGLE_SERVER_CLIENT_ID")
    }

    static var hCaptchaSiteKey: String? {
        string(for: "HCaptchaKey")
    }

    static var hCaptchaDomain: String? {
        string(for: "HCaptchaDomain")
    }

    static var isConfigured: Bool {
        guard let supabaseURLString, let supabaseKey else { return false }
        return ConfigValidation.isHTTPURL(supabaseURLString) && !supabaseKey.isEmpty
    }

    static var isGoogleConfigured: Bool {
        guard let googleIOSClientID, let googleServerClientID else { return false }
        return ConfigValidation.isGoogleClientID(googleIOSClientID)
            && ConfigValidation.isGoogleClientID(googleServerClientID)
    }

    static var isCaptchaConfigured: Bool {
        guard let hCaptchaSiteKey, let hCaptchaDomain else { return false }
        return ConfigValidation.isCaptchaSiteKey(hCaptchaSiteKey)
            && ConfigValidation.isHTTPURL(hCaptchaDomain)
    }

    /// Single client shared by `AccountStore` and `SyncCoordinator`.
    static let client: SupabaseClient? = {
        guard let supabaseURLString,
              let url = URL(string: supabaseURLString),
              let supabaseKey,
              !supabaseKey.isEmpty else {
            return nil
        }

        return SupabaseClient(supabaseURL: url, supabaseKey: supabaseKey)
    }()

    private static func string(for key: String) -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !ConfigValidation.isPlaceholder(value) else { return nil }
        return value
    }
}

// MARK: - Validation

/// Sanity checks for the values injected from `Secrets.xcconfig`.
///
/// A build made from `Secrets.example.xcconfig` must behave exactly like a
/// build with no secrets at all: otherwise the Google button appears, the
/// hCaptcha sheet starts with a fake sitekey, and every e-mail sign-in fails
/// with a misleading error (#25).
enum ConfigValidation {
    /// Markers used by `Secrets.example.xcconfig`. Deliberately *not* a plain
    /// "example" substring: a legitimate project or host may contain that word
    /// (`https://example.supabase.co`), and rejecting it would disable a real
    /// configuration.
    static func isPlaceholder(_ value: String) -> Bool {
        let upper = value.uppercased()
        return upper.contains("YOUR")
            || upper.contains("CHANGE_ME")
            || upper.contains("XXXX")
            || value.contains("$(")
    }

    static func isGoogleClientID(_ value: String) -> Bool {
        !isPlaceholder(value) && value.hasSuffix(".apps.googleusercontent.com")
    }

    /// hCaptcha site keys are UUID-shaped (`8-4-4-4-12` hex).
    static func isCaptchaSiteKey(_ value: String) -> Bool {
        guard !isPlaceholder(value) else { return false }

        let parts = value.split(separator: "-")
        let lengths = [8, 4, 4, 4, 12]
        guard parts.count == lengths.count else { return false }

        return zip(parts, lengths).allSatisfy { part, length in
            part.count == length && part.allSatisfy(\.isHexDigit)
        }
    }

    static func isHTTPURL(_ value: String) -> Bool {
        guard !isPlaceholder(value), let url = URL(string: value) else { return false }
        return url.host?.isEmpty == false
    }
}
