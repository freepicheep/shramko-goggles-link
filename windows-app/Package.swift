// swift-tools-version: 6.0
// Shramko Goggles Link for Windows as a command-line program (AGPL-3.0-or-later). Builds on a Mac too, for the tests.
import PackageDescription

let package = Package(
    name: "GogglesLinkWindows",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../swift-core")],
    targets: [
        .target(name: "GogglesWindows", dependencies: [
            .product(name: "GogglesProtocol", package: "swift-core"),
            .product(name: "GogglesUSB", package: "swift-core"),
            .product(name: "GogglesDeploy", package: "swift-core"),
            .product(name: "GogglesStream", package: "swift-core"),
            .product(name: "GogglesSession", package: "swift-core"),
        ]),
        .executableTarget(name: "goggles-link", dependencies: ["GogglesWindows"]),
        .testTarget(name: "GogglesWindowsTests", dependencies: ["GogglesWindows"], resources: [.copy("Golden")]),
    ],
    swiftLanguageModes: [.v6]
)
