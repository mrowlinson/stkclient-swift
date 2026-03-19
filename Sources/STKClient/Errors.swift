import Foundation

public enum APIError: Error, LocalizedError {
    case httpError(statusCode: Int, body: Data?)

    public var errorDescription: String? {
        switch self {
        case .httpError(let statusCode, let body):
            var msg = "HTTP Error \(statusCode)"
            if let body = body {
                if let json = try? JSONSerialization.jsonObject(with: body),
                   let jsonData = try? JSONSerialization.data(withJSONObject: json),
                   let jsonStr = String(data: jsonData, encoding: .utf8) {
                    msg += " \(jsonStr)"
                } else if let str = String(data: body, encoding: .utf8) {
                    msg += " \(str)"
                }
            }
            return msg
        }
    }
}

public enum SigningError: Error {
    case invalidPEM
    case keyCreationFailed(CFError?)
    case signingFailed(CFError?)
}

public enum OAuth2Error: Error {
    case missingAuthorizationCode
}

public enum ClientError: Error {
    case invalidVersion
    case fileNotFound(String)
    case xmlParsingFailed(String)
}
