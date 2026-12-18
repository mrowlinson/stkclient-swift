import XCTest

@testable import STKClient

/// Pins the Kindle Docs API wire contract (upstream #210/#201) through the pure
/// body-builder seam in `API` — no network, no signing.
final class APITests: XCTestCase {
    private static let stkToken = "9214b056b98b44238db291b3f2bb786c"
    // Upstream test_send_to_kindle mocks time.time_ns() = 1_791_823_616_665_123_456.
    private static let sendTimeMillis: Int64 = 1_791_823_616_665

    private func jsonObject(_ dictionary: [String: Any]) throws -> NSDictionary {
        let data = try JSONSerialization.data(withJSONObject: dictionary, options: [.sortedKeys])
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    func testKindleDocsBaseAndPaths() {
        XCTAssertEqual(API.kindleDocsBaseURL, "https://kd.amazon.com")
        XCTAssertEqual(API.getDeviceListPath, "/import/kindle-doc/get-device-list")
        XCTAssertEqual(API.uploadURLPath, "/import/upload-url")
        XCTAssertEqual(API.sendToKindlePath, "/import/kindle-doc/send-to-kindle")
    }

    func testDeviceListRequestBody() throws {
        let body = API.deviceListRequestBody()
        let expected = try jsonObject(["clientInfo": API.clientInfo])
        XCTAssertEqual(try jsonObject(body), expected)
    }

    func testUploadURLRequestBody() throws {
        let body = API.uploadURLRequestBody(fileSize: 100)
        let expected = try jsonObject([
            "clientInfo": API.clientInfo,
            "fileSize": 100,
        ])
        XCTAssertEqual(try jsonObject(body), expected)
    }

    private func expectedSendBody(format: String, forceConvert: Bool) -> [String: Any] {
        [
            "clientInfo": API.clientInfo,
            "documentMetadata": [
                "author": "作者",
                "crc32": 0,
                "inputFormat": format,
                "title": "Café ☕",
            ],
            "archive": true,
            "fileSize": 5688,
            "forceConvert": forceConvert,
            "sendTimeMillis": Self.sendTimeMillis,
            "shouldExtractWebContent": false,
            "stkToken": Self.stkToken,
            "targetDevices": ["A", "B"],
        ]
    }

    func testSendToKindleRequestBodyDefaultsToPreservingPDFLayout() throws {
        let body = API.sendToKindleRequestBody(
            stkToken: Self.stkToken,
            targetDeviceSerialNumbers: ["A", "B"],
            author: "作者",
            title: "Café ☕",
            format: "pdf",
            fileSize: 5688,
            forceConvert: false,
            sendTimeMillis: Self.sendTimeMillis
        )
        XCTAssertEqual(try jsonObject(body), try jsonObject(expectedSendBody(format: "pdf", forceConvert: false)))
    }

    func testSendToKindleRequestBodyWithForceConvert() throws {
        let body = API.sendToKindleRequestBody(
            stkToken: Self.stkToken,
            targetDeviceSerialNumbers: ["A", "B"],
            author: "作者",
            title: "Café ☕",
            format: "pdf",
            fileSize: 5688,
            forceConvert: true,
            sendTimeMillis: Self.sendTimeMillis
        )
        XCTAssertEqual(try jsonObject(body), try jsonObject(expectedSendBody(format: "pdf", forceConvert: true)))
    }

    func testSendToKindleRequestBodyEPUBWithForceConvert() throws {
        // forceConvert is sent as-is for any format (upstream #210 replaces the
        // interim MOBI/PDF outputFormat logic entirely).
        let body = API.sendToKindleRequestBody(
            stkToken: Self.stkToken,
            targetDeviceSerialNumbers: ["A", "B"],
            author: "作者",
            title: "Café ☕",
            format: "EPUB",
            fileSize: 5688,
            forceConvert: true,
            sendTimeMillis: Self.sendTimeMillis
        )
        XCTAssertEqual(try jsonObject(body), try jsonObject(expectedSendBody(format: "EPUB", forceConvert: true)))
    }

    // MARK: - APIError detail (upstream #202 slice)

    func testAPIErrorDetailForJSONBodyIsReserialized() {
        let error = APIError.httpError(statusCode: 403, body: Data(#"{"error":"unauthorized"}"#.utf8))
        XCTAssertEqual(error.errorDescription, #"HTTP Error 403: {"error":"unauthorized"}"#)
    }

    func testAPIErrorDetailForNonJSONBodyIsQuoted() {
        let error = APIError.httpError(statusCode: 403, body: Data("upstream \"unavailable\"\n".utf8))
        XCTAssertEqual(error.errorDescription, "HTTP Error 403: \"upstream \\\"unavailable\\\"\\n\"")
    }

    func testAPIErrorDetailForInvalidUTF8BodyIsLossyQuoted() {
        let error = APIError.httpError(statusCode: 403, body: Data([0xFF]))
        XCTAssertEqual(error.errorDescription, "HTTP Error 403: \"\u{FFFD}\"")
        XCTAssertFalse(error.errorDescription?.contains("<no body>") ?? true)
    }

    func testAPIErrorDetailForMissingAndEmptyBodies() {
        XCTAssertEqual(
            APIError.httpError(statusCode: 403, body: nil).errorDescription,
            "HTTP Error 403: <no body>"
        )
        XCTAssertEqual(
            APIError.httpError(statusCode: 403, body: Data()).errorDescription,
            "HTTP Error 403: \"\""
        )
    }

    func testAPIErrorCategoriesAndRetryabilityPreserved() {
        XCTAssertTrue(APIError.serverError(statusCode: 500, body: nil).isRetryable)
        XCTAssertTrue(APIError.httpError(statusCode: 503, body: nil).isRetryable)
        XCTAssertFalse(APIError.httpError(statusCode: 403, body: nil).isRetryable)
        XCTAssertFalse(APIError.authenticationRequired(statusCode: 403, body: nil).isRetryable)
        XCTAssertEqual(
            APIError.authenticationRequired(statusCode: 401, body: Data(#"{"error":"x"}"#.utf8)).errorDescription,
            #"HTTP Error 401: {"error":"x"}"#
        )
    }
}
