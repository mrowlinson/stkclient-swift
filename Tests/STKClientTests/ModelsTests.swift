import XCTest

@testable import STKClient

final class ModelsTests: XCTestCase {
    func testDeviceInfoJSONRoundTrip() throws {
        let json = """
            {
                "device_private_key": "test-key",
                "adp_token": "test-token",
                "device_type": "A3VNNDO1I14V03",
                "given_name": "Patrick",
                "name": "Patrick Browne",
                "account_pool": "Amazon",
                "user_directed_id": "amzn1.account.test",
                "user_device_name": "Patrick's Device"
            }
            """
        let data = Data(json.utf8)
        let deviceInfo = try JSONDecoder().decode(DeviceInfo.self, from: data)
        XCTAssertEqual(deviceInfo.givenName, "Patrick")
        XCTAssertEqual(deviceInfo.deviceType, "A3VNNDO1I14V03")
        XCTAssertNil(deviceInfo.homeRegion)

        let encoded = try JSONEncoder().encode(deviceInfo)
        let decoded = try JSONDecoder().decode(DeviceInfo.self, from: encoded)
        XCTAssertEqual(decoded.devicePrivateKey, "test-key")
        XCTAssertEqual(decoded.adpToken, "test-token")
        XCTAssertEqual(decoded.name, "Patrick Browne")
    }

    func testDeviceInfoWithHomeRegion() throws {
        let json = """
            {
                "device_private_key": "key",
                "adp_token": "token",
                "device_type": "TYPE",
                "given_name": "Name",
                "name": "Full Name",
                "account_pool": "Amazon",
                "user_directed_id": "id",
                "user_device_name": "device",
                "home_region": "NA"
            }
            """
        let deviceInfo = try JSONDecoder().decode(DeviceInfo.self, from: Data(json.utf8))
        XCTAssertEqual(deviceInfo.homeRegion, "NA")
    }

    // Fixture shape (full RSA key, extra fields such as
    // store_authentication_cookie/country_of_residence) matches a real Amazon
    // register response; provenance is not recorded in-repo. The `parse()`
    // success guard (#213) is kept regardless: it only rejects malformed XML,
    // which real responses are not.
    // swiftlint:disable line_length
    func testDeviceInfoFromXML() throws {
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <response><store_authentication_cookie>cookie_value</store_authentication_cookie><device_private_key>-----BEGIN RSA PRIVATE KEY-----
            MIIEpAIBAAKCAQEAvHAtTGD/eW+z2OA4+g6zwGbOM2SRAa4j2T0iLvGXfo+5cNSY
            ML6ZdY+Jco6EFHSDgxzR9e9bcyQrLCS/MLhf8hKaaMAJ+7TFs9378Tq1+KcZtsDi
            gU1391OzCLmXtjoiG4J/9PM9KLoZIifSsZHQLpz4SjmRkBmjtVHxz+y2/fM2GURa
            DzTGWgRFD+Gn5Lazmju5+zpqQYyl/rAwm5aJY/CN5vsQ+GtXW5182xlPm7cZNoCC
            fDaFy5hB4hmMKkzDH6429cTS2npOw9M3NuACyvY0ci5AivI+9mMrSqpUtzPmOXs1
            Rn7h6dNOX6FWMILLGpoN2BHKJJOqSosW6O1btQIDAQABAoIBAQCzzEUsj5C0CgUM
            dkVnMwgIGQ++scI6XDIQYehv6kymkfRa2D6uo+5A4cg/6gPUkKe7PpCHnO8hGe2n
            nRhgIExL6bwzHqln5cCOMszmCyL+MlKysbBtt8Ez2EUHmi5LzYQlw4rb6gr9BTRe
            BqlejMaa82NlTzC40f4GUD3uKusfun7Gnj3W7NrtZOCOTtNnhOCLInIiuKqC2Kak
            xVfUqES8x3sRJsySwg963PaSOZHjHb/olc68WlST0SiCggZeAqc7Dg46xe5fBBkH
            1jkynDtFJgTqjG2va4PAMTgrJyJTXBHxhJLH4RS9DBqhynJW7nc2ZB+GihpxOBod
            bmGXmDkBAoGBAPUY80sLRgd8JhJzuXfH0G3FARcfea8OtgUWlwwWcI+/MEu4dYuY
            Ca3UcmBDYUV8N1EncJi95g3rICeqn1ylX54LfFuFEb8JEpK4NP0bkeSFe3ltSwIE
            rhjCkBBdTpPa17IC+8rkt2sfQ+wKtd/AtqvNqYYu8xmxS2uw0jOPVMERAoGBAMTS
            BMNF+xXP3hubB5O7h2iZKtx6u3QIO4M6ayIF2Am0KNmnURyqF/7biKSxl4AwPIwU
            7xlfCWC+5Fw6ah4Ybwf48MJEfBVaebLLHhmUzm4MOZik9Cz4bp1WFBUHyqBpFRh/
            s+ogU44NYrJFDCGnjZM0IhuBUgoHGC9Q1RMTqjBlAoGBAN7WhXToVg4+GNtT7f9y
            YxU6NUiRrG+131X2+PPbfxGikUV2+yAk5j/uVOMiv9COJDkbs6qblQt4h+6omWWB
            UdL+vFz1OnJGzGUrJ7osE9QCbIW1EapPGP6X/qVyQBv7r3pAbi9FDWJOtdFo130M
            2MiRHx1JmGr2oAzUYfjQyw0RAoGAeqXBEApgz5PL/Xna++VlGPoxalkUzNaAd2ME
            9Zucp1dcCV2pPuqDr24QNUjxdpEYedZltHKzflUWKp7AF+bz8YzgQr64b/oEUjUe
            maRQCuWVUpigDBH3pBXKx9wmGVXCLpUNgT0JtECFGz/JsoMdxvg6tNceT19iY8HE
            NXIQoL0CgYBTRvfvpD/dURR+C71e3m9lO9p4Ujrq+dw8egMIpRA0xZqWq0Uu4IqX
            tTrwis8p6GD/NeqwnI2p3s4Vu4XEu6+1QCW/3VYzrLiyQklYE3PKo62TFrO2icfa
            Tc4WRiekzEvca7vfHZhyV9M862YPUHnRGD5cUm74BkJs6fe+0Kg1og==
            -----END RSA PRIVATE KEY-----
            </device_private_key><adp_token>test_adp_token</adp_token><device_type>A3VNNDO1I14V03</device_type><given_name>Patrick</given_name><name>Patrick Browne</name><account_pool>Amazon</account_pool><country_of_residence>FR<source_of_cor>CUSTOMER_ADDRESS</source_of_cor></country_of_residence><preferred_marketplace>A13V1IB3VIYZZH</preferred_marketplace><user_directed_id>amzn1.account.AGR5QVVM3IR5IXV2CDLYSNSOC7FA</user_directed_id><user_device_name>Patrick's 2nd Android Phone</user_device_name></response>
            """
        // swiftlint:enable line_length

        let deviceInfo = try DeviceInfo.fromXML(Data(xml.utf8))
        XCTAssertEqual(deviceInfo.givenName, "Patrick")
        XCTAssertEqual(deviceInfo.name, "Patrick Browne")
        XCTAssertEqual(deviceInfo.deviceType, "A3VNNDO1I14V03")
        XCTAssertEqual(deviceInfo.accountPool, "Amazon")
        XCTAssertEqual(deviceInfo.userDirectedId, "amzn1.account.AGR5QVVM3IR5IXV2CDLYSNSOC7FA")
        XCTAssertEqual(deviceInfo.userDeviceName, "Patrick's 2nd Android Phone")
        XCTAssertEqual(deviceInfo.adpToken, "test_adp_token")
        XCTAssertTrue(deviceInfo.devicePrivateKey.contains("BEGIN RSA PRIVATE KEY"))
        XCTAssertNil(deviceInfo.homeRegion)
    }

    func testOwnedDeviceDecoding() throws {
        let json = """
            {
                "deviceCapabilities": {"hasWifi": true, "hasCellular": false},
                "deviceName": "My Kindle",
                "deviceSerialNumber": "ABC123"
            }
            """
        let device = try JSONDecoder().decode(OwnedDevice.self, from: Data(json.utf8))
        XCTAssertEqual(device.deviceName, "My Kindle")
        XCTAssertEqual(device.deviceSerialNumber, "ABC123")
        XCTAssertEqual(device.deviceCapabilities["hasWifi"], true)
        XCTAssertEqual(device.deviceCapabilities["hasCellular"], false)
    }

    func testGetOwnedDevicesResponseDecoding() throws {
        let json = """
            {
                "ownedDevices": [
                    {
                        "deviceCapabilities": {},
                        "deviceName": "Kindle 1",
                        "deviceSerialNumber": "SN1"
                    },
                    {
                        "deviceCapabilities": {},
                        "deviceName": "Kindle 2",
                        "deviceSerialNumber": "SN2"
                    }
                ],
                "statusCode": 0
            }
            """
        let response = try JSONDecoder().decode(
            GetOwnedDevicesResponse.self, from: Data(json.utf8)
        )
        XCTAssertEqual(response.statusCode, 0)
        XCTAssertEqual(response.ownedDevices.count, 2)
        XCTAssertEqual(response.ownedDevices[0].deviceName, "Kindle 1")
    }

    func testGetUploadUrlResponseDecoding() throws {
        let json = """
            {
                "expiryTime": 1234567890,
                "statusCode": 0,
                "stkToken": "token123",
                "uploadUrl": "https://s3.amazonaws.com/upload"
            }
            """
        let response = try JSONDecoder().decode(
            GetUploadUrlResponse.self, from: Data(json.utf8)
        )
        XCTAssertEqual(response.statusCode, 0)
        XCTAssertEqual(response.stkToken, "token123")
        XCTAssertEqual(response.uploadUrl, "https://s3.amazonaws.com/upload")
    }

    func testSendToKindleResponseDecoding() throws {
        let json = """
            {
                "sku": "SKU12345",
                "statusCode": 0
            }
            """
        let response = try JSONDecoder().decode(
            SendToKindleResponse.self, from: Data(json.utf8)
        )
        XCTAssertEqual(response.sku, "SKU12345")
        XCTAssertEqual(response.statusCode, 0)
    }

    func testClientFileSerialization() throws {
        let deviceInfo = DeviceInfo(
            devicePrivateKey: "key",
            adpToken: "token",
            deviceType: "TYPE",
            givenName: "Name",
            name: "Full Name",
            accountPool: "Amazon",
            userDirectedId: "id",
            userDeviceName: "device",
            homeRegion: "NA"
        )
        let clientFile = ClientFile(version: 1, deviceInfo: deviceInfo)
        let data = try JSONEncoder().encode(clientFile)
        let decoded = try JSONDecoder().decode(ClientFile.self, from: data)
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.deviceInfo.givenName, "Name")
        XCTAssertEqual(decoded.deviceInfo.homeRegion, "NA")
    }

    func testDetectPDF() {
        let data = Data([0x25, 0x50, 0x44, 0x46, 0x2D, 0x31, 0x2E, 0x34])  // %PDF-1.4
        XCTAssertEqual(FileFormat.detect(from: data), .pdf)
    }

    func testDetectEPUB() {
        // ZIP header + mimetype at offset 30
        var data = Data([0x50, 0x4B, 0x03, 0x04])  // PK\x03\x04
        data.append(Data(repeating: 0, count: 26))   // local file header padding
        data.append(Data("mimetype".utf8))            // filename
        XCTAssertEqual(FileFormat.detect(from: data), .epub)
    }

    func testDetectMOBI() {
        var data = Data(repeating: 0, count: 60)
        data.append(Data("BOOKMOBI".utf8))
        XCTAssertEqual(FileFormat.detect(from: data), .mobi)
    }

    func testDetectUnknown() {
        let data = Data("Hello, World!".utf8)
        XCTAssertNil(FileFormat.detect(from: data))
    }

    func testFormatFromExtension() {
        XCTAssertEqual(FileFormat.fromExtension("epub"), .epub)
        XCTAssertEqual(FileFormat.fromExtension("PDF"), .pdf)
        XCTAssertEqual(FileFormat.fromExtension("mobi"), .mobi)
        XCTAssertNil(FileFormat.fromExtension("txt"))
    }

    // Upstream #213: entity-expansion payloads must be rejected before parsing.
    func testDeviceInfoFromXMLRejectsEntities() {
        let xml = "<!DOCTYPE response [<!ENTITY secret \"expanded\">]><response>&secret;</response>"
        XCTAssertThrowsError(try DeviceInfo.fromXML(Data(xml.utf8))) { error in
            guard case ClientError.xmlParsingFailed(let message) = error else {
                return XCTFail("Expected ClientError.xmlParsingFailed, got \(error)")
            }
            XCTAssertTrue(message.contains("EntitiesForbidden"), "Unexpected message: \(message)")
        }
    }

    func testDeviceInfoFromXMLRejectsLowercaseDoctype() {
        let xml = "<!doctype response [<!entity secret \"expanded\">]><response>&secret;</response>"
        XCTAssertThrowsError(try DeviceInfo.fromXML(Data(xml.utf8))) { error in
            guard case ClientError.xmlParsingFailed(let message) = error else {
                return XCTFail("Expected ClientError.xmlParsingFailed, got \(error)")
            }
            XCTAssertTrue(message.contains("EntitiesForbidden"), "Unexpected message: \(message)")
        }
    }

    // UTF-16LE with BOM hides `<!DOCTYPE` from the UTF-8 text pre-scan
    // (interleaved NULs); libxml2 auto-detects the encoding, so rejection must
    // come from the parser-delegate layer.
    func testDeviceInfoFromXMLRejectsUTF16EncodedEntities() throws {
        let xml = "<!DOCTYPE response [<!ENTITY secret \"expanded\">]><response>&secret;</response>"
        var data = Data([0xFF, 0xFE]) // UTF-16LE BOM
        data.append(try XCTUnwrap(xml.data(using: .utf16LittleEndian)))
        XCTAssertThrowsError(try DeviceInfo.fromXML(data)) { error in
            guard case ClientError.xmlParsingFailed(let message) = error else {
                return XCTFail("Expected ClientError.xmlParsingFailed, got \(error)")
            }
            XCTAssertTrue(message.contains("EntitiesForbidden"), "Unexpected message: \(message)")
        }
    }

    func testDeviceInfoFromXMLRejectsMalformedXML() {
        let xml = "<response><device_private_key>truncated"
        XCTAssertThrowsError(try DeviceInfo.fromXML(Data(xml.utf8))) { error in
            guard case ClientError.xmlParsingFailed = error else {
                return XCTFail("Expected ClientError.xmlParsingFailed, got \(error)")
            }
        }
    }
}
