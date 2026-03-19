import XCTest

@testable import STKClient

final class OAuth2Tests: XCTestCase {
    func testGetSigninURLContainsRequiredParams() {
        let oauth = OAuth2()
        let url = oauth.getSigninURL()

        XCTAssertTrue(url.hasPrefix("https://www.amazon.com/ap/signin?"))
        XCTAssertTrue(url.contains("openid.oa2.code_challenge="))
        XCTAssertTrue(url.contains("openid.oa2.code_challenge_method=S256"))
        XCTAssertTrue(url.contains("openid.oa2.response_type=code"))
        XCTAssertTrue(url.contains("openid.oa2.scope=device_auth_access"))
        XCTAssertTrue(url.contains("openid.mode=checkid_setup"))
        XCTAssertTrue(url.contains("openid.return_to="))
        XCTAssertTrue(url.contains("openid.assoc_handle=amzn_device_na"))
    }

    func testGetSigninURLHasDifferentChallenge() {
        let oauth1 = OAuth2()
        let oauth2 = OAuth2()
        let url1 = oauth1.getSigninURL()
        let url2 = oauth2.getSigninURL()

        XCTAssertNotEqual(url1, url2, "Different instances should produce different challenges")
    }

    func testParseAuthorizationCode() throws {
        let redirectURL =
            "https://www.amazon.com/gp/sendtokindle?openid.assoc_handle=amzn_device_na&openid.oa2.authorization_code=ANTMNkABICRQwomAuQbjuZMn&"
        let code = try OAuth2.parseAuthorizationCode(from: redirectURL)
        XCTAssertEqual(code, "ANTMNkABICRQwomAuQbjuZMn")
    }

    func testParseAuthorizationCodeMissing() {
        let redirectURL = "https://www.amazon.com/gp/sendtokindle?openid.assoc_handle=amzn_device_na"
        XCTAssertThrowsError(try OAuth2.parseAuthorizationCode(from: redirectURL)) { error in
            XCTAssertTrue(error is OAuth2Error)
        }
    }

    func testBase64URLEncode() {
        let data = Data("foo".utf8)
        let encoded = base64URLEncode(data)
        XCTAssertEqual(encoded, "Zm9v")
        XCTAssertFalse(encoded.contains("+"))
        XCTAssertFalse(encoded.contains("/"))
        XCTAssertFalse(encoded.contains("="))
    }

    func testBase64URLEncodeWithSpecialChars() {
        // Data that would produce +, /, and = in standard base64
        let data = Data([0xFB, 0xEF, 0xBE])  // produces "++++/w==" in standard base64
        let encoded = base64URLEncode(data)
        XCTAssertFalse(encoded.contains("+"))
        XCTAssertFalse(encoded.contains("/"))
        XCTAssertFalse(encoded.contains("="))
    }
}
