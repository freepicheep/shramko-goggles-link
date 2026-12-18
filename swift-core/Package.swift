// swift-tools-version: 6.0
// The shared Swift core of Shramko Goggles Link (AGPL-3.0-or-later). No AppKit, no IOKit: the USB
// transport, the screen capture and the encoder are handed in by each platform's app.
import PackageDescription

let package = Package(
    name: "GogglesCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GogglesProtocol", targets: ["GogglesProtocol"]),
        .library(name: "GogglesUSB", targets: ["GogglesUSB"]),
        .library(name: "GogglesDeploy", targets: ["GogglesDeploy"]),
        .library(name: "GogglesStream", targets: ["GogglesStream"]),
        .library(name: "GogglesSession", targets: ["GogglesSession"]),
    ],
    targets: [
        // Bytes in, values out: DUML, the Eyepiece protocol, the device table; and the Stop signal.
        .target(name: "GogglesProtocol"),
        // Find the goggles, read who they are, switch service mode on. Talks through `BulkLink`.
        .target(name: "GogglesUSB", dependencies: ["GogglesProtocol"]),
        // Install, stop and remove the receiver over adb, with every safety check.
        .target(name: "GogglesDeploy", dependencies: ["GogglesProtocol"]),
        // Send the picture, read the head pose, keep the goggles' watchdog informed.
        .target(name: "GogglesStream", dependencies: ["GogglesProtocol"]),
        // One whole run: goggles on USB, service mode, receiver, picture, checked stop.
        .target(name: "GogglesSession", dependencies: ["GogglesProtocol", "GogglesUSB", "GogglesDeploy", "GogglesStream"]),
        // Simulated goggles for several test targets.
        .target(name: "TestSupport", dependencies: ["GogglesProtocol", "GogglesDeploy", "GogglesStream"],
                path: "Tests/TestSupport"),
        .testTarget(name: "GogglesProtocolTests", dependencies: ["GogglesProtocol"], resources: [.copy("Golden")]),
        .testTarget(name: "GogglesUSBTests", dependencies: ["GogglesUSB", "GogglesProtocol"],
                    resources: [.copy("Golden")]),
        .testTarget(name: "GogglesDeployTests", dependencies: ["GogglesDeploy", "GogglesProtocol", "TestSupport"],
                    exclude: ["Golden"]),
        .testTarget(name: "GogglesStreamTests", dependencies: ["GogglesStream", "GogglesProtocol", "TestSupport"],
                    resources: [.copy("Golden")]),
        .testTarget(name: "GogglesSessionTests",
                    dependencies: ["GogglesSession", "GogglesProtocol", "GogglesUSB", "GogglesDeploy", "GogglesStream",
                                   "TestSupport"]),
    ],
    swiftLanguageModes: [.v6]
)
