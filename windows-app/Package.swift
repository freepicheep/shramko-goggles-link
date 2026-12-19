// swift-tools-version: 6.0
// Shramko Goggles Link for Windows as a command-line program, and what its window does (AGPL-3.0-or-later). Builds on a Mac too, for the tests.
import PackageDescription

let package = Package(
    name: "GogglesLinkWindows",
    platforms: [.macOS(.v14)],
    products: [.library(name: "WindowLogic", targets: ["WindowLogic"])],
    dependencies: [.package(path: "../swift-core")],
    targets: [
        // Which screens there are: Windows' graphics system has no interface Swift can import. Empty on a Mac.
        .target(name: "CWindowsScreens", linkerSettings: [
            .linkedLibrary("dxgi", .when(platforms: [.windows])), .linkedLibrary("user32", .when(platforms: [.windows])),
        ]),
        .target(name: "GogglesWindows", dependencies: [
            "CWindowsScreens",
            .product(name: "GogglesAnalog", package: "swift-core"),
            .product(name: "GogglesProtocol", package: "swift-core"),
            .product(name: "GogglesUSB", package: "swift-core"),
            .product(name: "GogglesDeploy", package: "swift-core"),
            .product(name: "GogglesStream", package: "swift-core"),
            .product(name: "GogglesSession", package: "swift-core"),
        ]),
        // What the window in ui/ knows and does, without its looks. It runs goggles-link as a program of its own.
        .target(name: "WindowLogic", dependencies: [
            "GogglesWindows",
            .product(name: "GogglesAnalog", package: "swift-core"),
            .product(name: "GogglesDeploy", package: "swift-core"),
            .product(name: "GogglesProtocol", package: "swift-core"),
            .product(name: "GogglesSession", package: "swift-core"),
            .product(name: "GogglesStream", package: "swift-core"),
            .product(name: "GogglesUSB", package: "swift-core"),
        ]),
        .executableTarget(name: "goggles-link", dependencies: ["GogglesWindows"]),
        .testTarget(name: "GogglesWindowsTests", dependencies: [
            "GogglesWindows",
            .product(name: "GogglesAnalog", package: "swift-core"),
        ], exclude: ["Golden"]),
        .testTarget(name: "WindowLogicTests", dependencies: [
            "WindowLogic", "GogglesWindows",
            .product(name: "GogglesAnalog", package: "swift-core"),
            .product(name: "GogglesProtocol", package: "swift-core"),
            .product(name: "GogglesSession", package: "swift-core"),
            .product(name: "GogglesStream", package: "swift-core"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
