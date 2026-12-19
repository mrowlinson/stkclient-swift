import Foundation
#if os(iOS)
import UIKit
#endif

public enum API {
    static let clientID = "658490dfb190e494030082836775981fa23be0c2425441860352ba0f55915b43002d"
    static let deviceType = "A1K6D1WRW0MALS"
    static let pid = "D21NN3GG"

    private static let rpcSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        return URLSession(configuration: configuration)
    }()

    private static let uploadSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 120
        configuration.timeoutIntervalForResource = 3_600
        return URLSession(configuration: configuration)
    }()

    private struct TokenExchangeRequest: Encodable {
        let appName = "Unknown"
        let clientDomain = "DeviceLegacy"
        let clientId = API.clientID
        let codeAlgorithm = "SHA-256"
        let codeVerifier: String
        let requestedTokenType = "access_token"
        let sourceToken: String
        let sourceTokenType = "authorization_code"

        enum CodingKeys: String, CodingKey {
            case appName = "app_name"
            case clientDomain = "client_domain"
            case clientId = "client_id"
            case codeAlgorithm = "code_algorithm"
            case codeVerifier = "code_verifier"
            case requestedTokenType = "requested_token_type"
            case sourceToken = "source_token"
            case sourceTokenType = "source_token_type"
        }
    }

    private struct TokenExchangeResponse: Decodable {
        let accessToken: String

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
        }
    }

    private static var osString: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        #if os(macOS)
        let os = "MacOSX"
        #elseif os(iOS)
        let os = "iOS"
        #elseif os(Linux)
        let os = "Linux"
        #else
        let os = "Unknown"
        #endif
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x64"
        #endif
        return "\(os)_\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)_\(arch)"
    }

    /// Host hook: device name sent at registration instead of the host/device
    /// name, which can contain owner PII. nil (default) = host/device name.
    public static var registrationDeviceName: String? {
        get { registrationDeviceNameValue.value }
        set { registrationDeviceNameValue.value = newValue }
    }
    private static let registrationDeviceNameValue = LockedValue<String?>(nil)

    private static var deviceModel: String {
        if let name = registrationDeviceName { return name }
        #if os(macOS)
        return Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        #elseif os(iOS)
        return UIDevice.current.name
        #else
        return ProcessInfo.processInfo.hostName
        #endif
    }

    static var clientInfo: [String: String] {
        [
            "appName": "ShellExtension",
            "appVersion": "1.1.1.253",
            "os": osString,
            "osArchitecture": {
                #if arch(arm64)
                return "arm64"
                #else
                return "x64"
                #endif
            }(),
        ]
    }

    // MARK: - Auth endpoints (transport retry only; auth failures do not retry)

    public static func tokenExchange(
        authorizationCode: String, codeVerifier: String
    ) async throws -> String {
        let body = TokenExchangeRequest(
            codeVerifier: codeVerifier,
            sourceToken: authorizationCode
        )
        let jsonData = try JSONEncoder().encode(body)

        var request = URLRequest(url: URL(string: "https://api.amazon.com/auth/token")!)
        request.httpMethod = "POST"
        request.httpBody = jsonData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue("api.amazon.com", forHTTPHeaderField: "x-amzn-identity-auth-domain")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let data: Data = try await withRetry {
            let (data, response) = try await rpcSession.data(for: request)
            try checkResponse(response, data: data)
            return data
        }
        do {
            return try JSONDecoder().decode(TokenExchangeResponse.self, from: data).accessToken
        } catch {
            throw APIError.decodingError(description: error.localizedDescription)
        }
    }

    private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    public static func registerDeviceWithToken(accessToken: String) async throws -> DeviceInfo {
        let serialNumber = randomDeviceSerialNumber()
        let body = "<?xml version='1.0' encoding='UTF-8'?>\n"
            + "<request><parameters>"
            + "<deviceType>\(escapeXML(deviceType))</deviceType>"
            + "<deviceSerialNumber>\(escapeXML(serialNumber))</deviceSerialNumber>"
            + "<pid>\(escapeXML(pid))</pid>"
            + "<authToken>\(escapeXML(accessToken))</authToken>"
            + "<authTokenType>AccessToken</authTokenType>"
            + "<softwareVersion>253</softwareVersion>"
            + "<os_version>\(escapeXML(osString))</os_version>"
            + "<device_model>\(escapeXML(deviceModel))</device_model>"
            + "</parameters></request>"

        var request = URLRequest(
            url: URL(string: "https://firs-ta-g7g.amazon.com/FirsProxy/registerDeviceWithToken")!
        )
        request.httpMethod = "POST"
        request.httpBody = body.data(using: .utf8)
        request.setValue("text/xml", forHTTPHeaderField: "Content-Type")
        request.setValue("", forHTTPHeaderField: "Expect")
        request.setValue("en-US,*", forHTTPHeaderField: "Accept-Language")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let data: Data = try await withRetry {
            let (data, response) = try await rpcSession.data(for: request)
            try checkResponse(response, data: data)
            return data
        }
        return try DeviceInfo.fromXML(data, registrationSerialNumber: serialNumber)
    }

    // MARK: - STK endpoints (with retry)

    static let kindleDocsBaseURL = "https://kd.amazon.com"
    static let getDeviceListPath = "/import/kindle-doc/get-device-list"
    static let uploadURLPath = "/import/upload-url"
    static let sendToKindlePath = "/import/kindle-doc/send-to-kindle"

    // Pure request-body builders (Kindle Docs API, upstream #210/#201). Kept free of
    // signing/network so tests can pin the exact wire contract; `stkRequest` sends
    // these envelopes verbatim (sorted-keys JSON, sign-exactly-what-is-sent).

    static func deviceListRequestBody() -> [String: Any] {
        ["clientInfo": clientInfo]
    }

    static func uploadURLRequestBody(fileSize: Int) -> [String: Any] {
        ["clientInfo": clientInfo, "fileSize": fileSize]
    }

    static func sendToKindleRequestBody(
        stkToken: String,
        targetDeviceSerialNumbers: [String],
        author: String,
        title: String,
        format: String,
        fileSize: Int,
        forceConvert: Bool,
        crc32: UInt32 = 0,
        sendTimeMillis: Int64
    ) -> [String: Any] {
        [
            "clientInfo": clientInfo,
            "documentMetadata": [
                "author": author,
                "crc32": crc32,
                "inputFormat": format,
                "title": title,
            ],
            "archive": true,
            "fileSize": fileSize,
            "forceConvert": forceConvert,
            "sendTimeMillis": sendTimeMillis,
            "shouldExtractWebContent": false,
            "stkToken": stkToken,
            "targetDevices": targetDeviceSerialNumbers,
        ]
    }

    public static func getListOfOwnedDevices(
        signer: Signer
    ) async throws -> GetOwnedDevicesResponse {
        let data = try await stkRequest(
            path: getDeviceListPath, signer: signer, body: deviceListRequestBody()
        )
        do {
            let response = try JSONDecoder().decode(GetOwnedDevicesResponse.self, from: data)
            try validateServiceStatus(response.statusCode)
            return response
        } catch {
            throw normalizedDecodingError(error)
        }
    }

    public static func getUploadUrl(
        signer: Signer, fileSize: Int
    ) async throws -> GetUploadUrlResponse {
        let data = try await stkRequest(
            path: uploadURLPath, signer: signer, body: uploadURLRequestBody(fileSize: fileSize)
        )
        do {
            let response = try JSONDecoder().decode(GetUploadUrlResponse.self, from: data)
            try validateServiceStatus(response.statusCode)
            guard !response.isExpired else { throw APIError.expiredUploadURL }
            return response
        } catch {
            throw normalizedDecodingError(error)
        }
    }

    public static func uploadFile(
        url: String, fileSize: Int, filePath: URL,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws {
        guard let uploadURL = URL(string: url),
              uploadURL.scheme?.lowercased() == "https" else {
            throw APIError.invalidURL(url)
        }

        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PUT"
        request.setValue("en-US,*", forHTTPHeaderField: "Accept-Language")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        try await withRetry {
            let currentSize = try regularFileSize(at: filePath)
            guard currentSize == fileSize else {
                throw ClientError.fileChanged(expected: fileSize, actual: currentSize)
            }
            let delegate = onProgress.map { UploadProgressDelegate(onProgress: $0) }
            let (data, response) = try await uploadSession.upload(
                for: request, fromFile: filePath, delegate: delegate
            )
            if let statusCode = (response as? HTTPURLResponse)?.statusCode,
               statusCode == 401 || statusCode == 403 {
                throw APIError.uploadURLRejected(statusCode: statusCode)
            }
            try checkResponse(response, data: data)
        }
    }

    /// Milliseconds since the epoch, truncated (upstream #210 uses
    /// `time.time_ns() // 1_000_000`; truncation, not rounding).
    static func sendTimeMillis(from date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970 * 1000)
    }

    public static func sendToKindle(
        signer: Signer,
        stkToken: String,
        targetDeviceSerialNumbers: [String],
        author: String,
        title: String,
        format: String,
        fileSize: Int,
        forceConvert: Bool = false,
        crc32: UInt32 = 0
    ) async throws -> SendToKindleResponse {
        // Generated once, before the retry loop inside stkRequest, so every retry
        // of this send carries the same sendTimeMillis (upstream #210 contract).
        let millis = sendTimeMillis(from: Date())
        let body = sendToKindleRequestBody(
            stkToken: stkToken,
            targetDeviceSerialNumbers: targetDeviceSerialNumbers,
            author: author,
            title: title,
            format: format,
            fileSize: fileSize,
            forceConvert: forceConvert,
            crc32: crc32,
            sendTimeMillis: millis
        )
        let data = try await stkRequest(path: sendToKindlePath, signer: signer, body: body)
        do {
            let response = try JSONDecoder().decode(SendToKindleResponse.self, from: data)
            try validateServiceStatus(response.statusCode)
            return response
        } catch {
            throw normalizedDecodingError(error)
        }
    }

    public static func logout(signer: Signer) async throws {
        let path = "/FirsProxy/disownFiona?contentDeleted=false"

        var request = URLRequest(
            url: URL(string: "https://firs-ta-g7g.amazon.com" + path)!
        )
        request.httpMethod = "GET"
        request.setValue("text/xml", forHTTPHeaderField: "Content-Type")
        request.setValue(
            try signer.digestHeaderForRequest(method: "GET", path: path, postData: ""),
            forHTTPHeaderField: "X-ADP-Request-Digest"
        )
        request.setValue(signer.adpToken, forHTTPHeaderField: "X-ADP-Authentication-Token")
        request.setValue("en-US,*", forHTTPHeaderField: "Accept-Language")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await rpcSession.data(for: request)
        try checkResponse(response, data: data)
    }

    // MARK: - Internal helpers

    /// Per-attempt serialization + request construction for `stkRequest`:
    /// sorted-keys JSON of `body`, signed exactly as sent. Pure apart from the
    /// injected `digestHeader` closure, so tests can pin the exact bytes and
    /// request shape without a key or network. Returns the request and the
    /// signed string (whose UTF-8 bytes are the request body).
    static func makeEnvelope(
        path: String,
        body: [String: Any],
        adpToken: String,
        digestHeader: (String, String, String) throws -> String
    ) throws -> (URLRequest, String) {
        let jsonData = try JSONSerialization.data(
            withJSONObject: body, options: [.sortedKeys]
        )
        guard let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw APIError.decodingError(description: "Failed to encode JSON as UTF-8")
        }

        var request = URLRequest(url: URL(string: kindleDocsBaseURL + path)!)
        request.httpMethod = "POST"
        request.httpBody = jsonData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            try digestHeader("POST", path, jsonString),
            forHTTPHeaderField: "X-ADP-Request-Digest"
        )
        request.setValue(adpToken, forHTTPHeaderField: "X-ADP-Authentication-Token")
        request.setValue("en-US,*", forHTTPHeaderField: "Accept-Language")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        return (request, jsonString)
    }

    private static func stkRequest(
        path: String, signer: Signer, body: [String: Any]
    ) async throws -> Data {
        try await withRetry {
            // `body` is the complete envelope built by the *RequestBody builders
            // (including `clientInfo`); serialization is sorted-keys and the exact
            // serialized string is what gets signed.
            let (request, _) = try makeEnvelope(
                path: path, body: body, adpToken: signer.adpToken
            ) { method, path, postData in
                try signer.digestHeaderForRequest(
                    method: method, path: path, postData: postData
                )
            }
            let (data, response) = try await rpcSession.data(for: request)
            try checkResponse(response, data: data)

            return data
        }
    }

    private static func checkResponse(_ response: URLResponse, data: Data) throws {
        if let error = APIError.fromResponse(response, data: data) {
            throw error
        }
    }

    private static func withRetry<T>(
        maxAttempts: Int = 3,
        initialDelay: TimeInterval = 1.0,
        operation: () async throws -> T
    ) async throws -> T {
        precondition(maxAttempts > 0, "maxAttempts must be positive")
        for attempt in 0..<(maxAttempts - 1) {
            do {
                return try await operation()
            } catch where isRetryable(error) {
                let delay = initialDelay * pow(2.0, Double(attempt))
                let jitter = Double.random(in: 0...0.5)
                try await Task.sleep(for: .seconds(delay + jitter))
            }
        }
        return try await operation()
    }

    static func isRetryable(_ error: any Error) -> Bool {
        if let apiError = error as? APIError {
            return apiError.isRetryable
        }
        guard let urlError = error as? URLError else { return false }
        return retryableURLErrorCodes.contains(urlError.code)
    }

    private static let retryableURLErrorCodes: Set<URLError.Code> = [
        .timedOut, .cannotConnectToHost, .networkConnectionLost,
        .notConnectedToInternet, .dnsLookupFailed, .cannotFindHost,
        .secureConnectionFailed,
    ]

    static func validateServiceStatus(_ statusCode: Int) throws {
        // STK JSON bodies use protocol status 0 for success, independent of HTTP.
        guard statusCode == 0 else {
            throw APIError.serviceError(statusCode: statusCode)
        }
    }

    private static func normalizedDecodingError(_ error: any Error) -> APIError {
        if let apiError = error as? APIError {
            return apiError
        }
        return .decodingError(description: error.localizedDescription)
    }

    static func randomDeviceSerialNumber() -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<32).map { _ in
            alphabet[Int.random(in: alphabet.indices)]
        })
    }

    static func regularFileSize(at url: URL) throws -> Int {
        do {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, let fileSize = values.fileSize else {
                throw ClientError.fileUnreadable(
                    path: url.path, reason: "path is not a regular file"
                )
            }
            return fileSize
        } catch let error as ClientError {
            throw error
        } catch {
            if !FileManager.default.fileExists(atPath: url.path) {
                throw ClientError.fileNotFound(url.path)
            }
            throw ClientError.fileUnreadable(
                path: url.path, reason: error.localizedDescription
            )
        }
    }
}

// MARK: - Upload progress delegate

final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let onProgress: @Sendable (Int64, Int64) -> Void

    init(onProgress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend != NSURLSessionTransferSizeUnknown else { return }
        onProgress(totalBytesSent, totalBytesExpectedToSend)
    }
}
