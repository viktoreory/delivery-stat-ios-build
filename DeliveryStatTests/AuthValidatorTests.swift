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
