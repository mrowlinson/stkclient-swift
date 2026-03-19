import Foundation

public struct Client {
    public let deviceInfo: DeviceInfo
    public let signer: Signer

    public init(deviceInfo: DeviceInfo) throws {
        self.deviceInfo = deviceInfo
        self.signer = try Signer(deviceInfo: deviceInfo)
    }

    public func getOwnedDevices() async throws -> [OwnedDevice] {
        try await API.getListOfOwnedDevices(signer: signer).ownedDevices
    }

    public func sendFile(
        _ filePath: URL,
        targetDeviceSerialNumbers: [String],
        author: String,
        title: String,
        format: String
    ) async throws -> String {
        let values = try filePath.resourceValues(forKeys: [.fileSizeKey])
        guard let fileSize = values.fileSize else {
            throw ClientError.fileNotFound(filePath.path)
        }

        let upload = try await API.getUploadUrl(signer: signer, fileSize: fileSize)
        try await API.uploadFile(url: upload.uploadUrl, fileSize: fileSize, filePath: filePath)
        let result = try await API.sendToKindle(
            signer: signer,
            stkToken: upload.stkToken,
            targetDeviceSerialNumbers: targetDeviceSerialNumbers,
            author: author,
            title: title,
            format: format
        )
        return result.sku
    }

    public func logout() async throws {
        try await API.logout(signer: signer)
    }

    public static func load(from url: URL) throws -> Client {
        let data = try Data(contentsOf: url)
        let clientFile = try JSONDecoder().decode(ClientFile.self, from: data)
        guard clientFile.version == 1 else {
            throw ClientError.invalidVersion
        }
        return try Client(deviceInfo: clientFile.deviceInfo)
    }

    public func save(to url: URL) throws {
        let clientFile = ClientFile(version: 1, deviceInfo: deviceInfo)
        let data = try JSONEncoder().encode(clientFile)
        try data.write(to: url)
    }

    public static let defaultClientPath = "$XDG_DATA_HOME/stkclient-swift/client.json"

    public static func resolveClientPath(_ path: String) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dataHome = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
            ?? "\(home)/.local/share"
        let resolved = path.replacingOccurrences(of: "$XDG_DATA_HOME", with: dataHome)
        return URL(fileURLWithPath: (resolved as NSString).expandingTildeInPath)
    }
}

struct ClientFile: Codable {
    let version: Int
    let deviceInfo: DeviceInfo

    enum CodingKeys: String, CodingKey {
        case version
        case deviceInfo = "device_info"
    }
}
