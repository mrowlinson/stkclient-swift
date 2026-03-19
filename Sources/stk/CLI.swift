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
            print("\(device.deviceSerialNumber): \(device.deviceName)")
        }
    }
}

struct Send: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Send a file to one or more devices"
    )

    @Option(help: "Path to the client details")
    var client: String = Client.defaultClientPath

    @Option(help: "Title of the work")
    var title: String

    @Option(help: "Author of the work")
    var author: String

    @Option(help: "File format (e.g., mobi)")
    var format: String

    @Argument(help: "File to send")
    var file: String

    @Argument(help: "Device serial numbers or \"all\"")
    var target: [String]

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

        _ = try await stkClient.sendFile(
            URL(fileURLWithPath: file),
            targetDeviceSerialNumbers: targets,
            author: author,
            title: title,
            format: format
        )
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
