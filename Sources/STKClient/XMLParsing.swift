import Foundation

extension DeviceInfo {
    public static func fromXML(
        _ data: Data,
        registrationSerialNumber: String? = nil
    ) throws -> DeviceInfo {
        // Layer 1 (cheap gate): reject DOCTYPE in UTF-8-decodable payloads before
        // parsing. Divergence from upstream defusedxml (#213, `forbid_dtd=False`):
        // defusedxml allows a bare `<!DOCTYPE response>` with no entities and does
        // not text-match inside CDATA/comments; this pre-scan rejects every
        // DOCTYPE and can false-positive on the literal text there. Intentionally
        // stricter (safe side); see README.
        let payloadText = String(decoding: data, as: UTF8.self)
        if payloadText.range(of: "<!DOCTYPE", options: [.caseInsensitive]) != nil {
            throw ClientError.xmlParsingFailed(
                "EntitiesForbidden: DOCTYPE declarations are not allowed"
            )
        }

        let delegate = DeviceInfoXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        // Layer 2: parser-event rejection (defusedxml semantics). A non-UTF-8
        // encoding (e.g. UTF-16 with BOM) hides the DOCTYPE from the text
        // pre-scan but not from libxml2, so the delegate aborts on any
        // entity/DTD declaration and external entities are never resolved.
        parser.shouldResolveExternalEntities = false
        let parsed = parser.parse()
        if delegate.foundForbiddenDeclaration {
            throw ClientError.xmlParsingFailed(
                "EntitiesForbidden: entity/DTD declarations are not allowed"
            )
        }
        guard parsed else {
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
            homeRegion: e["home_region"],
            registrationSerialNumber: registrationSerialNumber
        )
    }
}

private class DeviceInfoXMLDelegate: NSObject, XMLParserDelegate {
    private struct ElementFrame {
        let name: String
        var text = ""
    }

    private var stack: [ElementFrame] = []
    var elements: [String: String] = [:]
    var foundForbiddenDeclaration = false

    private func reject(_ parser: XMLParser) {
        foundForbiddenDeclaration = true
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser,
        foundInternalEntityDeclarationWithName name: String,
        value: String?
    ) {
        reject(parser)
    }

    func parser(
        _ parser: XMLParser,
        foundExternalEntityDeclarationWithName name: String,
        publicID: String?,
        systemID: String?
    ) {
        reject(parser)
    }

    func parser(
        _ parser: XMLParser,
        foundUnparsedEntityDeclarationWithName name: String,
        publicID: String?,
        systemID: String?,
        notationName: String?
    ) {
        reject(parser)
    }

    func parser(
        _ parser: XMLParser,
        foundNotationDeclarationWithName name: String,
        publicID: String?,
        systemID: String?
    ) {
        reject(parser)
    }

    func parser(
        _ parser: XMLParser,
        resolveExternalEntityName name: String,
        systemID: String?
    ) -> Data? {
        reject(parser)
        return nil
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String] = [:]
    ) {
        stack.append(ElementFrame(name: elementName))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard !stack.isEmpty,
              let string = String(data: CDATABlock, encoding: .utf8) else { return }
        stack[stack.count - 1].text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName: String?
    ) {
        guard let frame = stack.popLast() else { return }
        let trimmed = frame.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, elements[frame.name] == nil {
            elements[frame.name] = trimmed
        }
        if !stack.isEmpty {
            stack[stack.count - 1].text += frame.text
        }
    }
}
