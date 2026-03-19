import Foundation

public enum API {
    static let clientID = "658490dfb190e494030082836775981fa23be0c2425441860352ba0f55915b43002d"
    static let deviceType = "A1K6D1WRW0MALS"
    static let deviceSerialNumber = "ZYSQ37GQ5JQDAIKDZ3WYH6I74MJCVEGG"
    static let pid = "D21NN3GG"

    static let clientInfo: [String: String] = [
        "appName": "ShellExtension",
        "appVersion": "1.1.1.253",
        "os": "MacOSX_10.14.6_x64",
        "osArchitecture": "x64",
    ]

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
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError.httpError(statusCode: statusCode, body: data)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            throw APIError.httpError(statusCode: 200, body: data)
        }
        return accessToken
    }

    public static func registerDeviceWithToken(accessToken: String) async throws -> DeviceInfo {
        let body = "<?xml version='1.0' encoding='UTF-8'?>\n"
            + "<request><parameters>"
            + "<deviceType>\(deviceType)</deviceType>"
            + "<deviceSerialNumber>\(deviceSerialNumber)</deviceSerialNumber>"
            + "<pid>\(pid)</pid>"
            + "<authToken>\(accessToken)</authToken>"
            + "<authTokenType>AccessToken</authTokenType>"
            + "<softwareVersion>253</softwareVersion>"
            + "<os_version>MacOSX_10.14.6_x64</os_version>"
            + "<device_model>Maxs MacBook Pro</device_model>"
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
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError.httpError(statusCode: statusCode, body: data)
        }

        return try DeviceInfo.fromXML(data)
    }

    public static func getListOfOwnedDevices(
        signer: Signer
    ) async throws -> GetOwnedDevicesResponse {
        let data = try await stkRequest(path: "/GetListOfOwnedDevices", signer: signer, body: [:])
        return try JSONDecoder().decode(GetOwnedDevicesResponse.self, from: data)
    }

    public static func getUploadUrl(
        signer: Signer, fileSize: Int
    ) async throws -> GetUploadUrlResponse {
        let data = try await stkRequest(
            path: "/GetUploadUrl", signer: signer, body: ["fileSize": fileSize]
        )
        return try JSONDecoder().decode(GetUploadUrlResponse.self, from: data)
    }

    public static func uploadFile(url: String, fileSize: Int, filePath: URL) async throws {
        guard let uploadURL = URL(string: url) else {
            throw APIError.httpError(statusCode: 0, body: nil)
        }

        var request = URLRequest(url: uploadURL)
        request.httpMethod = "PUT"
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("en-US,*", forHTTPHeaderField: "Accept-Language")
        request.setValue(String(fileSize), forHTTPHeaderField: "Content-Length")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: filePath)
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError.httpError(statusCode: statusCode, body: data)
        }
    }

    public static func sendToKindle(
        signer: Signer,
        stkToken: String,
        targetDeviceSerialNumbers: [String],
        author: String,
        title: String,
        format: String
    ) async throws -> SendToKindleResponse {
        let body: [String: Any] = [
            "DocumentMetadata": [
                "author": author,
                "crc32": 0,
                "inputFormat": format,
                "title": title,
            ],
            "archive": true,
            "deliveryMechanism": "WIFI",
            "outputFormat": "MOBI",
            "stkToken": stkToken,
            "targetDevices": targetDeviceSerialNumbers,
        ]
        let data = try await stkRequest(path: "/SendToKindle", signer: signer, body: body)
        return try JSONDecoder().decode(SendToKindleResponse.self, from: data)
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
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError.httpError(statusCode: statusCode, body: data)
        }
    }

    private static func stkRequest(
        path: String, signer: Signer, body: [String: Any]
    ) async throws -> Data {
        var merged: [String: Any] = ["ClientInfo": clientInfo]
        for (key, value) in body {
            merged[key] = value
        }

        let jsonData = try JSONSerialization.data(
            withJSONObject: merged, options: [.prettyPrinted, .sortedKeys]
        )
        let jsonString = String(data: jsonData, encoding: .utf8)!

        var request = URLRequest(url: URL(string: "https://stkservice.amazon.com" + path)!)
        request.httpMethod = "POST"
        request.httpBody = jsonData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            try signer.digestHeaderForRequest(method: "POST", path: path, postData: jsonString),
            forHTTPHeaderField: "X-ADP-Request-Digest"
        )
        request.setValue(signer.adpToken, forHTTPHeaderField: "X-ADP-Authentication-Token")
        request.setValue("en-US,*", forHTTPHeaderField: "Accept-Language")
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw APIError.httpError(statusCode: statusCode, body: data)
        }

        return data
    }
}
