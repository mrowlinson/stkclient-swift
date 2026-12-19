// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "stkclient-swift",
    platforms: [.macOS(.v13), .iOS(.v16), .tvOS(.v16)],
    products: [
        .library(name: "STKClient", targets: ["STKClient"]),
        .executable(name: "stk", targets: ["stk"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.3.0"),
        .package(url: "https://github.com/apple/swift-crypto", from: "3.0.0"),
    ],
    targets: [
        .systemLibrary(
            name: "COpenSSL",
            pkgConfig: "openssl",
            providers: [
                .apt(["libssl-dev"]),
                .brew(["openssl"]),
            ]
        ),
        .target(
            name: "STKClient",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
                .target(name: "COpenSSL", condition: .when(platforms: [.linux])),
            ]
        ),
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
