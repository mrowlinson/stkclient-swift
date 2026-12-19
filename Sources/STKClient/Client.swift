import Crypto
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
        logger.debug("\(message, privacy: .private)")
    }

    public func info(_ message: String) {
        logger.info("\(message, privacy: .private)")
    }

    public func error(_ message: String) {
        logger.error("\(message, privacy: .private)")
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

struct DeviceCache: Codable, Sendable {
    let devices: [OwnedDevice]
    let timestamp: Date
    let ttlSeconds: TimeInterval

    func isExpired(requestedTTL: TimeInterval, now: Date = Date()) -> Bool {
        let age = now.timeIntervalSince(timestamp)
        let effectiveTTL = min(ttlSeconds, max(0, requestedTTL))
        return age < 0 || age > effectiveTTL
    }
}

// MARK: - Client

public struct Client: Sendable {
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
        let cachePath = Self.cachePath(for: deviceInfo.userDirectedId)

        if useCache, let cached = await Self.loadDeviceCache(from: cachePath, logger: logger),
           !cached.isExpired(requestedTTL: cacheTTL) {
            logger.debug("Using cached device list")
            return cached.devices
        }

        let devices = try await API.getListOfOwnedDevices(signer: signer).ownedDevices

        let cache = DeviceCache(devices: devices, timestamp: Date(), ttlSeconds: cacheTTL)
        await Self.saveDeviceCache(cache, to: cachePath, logger: logger)

        return devices
    }

    public func sendFile(
        _ filePath: URL,
        targetDeviceSerialNumbers: [String],
        author: String,
        title: String,
        format: String,
        forceConvert: Bool = false,
        onProgress: (@Sendable (Int64, Int64) -> Void)? = nil
    ) async throws -> String {
        guard !targetDeviceSerialNumbers.isEmpty else {
            throw ClientError.noTargetDevices
        }
        let inspection = try await Self.inspectFile(at: filePath)
        let fileSize = inspection.size

        logger.info("Requesting upload URL for \(fileSize) bytes")
        var upload = try await API.getUploadUrl(signer: signer, fileSize: fileSize)

        logger.info("Uploading file")
        do {
            try await API.uploadFile(
                url: upload.uploadUrl, fileSize: fileSize, filePath: filePath,
                onProgress: onProgress
            )
        } catch APIError.uploadURLRejected {
            logger.info("Upload URL rejected; requesting one fresh URL")
            upload = try await API.getUploadUrl(signer: signer, fileSize: fileSize)
            try await API.uploadFile(
                url: upload.uploadUrl, fileSize: fileSize, filePath: filePath,
                onProgress: onProgress
            )
        }

        logger.info("Sending to \(targetDeviceSerialNumbers.count) device(s)")
        let result = try await API.sendToKindle(
            signer: signer,
            stkToken: upload.stkToken,
            targetDeviceSerialNumbers: targetDeviceSerialNumbers,
            author: author,
            title: title,
            format: format,
            fileSize: fileSize,
            forceConvert: forceConvert,
            crc32: inspection.crc32
        )
        return result.sku
    }

    public func logout() async throws {
        do {
            try await API.logout(signer: signer)
        } catch {
            await Self.clearDeviceCache(for: deviceInfo.userDirectedId)
            throw error
        }
        await Self.clearDeviceCache(for: deviceInfo.userDirectedId)
    }

    public static func load(from url: URL) throws -> Client {
        let data = try Data(contentsOf: url)
        let clientFile = try JSONDecoder().decode(ClientFile.self, from: data)
        guard clientFile.version == 1 else {
            throw ClientError.invalidVersion
        }
        return try Client(deviceInfo: clientFile.deviceInfo)
    }

    /// Host hook: set false when credentials live elsewhere (e.g. Keychain);
    /// `save(to:)` then throws instead of writing plaintext. Default true.
    public static var allowsPlaintextPersistence: Bool {
        get { allowsPlaintextPersistenceValue.value }
        set { allowsPlaintextPersistenceValue.value = newValue }
    }
    private static let allowsPlaintextPersistenceValue = LockedValue(true)

    public func save(to url: URL) throws {
        guard Self.allowsPlaintextPersistence else {
            throw ClientError.plaintextPersistenceDisabled
        }
        let clientFile = ClientFile(version: 1, deviceInfo: deviceInfo)
        let data = try JSONEncoder().encode(clientFile)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: url.path
        )
    }

    public static let defaultClientPath = "$XDG_DATA_HOME/stkclient-swift/client.json"

    public static func resolveClientPath(_ path: String) -> URL {
        #if os(macOS)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        #else
        let home = NSHomeDirectory()
        #endif
        let dataHome = ProcessInfo.processInfo.environment["XDG_DATA_HOME"]
            ?? "\(home)/.local/share"
        let resolved = path.replacingOccurrences(of: "$XDG_DATA_HOME", with: dataHome)
        return URL(fileURLWithPath: (resolved as NSString).expandingTildeInPath)
    }

    // MARK: - Device cache helpers

    /// Host hook: directory for the per-account device cache, read on each use.
    /// nil (default) = `$XDG_DATA_HOME/stkclient-swift/cache`.
    public static var cacheDirectoryProvider: (@Sendable () -> URL)? {
        get { cacheDirectoryProviderValue.value }
        set { cacheDirectoryProviderValue.value = newValue }
    }
    private static let cacheDirectoryProviderValue = LockedValue<(@Sendable () -> URL)?>(nil)

    private static var cacheDirectory: URL {
        cacheDirectoryProvider?()
            ?? resolveClientPath("$XDG_DATA_HOME/stkclient-swift/cache")
    }

    static func cachePath(for accountID: String) -> URL {
        let digest = SHA256.hash(data: Data(accountID.utf8))
        let key = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("device_cache-\(key).json")
    }

    public static func clearDeviceCache() {
        try? FileManager.default.removeItem(at: cacheDirectory)
        let legacyPath = resolveClientPath("$XDG_DATA_HOME/stkclient-swift/device_cache.json")
        try? FileManager.default.removeItem(at: legacyPath)
    }

    private static func clearDeviceCache(for accountID: String) async {
        let url = cachePath(for: accountID)
        await Task.detached(priority: .utility) {
            try? FileManager.default.removeItem(at: url)
        }.value
    }

    private static func loadDeviceCache(
        from url: URL, logger: STKLogger? = nil
    ) async -> DeviceCache? {
        let result: (cache: DeviceCache?, failure: String?) = await Task.detached(priority: .utility) {
            guard FileManager.default.fileExists(atPath: url.path) else {
                return (nil, nil)
            }
            do {
                let data = try Data(contentsOf: url)
                return (try JSONDecoder().decode(DeviceCache.self, from: data), nil)
            } catch {
                return (nil, error.localizedDescription)
            }
        }.value
        if let failure = result.failure {
            logger?.debug("Failed to decode device cache: \(failure)")
        }
        return result.cache
    }

    private static func saveDeviceCache(
        _ cache: DeviceCache, to url: URL, logger: STKLogger? = nil
    ) async {
        let failure: String? = await Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                let data = try JSONEncoder().encode(cache)
                #if os(iOS)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
                #else
                try data.write(to: url, options: .atomic)
                #endif
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o600], ofItemAtPath: url.path
                )
                var excludedURL = url
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try excludedURL.setResourceValues(values)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        if let failure {
            logger?.debug("Failed to write device cache: \(failure)")
        }
    }

    struct FileInspection: Sendable {
        let size: Int
        let crc32: UInt32
    }

    static func inspectFile(at url: URL) async throws -> FileInspection {
        try await Task.detached(priority: .utility) {
            let size = try API.regularFileSize(at: url)
            let handle: FileHandle
            do {
                handle = try FileHandle(forReadingFrom: url)
            } catch {
                throw ClientError.fileUnreadable(
                    path: url.path, reason: error.localizedDescription
                )
            }
            defer { try? handle.close() }

            var crc: UInt32 = 0xFFFF_FFFF
            while let data = try handle.read(upToCount: 64 * 1_024), !data.isEmpty {
                for byte in data {
                    crc = Self.crc32Table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
                }
            }
            return FileInspection(size: size, crc32: crc ^ 0xFFFF_FFFF)
        }.value
    }

    private static let crc32Table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) == 1
                ? 0xEDB8_8320 ^ (value >> 1)
                : value >> 1
        }
        return value
    }
}

/// On-disk/Keychain envelope for a registered client (`version` 1).
public struct ClientFile: Codable, Sendable {
    public let version: Int
    public let deviceInfo: DeviceInfo

    public init(version: Int, deviceInfo: DeviceInfo) {
        self.version = version
        self.deviceInfo = deviceInfo
    }

    enum CodingKeys: String, CodingKey {
        case version
        case deviceInfo = "device_info"
    }
}

/// Lock-guarded value for the host-hook statics above.
final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}
