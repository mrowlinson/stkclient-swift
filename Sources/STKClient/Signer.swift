import CryptoKit
import Foundation
import Security

public struct Signer {
    private let privateKey: SecKey
    public let adpToken: String

    public init(deviceInfo: DeviceInfo) throws {
        self.privateKey = try Self.loadPKCS1PrivateKey(pem: deviceInfo.devicePrivateKey)
        self.adpToken = deviceInfo.adpToken
    }

    public func digestHeaderForRequest(
        method: String,
        path: String,
        postData: String,
        signingDate: String? = nil
    ) throws -> String {
        let date = signingDate ?? Self.getSigningDate()
        let sigData = [method, path, date, postData, adpToken].joined(separator: "\n")
        let hash = SHA256.hash(data: Data(sigData.utf8))

        // Padding matches Python's signer.py hex string exactly: 0x01 + 221 bytes of 0xFF + 0x00
        // Total pad: 223 bytes + 32 byte hash = 255 bytes. Prepend 0x00 for 256-byte SecKey block.
        var padded = Data(capacity: 256)
        padded.append(0x00)
        padded.append(0x01)
        padded.append(contentsOf: [UInt8](repeating: 0xFF, count: 221))
        padded.append(0x00)
        padded.append(contentsOf: hash)

        var error: Unmanaged<CFError>?
        guard let result = SecKeyCreateSignature(
            privateKey, .rsaSignatureRaw, padded as CFData, &error
        ) else {
            throw SigningError.signingFailed(error?.takeRetainedValue())
        }

        var signatureBytes = result as Data
        let blockSize = SecKeyGetBlockSize(privateKey)
        if signatureBytes.count < blockSize {
            signatureBytes = Data(count: blockSize - signatureBytes.count) + signatureBytes
        }

        let base64Sig = signatureBytes.base64EncodedString()
        return "\(base64Sig):\(date)"
    }

    static func getSigningDate() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date())
    }

    static func loadPKCS1PrivateKey(pem: String) throws -> SecKey {
        let base64 = pem
            .replacingOccurrences(of: "-----BEGIN RSA PRIVATE KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PRIVATE KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()

        guard let derData = Data(base64Encoded: base64) else {
            throw SigningError.invalidPEM
        }

        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
        ]

        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(derData as CFData, attributes as CFDictionary, &error)
        else {
            throw SigningError.keyCreationFailed(error?.takeRetainedValue())
        }

        return key
    }
}
