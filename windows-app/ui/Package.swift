// swift-tools-version: 6.0
// The window of Shramko Goggles Link for Windows (AGPL-3.0-or-later). A package of its own, so that goggles-link builds without
// SwiftCrossUI and what that needs. On a Mac the same window opens with AppKit, to look at it.
import PackageDescription

let package = Package(
    name: "GogglesLinkWindow",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "windows-app", path: ".."),
        // Before 1.0: a minor version may change anything.
        .package(url: "https://github.com/moreSwift/swift-cross-ui", .upToNextMinor(from: "0.11.0")),
    ],
    targets: [
        .executableTarget(
            name: "goggles-link-window",
            dependencies: [
                .product(name: "WindowLogic", package: "windows-app"),
                .product(name: "SwiftCrossUI", package: "swift-cross-ui"),
                .product(name: "DefaultBackend", package: "swift-cross-ui"),
            ],
            // A program with a window and no console.
            linkerSettings: [.unsafeFlags(["-Xlinker", "/SUBSYSTEM:WINDOWS", "-Xlinker", "/ENTRY:mainCRTStartup"],
                                          .when(platforms: [.windows]))]),
    ],
    swiftLanguageModes: [.v6]
)
