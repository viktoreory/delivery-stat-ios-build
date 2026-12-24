import XCTest
@testable import DeliveryStat

final class AuthValidatorTests: XCTestCase {
    func testAcceptsCommonAddresses() {
        let valid = [
            "a@b.hu",
            "viktor.eory@protonmail.com",
            "nev+tag@pelda.co.uk",
            "x_y-z@sub.domain.io"
        ]

        for email in valid {
            XCTAssertNil(AuthValidator.emailError(email), "expected '\(email)' to be valid")
        }
    }

    func testRejectsMalformedAddresses() {
        let invalid = [
            "",
            "   ",
            "pelda.hu",
            "@pelda.hu",
            "nev@",
            "nev@pelda",
            "nev@@pelda.hu",
            "nev@pelda..hu",
            "nev @pelda.hu",
            "nev@-pelda.hu",
            "nev@pelda.hu-",
            "nev@pelda.1"
        ]

        for email in invalid {
            XCTAssertNotNil(AuthValidator.emailError(email), "expected '\(email)' to be rejected")
        }
    }

    func testNormalizationTrimsAndLowercases() {
        XCTAssertEqual(AuthValidator.normalizedEmail("  Nev@Pelda.HU \n"), "nev@pelda.hu")
    }

    func testSignUpPasswordLength() {
        XCTAssertNotNil(AuthValidator.passwordError("", isSignUp: true))
        XCTAssertNotNil(AuthValidator.passwordError("1234567", isSignUp: true))
        XCTAssertNil(AuthValidator.passwordError("12345678", isSignUp: true))

        let tooLong = String(repeating: "a", count: AuthValidator.maximumPasswordLength + 1)
        XCTAssertNotNil(AuthValidator.passwordError(tooLong, isSignUp: true))
    }

    func testSignInDoesNotEnforceNewPasswordRules() {
        // Existing accounts may predate the 8-character rule; the server decides.
        XCTAssertNil(AuthValidator.passwordError("a1", isSignUp: false))
        XCTAssertNotNil(AuthValidator.passwordError("", isSignUp: false))
    }

    func testPasswordConfirmation() {
        XCTAssertNotNil(AuthValidator.passwordConfirmationError(password: "abcdefgh", confirmation: ""))
        XCTAssertNotNil(AuthValidator.passwordConfirmationError(password: "abcdefgh", confirmation: "abcdefgi"))
        XCTAssertNil(AuthValidator.passwordConfirmationError(password: "abcdefgh", confirmation: "abcdefgh"))
    }
}

/// Config values coming from `Secrets.xcconfig` (#25).
final class ConfigValidationTests: XCTestCase {
    func testExampleConfigValuesCountAsMissing() {
        XCTAssertTrue(ConfigValidation.isPlaceholder("YOUR_"))
        XCTAssertTrue(ConfigValidation.isPlaceholder("YOUR-IOS-CLIENT-ID.apps.googleusercontent.com"))
        XCTAssertTrue(ConfigValidation.isPlaceholder("YOUR_SITEKEY"))
        XCTAssertTrue(ConfigValidation.isPlaceholder("CHANGE_ME"))
        XCTAssertTrue(ConfigValidation.isPlaceholder("XXXX-XXXX"))
        XCTAssertTrue(ConfigValidation.isPlaceholder("$(SUPABASE_URL)"))
        XCTAssertFalse(ConfigValidation.isPlaceholder("10000000-ffff-ffff-ffff-000000000001"))
        // "example" alone is not a placeholder marker: a real host may contain it.
        XCTAssertFalse(ConfigValidation.isPlaceholder("https://example.supabase.co"))
    }

    func testGoogleClientIDMustLookLikeOne() {
        XCTAssertFalse(ConfigValidation.isGoogleClientID("YOUR-IOS-CLIENT-ID.apps.googleusercontent.com"))
        XCTAssertFalse(ConfigValidation.isGoogleClientID("1234.example.com"))
        XCTAssertTrue(ConfigValidation.isGoogleClientID("1234-abc.apps.googleusercontent.com"))
    }

    func testCaptchaSiteKeyMustBeUUIDShaped() {
        XCTAssertFalse(ConfigValidation.isCaptchaSiteKey("YOUR-SITEKEY"))
        XCTAssertFalse(ConfigValidation.isCaptchaSiteKey("not-a-key"))
        XCTAssertTrue(ConfigValidation.isCaptchaSiteKey("10000000-ffff-ffff-ffff-000000000001"))
    }

    func testSupabaseURLNeedsAHost() {
        XCTAssertFalse(ConfigValidation.isHTTPURL(""))
        XCTAssertFalse(ConfigValidation.isHTTPURL("YOUR-PROJECT"))
        XCTAssertFalse(ConfigValidation.isHTTPURL("not a url"))
        XCTAssertTrue(ConfigValidation.isHTTPURL("https://example.supabase.co"))
    }
}

/// DevMode access is tied to the signed-in tester account's app metadata (#17).
final class DevModePolicyTests: XCTestCase {
    private let userID = UUID()

    func testGuestIsNeverEligibleForDevMode() {
        XCTAssertFalse(DevModePolicy.isEligible(userID: nil, isTester: true))
        XCTAssertFalse(DevModePolicy.isEligible(userID: nil, isTester: false))
    }

    func testSignedInTesterIsEligible() {
        XCTAssertTrue(DevModePolicy.isEligible(userID: userID, isTester: true))
    }

    func testSignedInNonTesterIsNotEligible() {
        XCTAssertFalse(DevModePolicy.isEligible(userID: userID, isTester: false))
    }

    func testRestoreRequiresSameUserAndEligibility() {
        XCTAssertTrue(
            DevModePolicy.shouldRestoreEnabled(
                currentUserID: userID,
                eligible: true,
                enabledForUserID: userID
            )
        )
        XCTAssertFalse(
            DevModePolicy.shouldRestoreEnabled(
                currentUserID: userID,
                eligible: true,
                enabledForUserID: UUID()
            )
        )
        XCTAssertFalse(
            DevModePolicy.shouldRestoreEnabled(
                currentUserID: userID,
                eligible: false,
                enabledForUserID: userID
            )
        )
        XCTAssertFalse(
            DevModePolicy.shouldRestoreEnabled(
                currentUserID: nil,
                eligible: true,
                enabledForUserID: userID
            )
        )
        XCTAssertFalse(
            DevModePolicy.shouldRestoreEnabled(
                currentUserID: userID,
                eligible: true,
                enabledForUserID: nil
            )
        )
    }
}
