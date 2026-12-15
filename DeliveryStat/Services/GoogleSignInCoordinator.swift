import Foundation
import GoogleSignIn
import UIKit

// MARK: - Google Sign-In

enum GoogleSignInError: LocalizedError {
    case notConfigured
    case missingPresenter
    case missingIDToken
    case cancelled

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "A Google bejelentkezés nincs beállítva ebben a buildben."
        case .missingPresenter:
            return "Nem sikerült megnyitni a Google bejelentkezést."
        case .missingIDToken:
            return "A Google nem adott vissza azonosító tokent."
        case .cancelled:
            return "A Google bejelentkezés megszakítva."
        }
    }
}

@MainActor
enum GoogleSignInCoordinator {
    struct Credentials {
        let idToken: String
        let accessToken: String?
    }

    static var isConfigured: Bool { SupabaseConfig.isGoogleConfigured }

    /// Sets the SDK configuration once. Safe to call multiple times.
    static func configureIfNeeded() {
        guard GIDSignIn.sharedInstance.configuration == nil else { return }
        guard let clientID = SupabaseConfig.googleIOSClientID else { return }

        GIDSignIn.sharedInstance.configuration = GIDConfiguration(
            clientID: clientID,
            serverClientID: SupabaseConfig.googleServerClientID
        )
    }

    static func signIn(presenting: UIViewController? = nil) async throws -> Credentials {
        configureIfNeeded()

        guard GIDSignIn.sharedInstance.configuration != nil else {
            throw GoogleSignInError.notConfigured
        }

        guard let presenter = presenting ?? topViewController() else {
            throw GoogleSignInError.missingPresenter
        }

        let result: GIDSignInResult = try await withCheckedThrowingContinuation { continuation in
            GIDSignIn.sharedInstance.signIn(withPresenting: presenter) { signInResult, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let signInResult else {
                    continuation.resume(throwing: GoogleSignInError.cancelled)
                    return
                }
                continuation.resume(returning: signInResult)
            }
        }

        guard let idToken = result.user.idToken?.tokenString else {
            throw GoogleSignInError.missingIDToken
        }

        return Credentials(
            idToken: idToken,
            accessToken: result.user.accessToken.tokenString
        )
    }

    static func signOut() {
        GIDSignIn.sharedInstance.signOut()
    }

    @discardableResult
    static func handle(_ url: URL) -> Bool {
        GIDSignIn.sharedInstance.handle(url)
    }

    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first,
              var top = window.rootViewController else {
            return nil
        }

        while let presented = top.presentedViewController {
            top = presented
        }

        if let navigation = top as? UINavigationController {
            return navigation.visibleViewController ?? navigation
        }

        if let tab = top as? UITabBarController {
            return tab.selectedViewController ?? tab
        }

        return top
    }
}
