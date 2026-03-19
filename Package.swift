// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "stkclient-swift",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "STKClient", targets: ["STKClient"]),
        .executable(name: "stk", targets: ["stk"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.3.0"),
    ],
    targets: [
        .target(name: "STKClient"),
        .executableTarget(
            name: "stk",
            dependencies: [
                "STKClient",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(
            name: "STKClientTests",
            dependencies: ["STKClient"]
        ),
    ]
)
