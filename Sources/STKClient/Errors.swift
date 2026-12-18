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
    static func detailString(for body: Data?) -> String {
        guard let body else { return "<no body>" }
        if let parsed = try? JSONSerialization.jsonObject(with: body),
           let reserialized = try? JSONSerialization.data(
               withJSONObject: parsed, options: [.sortedKeys]
           ),
           let text = String(data: reserialized, encoding: .utf8) {
            return text
        }
        let lossyText = String(decoding: body, as: UTF8.self)
        // JSONSerialization rejects top-level fragments, so quote by wrapping in a
        // one-element array and stripping the brackets.
        if let wrapped = try? JSONSerialization.data(
            withJSONObject: [lossyText], options: [.withoutEscapingSlashes]
        ),
           let wrappedText = String(data: wrapped, encoding: .utf8),
           wrappedText.count >= 2 {
            return String(wrappedText.dropFirst().dropLast())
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
