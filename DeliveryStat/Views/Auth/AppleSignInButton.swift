import AuthenticationServices
import CryptoKit
import Security
import SwiftUI
import UIKit

// MARK: - Apple Sign-In result

struct AppleSignInResult {
    let idToken: String
    let nonce: String
    let firstName: String?
    let lastName: String?
}

enum AppleSignInError: LocalizedError {
    case cancelled
    case missingToken
    case inProgress

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "Az Apple bejelentkezés megszakítva."
        case .missingToken:
            return "Az Apple nem adott vissza azonosító tokent."
        case .inProgress:
            return "Az Apple bejelentkezés már folyamatban van."
        }
    }
}

// MARK: - Coordinator

/// Small wrapper around `ASAuthorizationController` so the auth screen can
/// await a native Sign in with Apple flow with the app's glass styling.
@MainActor
final class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<AppleSignInResult, Error>?
    private var controller: ASAuthorizationController?
    private var rawNonce = ""

    func signIn() async throws -> AppleSignInResult {
        guard continuation == nil else { throw AppleSignInError.inProgress }

        rawNonce = Self.randomNonceString()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(rawNonce)

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation

            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            self.controller = controller
            controller.performRequests()
        }
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            finish(.failure(AppleSignInError.missingToken))
            return
        }

        guard let tokenData = credential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8) else {
            finish(.failure(AppleSignInError.missingToken))
            return
        }

        let firstName = credential.fullName?.givenName
        let lastName = credential.fullName?.familyName

        if let firstName, !firstName.isEmpty {
            UserDefaults.standard.set(firstName, forKey: "deliveryStat.appleFirstName")
        }
        if let lastName, !lastName.isEmpty {
            UserDefaults.standard.set(lastName, forKey: "deliveryStat.appleLastName")
        }

        finish(.success(
            AppleSignInResult(
                idToken: idToken,
                nonce: rawNonce,
                firstName: firstName,
                lastName: lastName
            )
        ))
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        if let authError = error as? ASAuthorizationError, authError.code == .canceled {
            finish(.failure(AppleSignInError.cancelled))
        } else {
            finish(.failure(error))
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow)
            ?? windows.first
            ?? ASPresentationAnchor(frame: UIScreen.main.bounds)
    }

    private func finish(_ result: Result<AppleSignInResult, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        controller = nil

        switch result {
        case .success(let value):
            continuation.resume(returning: value)
        case .failure(let error):
            continuation.resume(throwing: error)
        }
    }

    // MARK: Nonce helpers

    static func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)

        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var remaining = length

        while remaining > 0 {
            var randomBytes = [UInt8](repeating: 0, count: 16)
            let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
            guard status == errSecSuccess else {
                fatalError("Unable to generate secure random bytes: \(status)")
            }

            for byte in randomBytes {
                guard remaining > 0 else { break }
                if Int(byte) < charset.count {
                    result.append(charset[Int(byte)])
                    remaining -= 1
                }
            }
        }

        return result
    }

    static func sha256(_ input: String) -> String {
        let hashed = SHA256.hash(data: Data(input.utf8))
        return hashed.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Button

struct AppleSignInButton: View {
    var isEnabled = true
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "apple.logo")
                    .font(.system(size: 17, weight: .semibold))
                Text("Apple")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .foregroundStyle(AppTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 45)
            .background(GlassBackground(cornerRadius: 13.5, tint: AppTheme.textPrimary, interactive: true))
            .overlay(
                RoundedRectangle(cornerRadius: 13.5, style: .continuous)
                    .stroke(Color.white.opacity(0.20), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.55)
        .accessibilityLabel("Bejelentkezés Apple fiókkal")
    }
}
