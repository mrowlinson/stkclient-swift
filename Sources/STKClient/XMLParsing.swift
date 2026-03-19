import Foundation

extension DeviceInfo {
    public static func fromXML(_ data: Data) throws -> DeviceInfo {
        let delegate = DeviceInfoXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()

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
    private var depth = 0
    private var currentText = ""
    var elements: [String: String] = [:]

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        depth += 1
        if depth == 2 {
            currentText = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if depth == 2 {
            currentText += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?
    ) {
        if depth == 2 {
            elements[elementName] = currentText
        }
        depth -= 1
    }
}
