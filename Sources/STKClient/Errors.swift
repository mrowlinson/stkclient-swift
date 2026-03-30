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
            let bodyStr = body.flatMap { String(data: $0, encoding: .utf8) } ?? "<no body>"
            return "HTTP Error \(statusCode): \(bodyStr)"
        case .decodingError(let underlying):
            return "Decoding error: \(underlying.localizedDescription)"
        }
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
