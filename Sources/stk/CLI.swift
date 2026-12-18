import ArgumentParser
import Foundation
import STKClient

@main
struct STKClientCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stk",
        abstract: "Command-line interface for Amazon's Send-to-Kindle service",
        subcommands: [Login.self, Devices.self, Send.self, Logout.self]
    )
}

struct Login: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Create a client by authenticating with OAuth2"
    )

    @Option(help: "Path to write the client details")
    var client: String = Client.defaultClientPath

    @Flag(name: .shortAndLong, help: "Overwrite existing client")
    var force: Bool = false

    func run() async throws {
        let clientPath = Client.resolveClientPath(client)

        if FileManager.default.fileExists(atPath: clientPath.path) && !force {
            FileHandle.standardError.write(
                Data("\(clientPath.path) already exists\n".utf8)
            )
            throw ExitCode.failure
        }

        if client == Client.defaultClientPath {
            try FileManager.default.createDirectory(
                at: clientPath.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
        } else if !FileManager.default.fileExists(
            atPath: clientPath.deletingLastPathComponent().path
        ) {
            FileHandle.standardError.write(
                Data(
                    "\(clientPath.deletingLastPathComponent().path) is not a directory\n"
                        .utf8)
            )
            throw ExitCode.failure
        }

        let oauth = OAuth2()
        let signinURL = oauth.getSigninURL()
        print(signinURL)
        print("Enter redirect url: ", terminator: "")
        guard let redirectURL = readLine() else {
            throw ExitCode.failure
        }
        let stkClient = try await oauth.createClient(redirectURL: redirectURL)
        try stkClient.save(to: clientPath)
    }
}

struct Devices: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "List available kindle reader devices"
    )

    @Option(help: "Path to the client details")
    var client: String = Client.defaultClientPath

    @Flag(name: .shortAndLong, help: "Show device capabilities")
    var verbose: Bool = false

    func run() async throws {
        let clientPath = Client.resolveClientPath(client)
        guard FileManager.default.fileExists(atPath: clientPath.path) else {
            FileHandle.standardError.write(
                Data("\(clientPath.path) does not exist\n".utf8)
            )
            throw ExitCode.failure
        }
        let stkClient = try Client.load(from: clientPath)
        let devices = try await stkClient.getOwnedDevices()
        for device in devices {
            if verbose {
                let caps = device.deviceCapabilities
                    .filter { $0.value }
                    .map { $0.key }
                    .sorted()
                    .joined(separator: ", ")
                print("\(device.deviceName) (\(device.deviceSerialNumber))")
                if !caps.isEmpty {
                    print("  Capabilities: \(caps)")
                }
            } else {
                print("\(device.deviceSerialNumber): \(device.deviceName)")
            }
        }
    }
}

struct Send: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Send one or more files to one or more devices"
    )

    @Option(help: "Path to the client details")
    var client: String = Client.defaultClientPath

    @Option(help: "Title of the work (defaults to filename)")
    var title: String?

    @Option(help: "Author of the work (defaults to \"Unknown\")")
    var author: String?

    @Option(help: "File format (e.g., epub, pdf, mobi). Auto-detected if omitted.")
    var format: String?

    @Flag(help: "Request server-side conversion (PDF page layout is preserved unless set)")
    var forceConvert: Bool = false

    @Option(name: .shortAndLong, parsing: .upToNextOption,
            help: "Device serial numbers or \"all\"")
    var target: [String]

    @Argument(help: "Files to send")
    var files: [String]

    private func resolveFormat(for fileURL: URL) throws -> String {
        if let format = format {
            return format.uppercased()
        } else if let detected = FileFormat.detect(at: fileURL) {
            return detected.rawValue
        } else if let fromExt = FileFormat.fromExtension(fileURL.pathExtension) {
            return fromExt.rawValue
        } else {
            throw ValidationError(
                "Could not detect format for \(fileURL.lastPathComponent). Specify --format."
            )
        }
    }

    func run() async throws {
        let clientPath = Client.resolveClientPath(client)
        guard FileManager.default.fileExists(atPath: clientPath.path) else {
            FileHandle.standardError.write(
                Data("\(clientPath.path) does not exist\n".utf8)
            )
            throw ExitCode.failure
        }
        let stkClient = try Client.load(from: clientPath)

        var targets = target
        if targets.contains("all") {
            let devices = try await stkClient.getOwnedDevices()
            targets = devices.map { $0.deviceSerialNumber }
        }

        if files.count == 1 {
            let fileURL = URL(fileURLWithPath: files[0])
            let resolvedFormat = try resolveFormat(for: fileURL)
            let resolvedTitle = title ?? fileURL.deletingPathExtension().lastPathComponent
            let resolvedAuthor = author ?? "Unknown"

            let progress: (Int64, Int64) -> Void = { sent, total in
                let pct = total > 0 ? Int(100 * sent / total) : 0
                let filled = pct / 2
                let bar = String(repeating: "#", count: filled)
                    + String(repeating: " ", count: 50 - filled)
                FileHandle.standardError.write(Data("\r[\(bar)] \(pct)%".utf8))
                if sent >= total {
                    FileHandle.standardError.write(Data("\n".utf8))
                }
            }

            _ = try await stkClient.sendFile(
                fileURL,
                targetDeviceSerialNumbers: targets,
                author: resolvedAuthor,
                title: resolvedTitle,
                format: resolvedFormat,
                forceConvert: forceConvert,
                onProgress: progress
            )
        } else {
            // Resolve all formats upfront before starting any uploads
            var fileInfos: [(url: URL, format: String, title: String, author: String)] = []
            for file in files {
                let fileURL = URL(fileURLWithPath: file)
                let resolvedFormat = try resolveFormat(for: fileURL)
                let resolvedTitle = title ?? fileURL.deletingPathExtension().lastPathComponent
                let resolvedAuthor = author ?? "Unknown"
                fileInfos.append((fileURL, resolvedFormat, resolvedTitle, resolvedAuthor))
            }

            FileHandle.standardError.write(
                Data("Uploading \(fileInfos.count) files...\n".utf8)
            )

            let forceConvert = self.forceConvert
            try await withThrowingTaskGroup(of: String.self) { group in
                for info in fileInfos {
                    group.addTask {
                        let sku = try await stkClient.sendFile(
                            info.url,
                            targetDeviceSerialNumbers: targets,
                            author: info.author,
                            title: info.title,
                            format: info.format,
                            forceConvert: forceConvert
                        )
                        FileHandle.standardError.write(
                            Data("Sent: \(info.url.lastPathComponent)\n".utf8)
                        )
                        return sku
                    }
                }
                for try await _ in group {}
            }
        }
    }
}

struct Logout: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Deauthorize and delete a client"
    )

    @Option(help: "Path to the client details")
    var client: String = Client.defaultClientPath

    func run() async throws {
        let clientPath = Client.resolveClientPath(client)
        guard FileManager.default.fileExists(atPath: clientPath.path) else {
            FileHandle.standardError.write(
                Data("\(clientPath.path) does not exist\n".utf8)
            )
            throw ExitCode.failure
        }
        let stkClient = try Client.load(from: clientPath)
        try await stkClient.logout()
        try FileManager.default.removeItem(at: clientPath)
    }
}
