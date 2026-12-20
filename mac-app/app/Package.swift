// swift-tools-version: 6.0
// Goggles Link for Mac (AGPL-3.0-or-later), built on Shramko Goggles Link.
import PackageDescription

let package = Package(
    name: "GogglesLink",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../core")],
    targets: [
        // Pure logic: events, state, settings, tool lookup. No AppKit, fully unit-tested.
        .target(name: "GogglesLinkCore"),
        .executableTarget(name: "GogglesLink", dependencies: [
            "GogglesLinkCore",
            .product(name: "GogglesAnalog", package: "core"),
            .product(name: "GogglesProtocol", package: "core"),
            .product(name: "GogglesUSB", package: "core"),
        ]),
        // Screen capture helper.
        .executableTarget(name: "gl-capture", dependencies: ["GogglesLinkCore"]),
        // The goggles without Python, ffmpeg and libusb: what core needs from macOS.
        .target(name: "GogglesEngine", dependencies: [
            "GogglesLinkCore",
            .product(name: "GogglesBridge", package: "core"),
            .product(name: "GogglesPhone", package: "core"),
            .product(name: "GogglesReceive", package: "core"),
            .product(name: "GogglesProtocol", package: "core"),
            .product(name: "GogglesUSB", package: "core"),
            .product(name: "GogglesDeploy", package: "core"),
            .product(name: "GogglesStream", package: "core"),
            .product(name: "GogglesSession", package: "core"),
            .product(name: "GogglesView", package: "core"),
        ]),
        // Native Swift goggles engine: same arguments, same JSON lines.
        .executableTarget(name: "gl-engine", dependencies: ["GogglesEngine"]),
        .testTarget(name: "GogglesEngineTests", dependencies: [
            "GogglesEngine", "GogglesLinkCore", .product(name: "GogglesView", package: "core"),
        ]),
        .testTarget(name: "GogglesLinkCoreTests", dependencies: ["GogglesLinkCore"]),
        .testTarget(name: "GogglesLinkAppTests", dependencies: [
            "GogglesLink", "GogglesLinkCore",
            .product(name: "GogglesAnalog", package: "core"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
