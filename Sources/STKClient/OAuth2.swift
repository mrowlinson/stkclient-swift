import Crypto
import Foundation

public struct OAuth2 {
    public let verifier: String

    public init(verifier: String? = nil) {
        if let verifier = verifier {
            self.verifier = verifier
        } else {
            var bytes = [UInt8](repeating: 0, count: 32)
            var rng = SystemRandomNumberGenerator()
            for i in 0..<bytes.count {
                bytes[i] = UInt8.random(in: 0...255, using: &rng)
            }
            self.verifier = base64URLEncode(Data(bytes))
        }
    }

    public func getSigninURL() -> String {
        let challengeData = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URLEncode(Data(challengeData))

        let params: [(String, String)] = [
            ("openid.claimed_id", "http://specs.openid.net/auth/2.0/identifier_select"),
            ("openid.ns.oa2", "http://www.amazon.com/ap/ext/oauth/2"),
            ("openid.ns", "http://specs.openid.net/auth/2.0"),
            ("openid.identity", "http://specs.openid.net/auth/2.0/identifier_select"),
            ("openid.oa2.client_id", "device:\(API.clientID)"),
            ("openid.mode", "checkid_setup"),
            ("openid.oa2.scope", "device_auth_access"),
            ("openid.oa2.response_type", "code"),
            ("openid.oa2.code_challenge", challenge),
            ("openid.oa2.code_challenge_method", "S256"),
            ("openid.return_to", "https://www.amazon.com/gp/sendtokindle"),
            ("openid.ns.pape", "http://specs.openid.net/extensions/pape/1.0"),
            ("openid.pape.max_auth_age", "0"),
            ("accountStatusPolicy", "P1"),
            ("openid.assoc_handle", "amzn_device_na"),
            ("pageId", "amzn_device_common_dark"),
            ("disableLoginPrepopulate", "1"),
        ]

        var components = URLComponents(string: "https://www.amazon.com/ap/signin")!
        components.queryItems = params.map { URLQueryItem(name: $0.0, value: $0.1) }
        return components.url!.absoluteString
    }

    public func createClient(redirectURL: String) async throws -> Client {
        let code = try Self.parseAuthorizationCode(from: redirectURL)
        let accessToken = try await API.tokenExchange(
            authorizationCode: code, codeVerifier: verifier
        )
        let deviceInfo = try await API.registerDeviceWithToken(accessToken: accessToken)
        return try Client(deviceInfo: deviceInfo)
    }

    public static func parseAuthorizationCode(from redirectURL: String) throws -> String {
        guard let components = URLComponents(string: redirectURL),
              let code = components.queryItems?.first(
                  where: { $0.name == "openid.oa2.authorization_code" }
              )?.value else {
            throw OAuth2Error.missingAuthorizationCode
        }
        return code
    }
}

func base64URLEncode(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}
