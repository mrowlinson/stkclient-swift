import Foundation

// MARK: - File format detection

public enum FileFormat: String, CaseIterable, Sendable {
    case epub = "EPUB"
    case pdf = "PDF"
    case mobi = "MOBI"

    public static func detect(from data: Data) -> FileFormat? {
        // PDF: starts with %PDF
        if data.count >= 4,
           data[data.startIndex] == 0x25,      // %
           data[data.startIndex + 1] == 0x50,   // P
           data[data.startIndex + 2] == 0x44,   // D
           data[data.startIndex + 3] == 0x46 {  // F
            return .pdf
        }

        // EPUB: ZIP archive (PK\x03\x04) with "mimetype" in first ~80 bytes
        if data.count >= 38,
           data[data.startIndex] == 0x50,       // P
           data[data.startIndex + 1] == 0x4B,   // K
           data[data.startIndex + 2] == 0x03,
           data[data.startIndex + 3] == 0x04 {
            let searchRange = data.startIndex..<min(data.startIndex + 80, data.endIndex)
            let searchData = data[searchRange]
            if let mimetypeBytes = "mimetype".data(using: .ascii),
               searchData.range(of: mimetypeBytes) != nil {
                return .epub
            }
        }

        // MOBI: "BOOKMOBI" at byte offset 60
        if data.count >= 68 {
            let magic = data[(data.startIndex + 60)..<(data.startIndex + 68)]
            if String(data: magic, encoding: .ascii) == "BOOKMOBI" {
                return .mobi
            }
        }

        return nil
    }

    public static func detect(at url: URL) -> FileFormat? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 80) else { return nil }
        return detect(from: data)
    }

    public static func fromExtension(_ ext: String) -> FileFormat? {
        switch ext.lowercased() {
        case "epub": return .epub
        case "pdf": return .pdf
        case "mobi": return .mobi
        default: return nil
        }
    }
}

// MARK: - Logging

public protocol STKLogger: Sendable {
    func debug(_ message: String)
    func info(_ message: String)
    func error(_ message: String)
}

#if canImport(os)
import os

public struct DefaultLogger: STKLogger {
    private let logger = os.Logger(subsystem: "com.stkclient", category: "stk")

    public init() {}

    public func debug(_ message: String) {
        logger.debug("\(message, privacy: .public)")
    }

    public func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    public func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }
}
#else
public struct DefaultLogger: STKLogger {
    public init() {}

    public func debug(_ message: String) {}

    public func info(_ message: String) {
        print("[INFO] \(message)")
    }

    public func error(_ message: String) {
        FileHandle.standardError.write(Data("[ERROR] \(message)\n".utf8))
    }
}
#endif

// MARK: - Device caching

struct DeviceCache: Codable {
    let devices: [OwnedDevice]
    let timestamp: Date
    let ttlSeconds: TimeInterval

    var isExpired: Bool {
        Date().timeIntervalSince(timestamp) > ttlSeconds
    }
}

// MARK: - Client

public struct Client {
    public let deviceInfo: DeviceInfo
    public let signer: Signer
    public let logger: STKLogger

    public init(deviceInfo: DeviceInfo, logger: STKLogger = DefaultLogger()) throws {
        self.deviceInfo = deviceInfo
        self.signer = try Signer(deviceInfo: deviceInfo)
        self.logger = logger
    }

    public func getOwnedDevices(
        useCache: Bool = true, cacheTTL: TimeInterval = 300
    ) async throws -> [OwnedDevice] {
        let cachePath = Self.cachePath

        if useCache, let cached = Self.loadDeviceCache(from: cachePath, logger: logger),
           !cached.isExpired {
            logger.debug("Using cached device list")
            return cached.devices
        }

        let devices = try await API.getListOfOwnedDevices(signer: signer).ownedDevices

        let cache = DeviceCache(devices: devices, timestamp: Date(), ttlSeconds: cacheTTL)
        Self.saveDeviceCache(cache, to: cachePath, logger: logger)

        return devices
    }

    public func sendFile(
        _ filePath: URL,
        targetDeviceSerialNumbers: [String],
        author: String,
        title: String,
        format: String,
        forceConvert: Bool = false,
        onProgress: ((Int64, Int64) -> Void)? = nil
    ) async throws -> String {
        guard let values = try? filePath.resourceValues(forKeys: [.fileSizeKey]),
              let fileSize = values.fileSize else {
            throw ClientError.fileNotFound(filePath.path)
        }

        logger.info("Requesting upload URL for \(fileSize) bytes")
        let upload = try await API.getUploadUrl(signer: signer, fileSize: fileSize)

        logger.info("Uploading file")
        try await API.uploadFile(
            url: upload.uploadUrl, fileSize: fileSize, filePath: filePath,
            onProgress: onProgress
        )

        logger.info("Sending to \(targetDeviceSerialNumbers.count) device(s)")
        let result = try await API.sendToKindle(
            signer: signer,
            stkToken: upload.stkToken,
            targetDeviceSerialNumbers: targetDeviceSerialNumbers,
            author: author,
            title: title,
            format: format,
            fileSize: fileSize,
            forceConvert: forceConvert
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
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: url.path
        )
    }

    public static let defaultClientPath = "$XDG_DATA_HOME/stkclient-swift/client.json"

    public static func resolveClientPath(_ path: String) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let dataHome = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
            ?? "\(home)/.local/share"
        let resolved = path.replacingOccurrences(of: "$XDG_DATA_HOME", with: dataHome)
        return URL(fileURLWithPath: (resolved as NSString).expandingTildeInPath)
    }

    // MARK: - Device cache helpers

    private static var cachePath: URL {
        resolveClientPath("$XDG_DATA_HOME/stkclient-swift/device_cache.json")
    }

    private static func loadDeviceCache(from url: URL, logger: STKLogger? = nil) -> DeviceCache? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try JSONDecoder().decode(DeviceCache.self, from: data)
        } catch {
            logger?.debug("Failed to decode device cache: \(error.localizedDescription)")
            return nil
        }
    }

    private static func saveDeviceCache(_ cache: DeviceCache, to url: URL, logger: STKLogger? = nil) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(cache)
            try data.write(to: url, options: .atomic)
        } catch {
            logger?.debug("Failed to write device cache: \(error.localizedDescription)")
        }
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
