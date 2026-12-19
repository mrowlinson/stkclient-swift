import Crypto
import Foundation
import os

#if canImport(Security)
@preconcurrency import Security
#else
import COpenSSL
#endif

// MARK: - RSA key handle for Linux (OpenSSL RSA* needs reference-counted cleanup)

#if !canImport(Security)
final class RSAKeyHandle: @unchecked Sendable {
    let pointer: OpaquePointer  // RSA*

    init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }

    deinit {
        RSA_free(pointer)
    }
}
#endif

// MARK: - Signer

public struct Signer: Sendable {
    private static let signingDateFormatterLock = OSAllocatedUnfairLock()
    nonisolated(unsafe) private static let signingDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    #if canImport(Security)
    private let privateKey: SecKey
    #else
    private let keyHandle: RSAKeyHandle
    #endif
    public let adpToken: String

    public init(deviceInfo: DeviceInfo) throws {
        #if canImport(Security)
        self.privateKey = try Self.loadPKCS1PrivateKey(pem: deviceInfo.devicePrivateKey)
        #else
        self.keyHandle = try Self.loadPKCS1PrivateKey(pem: deviceInfo.devicePrivateKey)
        #endif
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
        // This assumes a 2048-bit (256-byte) RSA key.
        let keySize: Int
        #if canImport(Security)
        keySize = SecKeyGetBlockSize(privateKey)
        #else
        keySize = Int(RSA_size(keyHandle.pointer))
        #endif

        guard keySize == 256 else {
            throw SigningError.signingFailed(
                "Expected 2048-bit RSA key, got \(keySize * 8)-bit"
            )
        }

        var padded = Data(capacity: 256)
        padded.append(0x00)
        padded.append(0x01)
        padded.append(contentsOf: [UInt8](repeating: 0xFF, count: 221))
        padded.append(0x00)
        padded.append(contentsOf: hash)

        #if canImport(Security)
        var error: Unmanaged<CFError>?
        guard let result = SecKeyCreateSignature(
            privateKey, .rsaSignatureRaw, padded as CFData, &error
        ) else {
            throw SigningError.signingFailed(
                error?.takeRetainedValue().localizedDescription
            )
        }

        var signatureBytes = result as Data
        if signatureBytes.count < keySize {
            signatureBytes = Data(count: keySize - signatureBytes.count) + signatureBytes
        }
        #else
        var signatureBytes = try rawRSASign(padded: padded)
        #endif

        let base64Sig = signatureBytes.base64EncodedString()
        return "\(base64Sig):\(date)"
    }

    static func getSigningDate() -> String {
        signingDateFormatterLock.withLock {
            signingDateFormatter.string(from: Date())
        }
    }

    // MARK: - Platform-specific key loading

    #if canImport(Security)
    static func loadPKCS1PrivateKey(pem: String) throws -> SecKey {
        let base64 = try extractPKCS1Base64(from: pem)

        guard let derData = Data(base64Encoded: base64) else {
            throw SigningError.invalidPEM("RSA private-key body is not valid base64")
        }

        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
        ]

        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(derData as CFData, attributes as CFDictionary, &error)
        else {
            throw SigningError.keyCreationFailed(
                error?.takeRetainedValue().localizedDescription
            )
        }

        return key
    }
    #else
    static func loadPKCS1PrivateKey(pem: String) throws -> RSAKeyHandle {
        let base64 = try extractPKCS1Base64(from: pem)
        let normalizedPEM = """
        -----BEGIN RSA PRIVATE KEY-----
        \(base64)
        -----END RSA PRIVATE KEY-----
        """
        let pemData = Data(normalizedPEM.utf8)
        return try pemData.withUnsafeBytes { ptr in
            guard let baseAddress = ptr.baseAddress else {
                throw SigningError.invalidPEM("RSA private-key body is empty")
            }
            guard let bio = BIO_new_mem_buf(baseAddress, Int32(pemData.count)) else {
                throw SigningError.invalidPEM("OpenSSL could not read the PEM buffer")
            }
            defer { BIO_free(bio) }

            guard let rsa = PEM_read_bio_RSAPrivateKey(bio, nil, nil, nil) else {
                throw SigningError.keyCreationFailed("OpenSSL rejected the PKCS#1 key")
            }

            return RSAKeyHandle(OpaquePointer(rsa))
        }
    }

    // Raw RSA modular exponentiation (m^d mod n) — equivalent to SecKeyCreateSignature(.rsaSignatureRaw)
    // Note: RSA_private_encrypt is deprecated in OpenSSL 3.x (EVP API preferred) but still functional.
    private func rawRSASign(padded: Data) throws -> Data {
        let rsaSize = Int(RSA_size(keyHandle.pointer))
        var output = Data(count: rsaSize)
        let result = padded.withUnsafeBytes { paddedPtr in
            output.withUnsafeMutableBytes { outPtr in
                RSA_private_encrypt(
                    Int32(padded.count),
                    paddedPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    outPtr.baseAddress!.assumingMemoryBound(to: UInt8.self),
                    OpaquePointer(keyHandle.pointer),
                    RSA_NO_PADDING
                )
            }
        }
        guard result >= 0 else {
            throw SigningError.signingFailed("OpenSSL RSA operation failed")
        }
        guard result == rsaSize else {
            throw SigningError.signingFailed(
                "Expected \(rsaSize)-byte signature, got \(result) bytes"
            )
        }
        return output
    }
    #endif

    private static func extractPKCS1Base64(from pem: String) throws -> String {
        if pem.contains("-----BEGIN PRIVATE KEY-----") {
            throw SigningError.invalidPEM("PKCS#8 keys are not supported; expected PKCS#1")
        }
        let begin = "-----BEGIN RSA PRIVATE KEY-----"
        let end = "-----END RSA PRIVATE KEY-----"
        guard let beginRange = pem.range(of: begin),
              let endRange = pem.range(of: end),
              beginRange.upperBound <= endRange.lowerBound else {
            throw SigningError.invalidPEM("missing PKCS#1 BEGIN/END markers")
        }
        let body = pem[beginRange.upperBound..<endRange.lowerBound]
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard !body.isEmpty else {
            throw SigningError.invalidPEM("RSA private-key body is empty")
        }
        return body
    }
}
