import Foundation
import HCaptcha
import UIKit
import WebKit

// MARK: - hCaptcha

/// Thin wrapper around the hCaptcha SDK. The SDK reads its site key and host
/// from `Info.plist`; this service triggers a validation and returns the token
/// Supabase expects.
///
/// hCaptcha's free plan uses the "always challenge" behavior type, so the SDK
/// must run in its normal (non-passive) mode and present the challenge in a
/// visible, full-window WebView. The old passive setup left the WebView at
/// 1×1 pixels and could leave the sign-in spinner running for minutes.
@MainActor
final class CaptchaService {
    static let shared = CaptchaService()

    private var captcha: HCaptcha?
    /// The validation that is currently running. A concurrent request awaits it
    /// instead of returning `nil`, which the auth layer would read as "no
    /// captcha" – that silently bypassed the CAPTCHA on a double tap.
    private var inFlight: Task<String, Error>?
    /// The SDK adds its WebView to the host view; the caller owns removing it.
    private weak var activeWebView: WKWebView?

    private init() {}

    var isConfigured: Bool { SupabaseConfig.isCaptchaConfigured }

    /// Creates the hCaptcha WebView ahead of time so the first sign-in does not
    /// wait for the HTML/JS bundle after the user taps the button.
    func prepare() {
        guard isConfigured else { return }
        _ = try? makeCaptcha()
    }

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

        guard let hostView = Self.presenterWindow() else {
            throw CaptchaError.notPresentable
        }

        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            instance.validate(on: hostView, resetOnError: false) { [weak self] result in
                self?.cleanupWebView()
                do {
                    continuation.resume(returning: try result.dematerialize())
                } catch let error as HCaptchaError {
                    continuation.resume(throwing: CaptchaError.failed(Self.message(for: error)))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func cleanupWebView() {
        activeWebView?.isHidden = true
        activeWebView?.removeFromSuperview()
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
            passiveApiKey: false,
            baseURL: domain,
            locale: Locale(identifier: "hu"),
            size: .invisible,
            theme: "dark"
        )

        instance.configureWebView { [weak self] webView in
            self?.activeWebView = webView
            webView.frame = self?.hostBounds ?? .zero
            webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            webView.isOpaque = false
            webView.backgroundColor = .clear
            webView.scrollView.backgroundColor = .clear
            webView.tag = Self.webViewTag
        }

        captcha = instance
        return instance
    }

    private static let webViewTag = 0x48434150 // "HCAP"

    private var hostBounds: CGRect {
        Self.presenterWindow()?.bounds ?? .zero
    }

    private static func presenterWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeWindows = scenes
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
        let allWindows = scenes.flatMap(\.windows)
        return activeWindows.first(where: \.isKeyWindow)
            ?? activeWindows.first
            ?? allWindows.first(where: \.isKeyWindow)
            ?? allWindows.first
    }

    private static func message(for error: HCaptchaError) -> String {
        switch error {
        case .networkError:
            return "Nincs internetkapcsolat a captcha ellenőrzéséhez. Próbáld újra."
        case .rateLimit:
            return "Túl sok captcha kérés. Várj egy pillanatot, majd próbáld újra."
        case .challengeClosed:
            return "A captcha ellenőrzés megszakítva. Próbáld újra."
        case .sessionTimeout:
            return "A captcha lejárt. Próbáld újra."
        case .htmlLoadError, .failedSetup:
            return "A captcha nem töltődött be. Próbáld újra."
        default:
            return "A captcha ellenőrzés nem sikerült. Próbáld újra."
        }
    }
}

enum CaptchaError: LocalizedError {
    case notConfigured
    case notPresentable
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "A captcha nincs beállítva ebben a buildben."
        case .notPresentable:
            return "A captcha ablak nem jeleníthető meg. Próbáld újra."
        case .failed(let message):
            return message
        }
    }
}
