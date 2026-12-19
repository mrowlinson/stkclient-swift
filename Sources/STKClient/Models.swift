import Foundation

public struct DeviceInfo: Codable, Sendable {
    public let devicePrivateKey: String
    public let adpToken: String
    public let deviceType: String
    public let givenName: String
    public let name: String
    public let accountPool: String
    public let userDirectedId: String
    public let userDeviceName: String
    public let homeRegion: String?
    public let registrationSerialNumber: String?

    enum CodingKeys: String, CodingKey {
        case devicePrivateKey = "device_private_key"
        case adpToken = "adp_token"
        case deviceType = "device_type"
        case givenName = "given_name"
        case name
        case accountPool = "account_pool"
        case userDirectedId = "user_directed_id"
        case userDeviceName = "user_device_name"
        case homeRegion = "home_region"
        case registrationSerialNumber = "registration_serial_number"
    }

    public init(
        devicePrivateKey: String,
        adpToken: String,
        deviceType: String,
        givenName: String,
        name: String,
        accountPool: String,
        userDirectedId: String,
        userDeviceName: String,
        homeRegion: String? = nil,
        registrationSerialNumber: String? = nil
    ) {
        self.devicePrivateKey = devicePrivateKey
        self.adpToken = adpToken
        self.deviceType = deviceType
        self.givenName = givenName
        self.name = name
        self.accountPool = accountPool
        self.userDirectedId = userDirectedId
        self.userDeviceName = userDeviceName
        self.homeRegion = homeRegion
        self.registrationSerialNumber = registrationSerialNumber
    }
}

public struct OwnedDevice: Codable, Sendable {
    public let deviceCapabilities: [String: Bool]
    public let deviceName: String
    public let deviceSerialNumber: String
}

public struct GetOwnedDevicesResponse: Decodable, Sendable {
    public let ownedDevices: [OwnedDevice]
    public let statusCode: Int
}

public struct GetUploadUrlResponse: Decodable, Sendable {
    public let expiryTime: Int
    public let statusCode: Int
    public let stkToken: String
    public let uploadUrl: String
}

public struct SendToKindleResponse: Decodable, Sendable {
    public let sku: String
    public let statusCode: Int
}

extension GetUploadUrlResponse {
    var isExpired: Bool {
        guard expiryTime > 0 else { return true }
        let timestamp = expiryTime > 10_000_000_000
            ? TimeInterval(expiryTime) / 1_000
            : TimeInterval(expiryTime)
        return timestamp <= Date().timeIntervalSince1970
    }
}
