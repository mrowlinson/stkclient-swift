import Foundation

public enum APIError: Error, LocalizedError, Sendable {
    case httpError(statusCode: Int, body: Data?)
    case authenticationRequired(statusCode: Int, body: Data?)
    case serverError(statusCode: Int, body: Data?)
    case invalidURL(String)
    case nonHTTPResponse
    case uploadURLRejected(statusCode: Int)
    case serviceError(statusCode: Int)
    case expiredUploadURL
    case decodingError(description: String)

    public var isRetryable: Bool {
        switch self {
        case .serverError:
            return true
        case .httpError(let statusCode, _):
            return [408, 429, 502, 503, 504].contains(statusCode)
        case .authenticationRequired, .invalidURL, .nonHTTPResponse,
             .uploadURLRejected, .serviceError, .expiredUploadURL, .decodingError:
            return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .httpError(let statusCode, let body),
             .authenticationRequired(let statusCode, let body),
             .serverError(let statusCode, let body):
            if Self.redactsResponseBody {
                let byteCount = body?.count ?? 0
                return "HTTP error \(statusCode) (response body: \(byteCount) bytes, redacted)"
            }
            return "HTTP Error \(statusCode): \(Self.detailString(for: body))"
        case .invalidURL(let value):
            return "Invalid URL: \(value)"
        case .nonHTTPResponse:
            return "Server returned a non-HTTP response"
        case .uploadURLRejected(let statusCode):
            return "Upload URL rejected with HTTP \(statusCode)"
        case .serviceError(let statusCode):
            return "Send-to-Kindle service returned status \(statusCode)"
        case .expiredUploadURL:
            return "Send-to-Kindle upload URL expired"
        case .decodingError(let description):
            return "Decoding error: \(description)"
        }
    }

    /// Host hook: when true, HTTP error descriptions report only the body size,
    /// never the body text (for apps that show errors in UI or logs). Default false.
    public static var redactsResponseBody: Bool {
        get { redactsResponseBodyValue.value }
        set { redactsResponseBodyValue.value = newValue }
    }
    private static let redactsResponseBodyValue = LockedValue(false)

    /// Renders a response body for diagnostics (upstream #202 slice): JSON bodies are
    /// re-serialized, other bodies are lossy UTF-8 decoded and JSON-quoted. Only a
    /// nil body renders as `<no body>`; present-but-invalid data is never hidden.
    ///
    /// Bare JSON fragments round-trip like Python (`123` → `123`, `"abc"` →
    /// `"abc"`) via `.fragmentsAllowed` on both read and write (macOS 10.15+,
    /// swift-corelibs too), and `/` is never escaped (`.withoutEscapingSlashes`),
    /// matching Python's `json.dumps`.
    ///
    /// Accepted divergence from upstream `8c87f22`: Python's `json.dumps`
    /// defaults emit `", "`/`": "` separators and escape non-ASCII
    /// (`ensure_ascii=True`, e.g. `\ufffd` for U+FFFD); Swift emits compact
    /// separators, sorted keys, and raw non-ASCII. Matching Python byte-for-byte
    /// would need a hand-written serializer, so the difference is accepted here
    /// (diagnostics only; the output is still valid JSON with identical content).
    static func detailString(for body: Data?) -> String {
        guard let body else { return "<no body>" }
        if let parsed = try? JSONSerialization.jsonObject(
               with: body, options: [.fragmentsAllowed]
           ),
           let reserialized = try? JSONSerialization.data(
               withJSONObject: parsed,
               options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
           ),
           let text = String(data: reserialized, encoding: .utf8) {
            return text
        }
        let lossyText = String(decoding: body, as: UTF8.self)
        if let quoted = try? JSONSerialization.data(
            withJSONObject: lossyText, options: [.withoutEscapingSlashes, .fragmentsAllowed]
        ),
           let text = String(data: quoted, encoding: .utf8) {
            return text
        }
        return lossyText
    }

    static func fromResponse(_ response: URLResponse, data: Data) -> APIError? {
        guard let http = response as? HTTPURLResponse else {
            return .nonHTTPResponse
        }
        switch http.statusCode {
        case 200...299:
            return nil
        case 401, 403:
            return .authenticationRequired(statusCode: http.statusCode, body: data)
        case 500...599:
            return .serverError(statusCode: http.statusCode, body: data)
        default:
            return .httpError(statusCode: http.statusCode, body: data)
        }
    }
}

public enum SigningError: Error, LocalizedError, Sendable {
    case invalidPEM(String)
    case keyCreationFailed(String?)
    case signingFailed(String?)

    public var errorDescription: String? {
        switch self {
        case .invalidPEM(let reason):
            "Invalid private key: \(reason)"
        case .keyCreationFailed(let reason):
            "Could not create signing key\(reason.map { ": \($0)" } ?? "")"
        case .signingFailed(let reason):
            "Could not sign request\(reason.map { ": \($0)" } ?? "")"
        }
    }
}

public enum OAuth2Error: Error, LocalizedError, Sendable {
    case invalidRedirectURL
    case unexpectedRedirect
    case authorizationFailed(code: String, description: String?)
    case missingAuthorizationCode

    public var errorDescription: String? {
        switch self {
        case .invalidRedirectURL:
            "Amazon returned an invalid OAuth redirect URL"
        case .unexpectedRedirect:
            "OAuth redirect did not come from the expected Amazon endpoint"
        case .authorizationFailed(let code, let description):
            "Amazon authorization failed (\(code))\(description.map { ": \($0)" } ?? "")"
        case .missingAuthorizationCode:
            "Amazon OAuth redirect did not contain an authorization code"
        }
    }
}

public enum ClientError: Error, LocalizedError, Sendable {
    case invalidVersion
    case fileNotFound(String)
    case fileUnreadable(path: String, reason: String)
    case noTargetDevices
    case fileChanged(expected: Int, actual: Int)
    case plaintextPersistenceDisabled
    case xmlParsingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidVersion:
            "Unsupported STK client file version"
        case .fileNotFound(let path):
            "File not found: \(path)"
        case .fileUnreadable(let path, let reason):
            "File is not readable at \(path): \(reason)"
        case .noTargetDevices:
            "No target Kindle devices were selected"
        case .fileChanged(let expected, let actual):
            "File changed before upload (expected \(expected) bytes, found \(actual))"
        case .plaintextPersistenceDisabled:
            "Plaintext Kindle credential persistence is disabled; use Keychain storage"
        case .xmlParsingFailed(let reason):
            "Could not parse device registration response: \(reason)"
        }
    }
}
