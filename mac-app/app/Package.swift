// swift-tools-version: 6.0
// Goggles Link for Mac (AGPL-3.0-or-later), built on Shramko Goggles Link.
import PackageDescription

let package = Package(
    name: "GogglesLink",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../swift-core")],
    targets: [
        // Pure logic: events, state, settings, tool lookup. No AppKit, fully unit-tested.
        .target(name: "GogglesLinkCore"),
        .executableTarget(name: "GogglesLink", dependencies: [
            "GogglesLinkCore",
            .product(name: "GogglesAnalog", package: "swift-core"),
            .product(name: "GogglesProtocol", package: "swift-core"),
            .product(name: "GogglesUSB", package: "swift-core"),
        ]),
        // Screen capture helper the backend starts in place of ffmpeg (backend/gl_capture.py).
        .executableTarget(name: "gl-capture", dependencies: ["GogglesLinkCore"]),
        // The goggles without Python, ffmpeg and libusb: what swift-core needs from macOS.
        .target(name: "GogglesEngine", dependencies: [
            "GogglesLinkCore",
            .product(name: "GogglesProtocol", package: "swift-core"),
            .product(name: "GogglesUSB", package: "swift-core"),
            .product(name: "GogglesDeploy", package: "swift-core"),
            .product(name: "GogglesStream", package: "swift-core"),
            .product(name: "GogglesSession", package: "swift-core"),
            .product(name: "GogglesView", package: "swift-core"),
        ]),
        // Takes the place of backend/gl_backend.py: same arguments, same JSON lines.
        .executableTarget(name: "gl-engine", dependencies: ["GogglesEngine"]),
        .testTarget(name: "GogglesEngineTests", dependencies: [
            "GogglesEngine", "GogglesLinkCore", .product(name: "GogglesView", package: "swift-core"),
        ]),
        .testTarget(name: "GogglesLinkCoreTests", dependencies: ["GogglesLinkCore"]),
        .testTarget(name: "GogglesLinkAppTests", dependencies: [
            "GogglesLink", "GogglesLinkCore",
            .product(name: "GogglesAnalog", package: "swift-core"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
