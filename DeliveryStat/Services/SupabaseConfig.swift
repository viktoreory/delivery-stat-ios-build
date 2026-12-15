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
        return URL(string: supabaseURLString)?.host != nil && !supabaseKey.isEmpty
    }

    static var isGoogleConfigured: Bool {
        googleIOSClientID != nil && googleServerClientID != nil
    }

    static var isCaptchaConfigured: Bool {
        hCaptchaSiteKey != nil && hCaptchaDomain.flatMap(URL.init(string:)) != nil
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
        guard !value.isEmpty, !value.contains("YOUR_"), !value.contains("$(") else { return nil }
        return value
    }
}
