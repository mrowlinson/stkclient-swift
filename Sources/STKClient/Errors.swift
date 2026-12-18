import Foundation

public enum APIError: Error, LocalizedError {
    case httpError(statusCode: Int, body: Data?)
    case authenticationRequired(statusCode: Int, body: Data?)
    case serverError(statusCode: Int, body: Data?)
    case decodingError(underlying: any Error)

    public var isRetryable: Bool {
        switch self {
        case .serverError:
            return true
        case .httpError(let statusCode, _):
            return [408, 429, 502, 503, 504].contains(statusCode)
        case .authenticationRequired, .decodingError:
            return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .httpError(let statusCode, let body),
             .authenticationRequired(let statusCode, let body),
             .serverError(let statusCode, let body):
            return "HTTP Error \(statusCode): \(Self.detailString(for: body))"
        case .decodingError(let underlying):
            return "Decoding error: \(underlying.localizedDescription)"
        }
    }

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
            return .httpError(statusCode: 0, body: data)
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

public enum SigningError: Error {
    case invalidPEM
    case keyCreationFailed((any Error)?)
    case signingFailed((any Error)?)
}

public enum OAuth2Error: Error {
    case missingAuthorizationCode
}

public enum ClientError: Error {
    case invalidVersion
    case fileNotFound(String)
    case xmlParsingFailed(String)
}
