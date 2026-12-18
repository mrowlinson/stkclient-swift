import Foundation

extension DeviceInfo {
    public static func fromXML(_ data: Data) throws -> DeviceInfo {
        // Reject DOCTYPE declarations (upstream #213) before parsing so entity
        // expansion payloads never reach XMLParser.
        let payloadText = String(decoding: data, as: UTF8.self)
        if payloadText.range(of: "<!DOCTYPE", options: [.caseInsensitive]) != nil {
            throw ClientError.xmlParsingFailed(
                "EntitiesForbidden: DOCTYPE declarations are not allowed"
            )
        }

        let delegate = DeviceInfoXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw ClientError.xmlParsingFailed(
                "XML parse failed: \(parser.parserError?.localizedDescription ?? "unknown error")"
            )
        }

        let e = delegate.elements
        guard let devicePrivateKey = e["device_private_key"],
              let adpToken = e["adp_token"],
              let deviceType = e["device_type"],
              let givenName = e["given_name"],
              let name = e["name"],
              let accountPool = e["account_pool"],
              let userDirectedId = e["user_directed_id"],
              let userDeviceName = e["user_device_name"] else {
            let missing = ["device_private_key", "adp_token", "device_type", "given_name",
                           "name", "account_pool", "user_directed_id", "user_device_name"]
                .filter { e[$0] == nil }
            throw ClientError.xmlParsingFailed("Missing fields: \(missing.joined(separator: ", "))")
        }

        return DeviceInfo(
            devicePrivateKey: devicePrivateKey,
            adpToken: adpToken,
            deviceType: deviceType,
            givenName: givenName,
            name: name,
            accountPool: accountPool,
            userDirectedId: userDirectedId,
            userDeviceName: userDeviceName,
            homeRegion: e["home_region"]
        )
    }
}

private class DeviceInfoXMLDelegate: NSObject, XMLParserDelegate {
    private var currentText = ""
    var elements: [String: String] = [:]

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?
    ) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            elements[elementName] = trimmed
        }
    }
}
