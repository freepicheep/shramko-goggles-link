// swift-tools-version: 6.0
// Linux CLI for Shramko Goggles Link (AGPL-3.0-or-later).
import PackageDescription

let package = Package(
    name: "GogglesLinuxApp",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "core", path: "../core"),
    ],
    targets: [
        .target(
            name: "GogglesLinux",
            dependencies: [
                .product(name: "GogglesProtocol", package: "core"),
                .product(name: "GogglesUSB", package: "core"),
                .product(name: "GogglesDeploy", package: "core"),
                .product(name: "GogglesStream", package: "core"),
                .product(name: "GogglesSession", package: "core"),
                .product(name: "GogglesAnalog", package: "core"),
                .product(name: "GogglesBridge", package: "core"),
                .product(name: "GogglesPhone", package: "core"),
                .product(name: "GogglesReceive", package: "core"),
                .product(name: "GogglesSupport", package: "core"),
            ]
        ),
        .executableTarget(
            name: "goggles-link",
            dependencies: [
                "GogglesLinux",
                .product(name: "GogglesUSB", package: "core"),
            ]
        ),
        .testTarget(
            name: "GogglesLinuxTests",
            dependencies: [
                "GogglesLinux",
                .product(name: "GogglesProtocol", package: "core"),
                .product(name: "GogglesUSB", package: "core"),
                .product(name: "GogglesStream", package: "core"),
                .product(name: "GogglesSupport", package: "core"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
