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

    // MARK: - Exact-bytes envelope (makeEnvelope seam)

    private func sendEnvelope(
        format: String, forceConvert: Bool
    ) throws -> (URLRequest, String) {
        let body = API.sendToKindleRequestBody(
            stkToken: Self.stkToken,
            targetDeviceSerialNumbers: ["A", "B"],
            author: "作者",
            title: "Café ☕",
            format: format,
            fileSize: 5688,
            forceConvert: forceConvert,
            sendTimeMillis: Self.sendTimeMillis
        )
        return try API.makeEnvelope(
            path: API.sendToKindlePath, body: body, adpToken: "test_adp_token"
        ) { _, _, _ in "test_signature" }
    }

    private func expectedSignedSendBody(format: String, forceConvert: Bool) -> String {
        let ci = API.clientInfo
        return "{\"archive\":true,"
            + "\"clientInfo\":{\"appName\":\"\(ci["appName"]!)\",\"appVersion\":\"\(ci["appVersion"]!)\",\"os\":\"\(ci["os"]!)\",\"osArchitecture\":\"\(ci["osArchitecture"]!)\"},"
            + "\"documentMetadata\":{\"author\":\"作者\",\"crc32\":0,\"inputFormat\":\"\(format)\",\"title\":\"Café ☕\"},"
            + "\"fileSize\":5688,\"forceConvert\":\(forceConvert),\"sendTimeMillis\":1791823616665,"
            + "\"shouldExtractWebContent\":false,\"stkToken\":\"9214b056b98b44238db291b3f2bb786c\","
            + "\"targetDevices\":[\"A\",\"B\"]}"
    }

    private func assertNoLegacyKeys(_ signed: String) {
        for key in ["ClientInfo", "DocumentMetadata", "deliveryMechanism", "outputFormat"] {
            XCTAssertFalse(
                signed.contains(key),
                "signed body must not contain legacy key \(key): \(signed)"
            )
        }
    }

    func testSendEnvelopeExactBytesPDFPreservingLayout() throws {
        let (request, signed) = try sendEnvelope(format: "pdf", forceConvert: false)
        XCTAssertEqual(signed, expectedSignedSendBody(format: "pdf", forceConvert: false))
        XCTAssertTrue(signed.contains("\"archive\":true"))
        XCTAssertTrue(signed.contains("\"forceConvert\":false"))
        XCTAssertTrue(signed.contains("\"shouldExtractWebContent\":false"))
        assertNoLegacyKeys(signed)
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://kd.amazon.com/import/kindle-doc/send-to-kindle"
        )
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.httpBody, Data(signed.utf8))
    }

    func testSendEnvelopeExactBytesEPUBWithForceConvert() throws {
        let (request, signed) = try sendEnvelope(format: "EPUB", forceConvert: true)
        XCTAssertEqual(signed, expectedSignedSendBody(format: "EPUB", forceConvert: true))
        XCTAssertTrue(signed.contains("\"archive\":true"))
        XCTAssertTrue(signed.contains("\"forceConvert\":true"))
        XCTAssertTrue(signed.contains("\"shouldExtractWebContent\":false"))
        assertNoLegacyKeys(signed)
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://kd.amazon.com/import/kindle-doc/send-to-kindle"
        )
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.httpBody, Data(signed.utf8))
    }

    func testSendTimeMillisTruncatesToWholeMillis() {
        let date = Date(timeIntervalSince1970: 1_791_823_616.665_123_456)
        XCTAssertEqual(API.sendTimeMillis(from: date), 1_791_823_616_665)
    }

    func testSendEnvelopeStableAcrossRetryAttempts() throws {
        // Production captures one body (with one sendTimeMillis) per sendToKindle
        // call and re-serializes it per retry attempt in stkRequest; two attempts
        // over the same captured body must be byte-identical.
        let body = API.sendToKindleRequestBody(
            stkToken: Self.stkToken,
            targetDeviceSerialNumbers: ["A", "B"],
            author: "作者",
            title: "Café ☕",
            format: "pdf",
            fileSize: 5688,
            forceConvert: false,
            sendTimeMillis: API.sendTimeMillis(
                from: Date(timeIntervalSince1970: 1_791_823_616.665_123_456)
            )
        )
        let digest: (String, String, String) throws -> String = { _, _, _ in "test_signature" }
        let (attempt1, signed1) = try API.makeEnvelope(
            path: API.sendToKindlePath, body: body, adpToken: "t", digestHeader: digest
        )
        let (attempt2, signed2) = try API.makeEnvelope(
            path: API.sendToKindlePath, body: body, adpToken: "t", digestHeader: digest
        )
        XCTAssertEqual(signed1, signed2)
        XCTAssertEqual(attempt1.httpBody, attempt2.httpBody)
        XCTAssertTrue(signed1.contains("\"sendTimeMillis\":1791823616665"))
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

    func testAPIErrorDetailDoesNotEscapeSlashesInURL() {
        let error = APIError.httpError(
            statusCode: 403, body: Data(#"{"url":"https://example.com/x"}"#.utf8)
        )
        XCTAssertEqual(
            error.errorDescription,
            #"HTTP Error 403: {"url":"https://example.com/x"}"#
        )
        XCTAssertFalse(error.errorDescription?.contains("\\/") ?? true)
    }

    func testAPIErrorDetailBareFragmentsRoundTrip() {
        XCTAssertEqual(
            APIError.httpError(statusCode: 403, body: Data("123".utf8)).errorDescription,
            "HTTP Error 403: 123"
        )
        XCTAssertEqual(
            APIError.httpError(statusCode: 403, body: Data(#""abc""#.utf8)).errorDescription,
            #"HTTP Error 403: "abc""#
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

    func testFromResponseMapping() {
        func response(_ statusCode: Int) -> HTTPURLResponse {
            HTTPURLResponse(
                url: URL(string: "https://example.com")!,
                statusCode: statusCode, httpVersion: nil, headerFields: nil
            )!
        }
        let body = Data()
        switch APIError.fromResponse(response(401), data: body) {
        case .authenticationRequired(let code, _):
            XCTAssertEqual(code, 401)
        default:
            XCTFail("401 should map to authenticationRequired")
        }
        switch APIError.fromResponse(response(403), data: body) {
        case .authenticationRequired(let code, _):
            XCTAssertEqual(code, 403)
        default:
            XCTFail("403 should map to authenticationRequired")
        }
        for status in [500, 503] {
            switch APIError.fromResponse(response(status), data: body) {
            case .serverError(let code, _):
                XCTAssertEqual(code, status)
            default:
                XCTFail("\(status) should map to serverError")
            }
        }
        switch APIError.fromResponse(response(404), data: body) {
        case .httpError(let code, _):
            XCTAssertEqual(code, 404)
        default:
            XCTFail("404 should map to httpError")
        }
        XCTAssertNil(APIError.fromResponse(response(200), data: body))
    }
}
