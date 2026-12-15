import Foundation
import HCaptcha
import UIKit

// MARK: - hCaptcha

/// Thin wrapper around the passive hCaptcha SDK. The SDK reads its site key
/// and domain from `Info.plist`; this service only triggers a validation and
/// returns the token Supabase expects.
@MainActor
final class CaptchaService {
    static let shared = CaptchaService()

    private var captcha: HCaptcha?
    /// The validation that is currently running. A concurrent request awaits it
    /// instead of returning `nil`, which the auth layer would read as "no
    /// captcha" – that silently bypassed the CAPTCHA on a double tap.
    private var inFlight: Task<String, Error>?

    private init() {}

    var isConfigured: Bool { SupabaseConfig.isCaptchaConfigured }

    /// Returns nil when the build has no hCaptcha configuration, so email auth
    /// can still work while CAPTCHA protection is disabled in Supabase.
    func token() async throws -> String? {
        guard isConfigured else { return nil }

        if let inFlight {
            return try await inFlight.value
        }

        let task = Task<String, Error> { try await self.validate() }
        inFlight = task
        defer { inFlight = nil }

        return try await task.value
    }

    private func validate() async throws -> String {
        let instance = try makeCaptcha()

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            instance.validate { result in
                do {
                    continuation.resume(returning: try result.dematerialize())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func makeCaptcha() throws -> HCaptcha {
        if let captcha {
            return captcha
        }

        guard let siteKey = SupabaseConfig.hCaptchaSiteKey,
              let domainString = SupabaseConfig.hCaptchaDomain,
              let domain = URL(string: domainString) else {
            throw CaptchaError.notConfigured
        }

        let instance = try HCaptcha(
            apiKey: siteKey,
            passiveApiKey: true,
            baseURL: domain,
            locale: Locale(identifier: "hu"),
            size: .invisible,
            theme: "dark"
        )
        captcha = instance
        return instance
    }
}

enum CaptchaError: LocalizedError {
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "A captcha nincs beállítva ebben a buildben."
        }
    }
}
