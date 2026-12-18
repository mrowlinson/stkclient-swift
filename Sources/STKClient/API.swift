import Foundation

public enum API {
    static let clientID = "658490dfb190e494030082836775981fa23be0c2425441860352ba0f55915b43002d"
    static let deviceType = "A1K6D1WRW0MALS"
    static let deviceSerialNumber = "ZYSQ37GQ5JQDAIKDZ3WYH6I74MJCVEGG"
    static let pid = "D21NN3GG"

    private static var osString: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        #if os(macOS)
        let os = "MacOSX"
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

    private static var deviceModel: String {
        #if os(macOS)
        return Host.current().localizedName ?? ProcessInfo.processInfo.hostName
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

    // MARK: - Auth endpoints (no retry — auth failures are not transient)

    public static func tokenExchange(
        authorizationCode: String, codeVerifier: String
    ) async throws -> String {
        let body: [String: Any] = [
            "app_name": "Unknown",
            "client_domain": "DeviceLegacy",
            "client_id": clientID,
            "code_algorithm": "SHA-256",
            "code_verifier": codeVerifier,
            "requested_token_type": "access_token",
            "source_token": authorizationCode,
            "source_token_type": "authorization_code",
        ]
        let jsonData = try JSONSerialization.data(withJSONObject: body)

        var request = URLRequest(url: URL(string: "https://api.amazon.com/auth/token")!)
        request.httpMethod = "POST"
        request.httpBody = jsonData
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue("api.amazon.com", forHTTPHeaderField: "x-amzn-identity-auth-domain")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        try checkResponse(response, data: data)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            throw APIError.decodingError(
                underlying: DecodingError.dataCorrupted(
                    .init(codingPath: [], debugDescription: "Missing access_token in response")
                )
            )
        }
        return accessToken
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
        let body = "<?xml version='1.0' encoding='UTF-8'?>\n"
            + "<request><parameters>"
            + "<deviceType>\(escapeXML(deviceType))</deviceType>"
            + "<deviceSerialNumber>\(escapeXML(deviceSerialNumber))</deviceSerialNumber>"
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

        let (data, response) = try await URLSession.shared.data(for: request)
        try checkResponse(response, data: data)

        return try DeviceInfo.fromXML(data)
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
        sendTimeMillis: Int64
    ) -> [String: Any] {
        [
            "clientInfo": clientInfo,
            "documentMetadata": [
                "author": author,
                "crc32": 0,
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
            return try JSONDecoder().decode(GetOwnedDevicesResponse.self, from: data)
        } catch {
            throw APIError.decodingError(underlying: error)
        }
    }

    public static func getUploadUrl(
        signer: Signer, fileSize: Int
    ) async throws -> GetUploadUrlResponse {
        let data = try await stkRequest(
            path: uploadURLPath, signer: signer, body: uploadURLRequestBody(fileSize: fileSize)
        )
        do {
            return try JSONDecoder().decode(GetUploadUrlResponse.self, from: data)
        } catch {
            throw APIError.decodingError(underlying: error)
        }
    }

    public static func uploadFile(
        url: String, fileSize: Int, filePath: URL,
        onProgress: ((Int64, Int64) -> Void)? = nil
    ) async throws {
        guard let uploadURL = URL(string: url) else {
            throw APIError.httpError(statusCode: 0, body: nil)
        }

        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PUT"
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("en-US,*", forHTTPHeaderField: "Accept-Language")
        request.setValue(String(fileSize), forHTTPHeaderField: "Content-Length")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        try await withRetry {
            let delegate = onProgress.map { UploadProgressDelegate(onProgress: $0) }
            let (data, response) = try await URLSession.shared.upload(
                for: request, fromFile: filePath, delegate: delegate
            )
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
        forceConvert: Bool = false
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
            sendTimeMillis: millis
        )
        let data = try await stkRequest(path: sendToKindlePath, signer: signer, body: body)
        do {
            return try JSONDecoder().decode(SendToKindleResponse.self, from: data)
        } catch {
            throw APIError.decodingError(underlying: error)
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

        let (data, response) = try await URLSession.shared.data(for: request)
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
            throw APIError.decodingError(
                underlying: NSError(
                    domain: "STKClient", code: -1,
                    userInfo: [NSLocalizedDescriptionKey: "Failed to encode JSON as UTF-8"]
                )
            )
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
            let (data, response) = try await URLSession.shared.data(for: request)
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
        var lastError: (any Error)?
        for attempt in 0..<maxAttempts {
            do {
                return try await operation()
            } catch let error as APIError where error.isRetryable {
                lastError = error
                if attempt < maxAttempts - 1 {
                    let delay = initialDelay * pow(2.0, Double(attempt))
                    let jitter = Double.random(in: 0...0.5)
                    try await Task.sleep(nanoseconds: UInt64((delay + jitter) * 1_000_000_000))
                }
            } catch let error as URLError where [
                .timedOut, .cannotConnectToHost, .networkConnectionLost,
                .notConnectedToInternet,
            ].contains(error.code) {
                lastError = error
                if attempt < maxAttempts - 1 {
                    let delay = initialDelay * pow(2.0, Double(attempt))
                    let jitter = Double.random(in: 0...0.5)
                    try await Task.sleep(nanoseconds: UInt64((delay + jitter) * 1_000_000_000))
                }
            }
        }
        throw lastError!
    }
}

// MARK: - Upload progress delegate

final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let onProgress: (Int64, Int64) -> Void

    init(onProgress: @escaping (Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        onProgress(totalBytesSent, totalBytesExpectedToSend)
    }
}
