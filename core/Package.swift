// swift-tools-version: 6.0
// The shared Swift core of Shramko Goggles Link (AGPL-3.0-or-later): everything but the screen capture and the
// encoder, which each platform's app hands in.
import PackageDescription

// The Mac has SHA-256 in the system and builds without downloading anything.
#if os(macOS)
let packages: [Package.Dependency] = [
    .package(url: "https://github.com/freepicheep/shramko-analog-fpv-link.git", branch: "swift-port"),
]
let hashing: [Target.Dependency] = []
#else
let packages: [Package.Dependency] = [
    .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0"),
    .package(url: "https://github.com/freepicheep/shramko-analog-fpv-link.git", branch: "swift-port"),
]
let hashing: [Target.Dependency] = [.product(name: "Crypto", package: "swift-crypto")]
#endif

let package = Package(
    name: "GogglesCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "GogglesProtocol", targets: ["GogglesProtocol"]),
        .library(name: "GogglesUSB", targets: ["GogglesUSB"]),
        .library(name: "GogglesDeploy", targets: ["GogglesDeploy"]),
        .library(name: "GogglesStream", targets: ["GogglesStream"]),
        .library(name: "GogglesSession", targets: ["GogglesSession"]),
        .library(name: "GogglesView", targets: ["GogglesView"]),
        .library(name: "GogglesAnalog", targets: ["GogglesAnalog"]),
        .library(name: "GogglesBridge", targets: ["GogglesBridge"]),
        .library(name: "GogglesPhone", targets: ["GogglesPhone"]),
        .library(name: "GogglesSupport", targets: ["GogglesSupport"]),
        .library(name: "GogglesReceive", targets: ["GogglesReceive"]),
    ],
    dependencies: packages,
    targets: [
        // Bytes in, values out: DUML, the Eyepiece protocol, the device table; and the Stop signal.
        .target(name: "GogglesProtocol"),
        // Find the goggles, read who they are, switch service mode on. Talks through `BulkLink`.
        .target(name: "GogglesUSB", dependencies: ["GogglesProtocol", "CWindowsUSB", "CLinuxUSB"]),
        // Dynamic libusb-1.0 loader on Linux. Empty stubs on every other system.
        .target(name: "CLinuxUSB", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        // The calls to Windows that Swift cannot import. Empty on every other system.
        .target(name: "CWindowsUSB", linkerSettings: [
            .linkedLibrary("cfgmgr32", .when(platforms: [.windows])), .linkedLibrary("winusb", .when(platforms: [.windows])),
            .linkedLibrary("advapi32", .when(platforms: [.windows])), .linkedLibrary("ole32", .when(platforms: [.windows])),
            .linkedLibrary("setupapi", .when(platforms: [.windows])), .linkedLibrary("newdev", .when(platforms: [.windows])),
            .linkedLibrary("shell32", .when(platforms: [.windows])),
        ]),
        // Install, stop and remove the receiver over adb, with every safety check.
        .target(name: "GogglesDeploy", dependencies: ["GogglesProtocol"] + hashing),
        // Send the picture, read the head pose, keep the goggles' watchdog informed.
        .target(name: "GogglesStream", dependencies: ["GogglesProtocol"]),
        // One whole run: goggles on USB, service mode, receiver, picture, checked stop.
        .target(name: "GogglesSession", dependencies: ["GogglesProtocol", "GogglesUSB", "GogglesDeploy", "GogglesStream"]),
        // Where the head looks, and what it sees there: 360° films and a screen fixed in space.
        .target(name: "GogglesView", dependencies: ["GogglesProtocol"]),
        // Analog FPV: signed channel, package store, runner, coexist rules and the panel state machine.
        .target(name: "GogglesAnalog", dependencies: [
            "GogglesProtocol", "GogglesUSB", "GogglesDeploy",
            .product(name: "AnalogCLI", package: "shramko-analog-fpv-link"),
        ] + hashing),
        // Virtual Flight bridge for DJI Goggles Integra (ZV901) and DJI Goggles 2 (ZV900) with 56 KB frame guard.
        .target(name: "GogglesBridge", dependencies: ["GogglesProtocol", "GogglesUSB", "GogglesStream"]),
        // Local-network phone H.264 stream gate + loopback adb-reverse TCP relay.
        .target(name: "GogglesPhone", dependencies: ["GogglesProtocol", "GogglesStream"]),
        // Support tools: update checker, privacy-first problem report, community directory, read-only N3 report, 14-language i18n.
        .target(name: "GogglesSupport", dependencies: ["GogglesProtocol"] + hashing),
        // Goggles -> PC live receiver (Goggles 3 beta): LiveView UDP/ADB relay, H.264 parser, recovery-point recorder, Screen Cast wire.
        .target(name: "GogglesReceive", dependencies: ["GogglesProtocol", "GogglesDeploy"] + hashing),
        // The tests read Golden/ where it lies: as resources, the folders broke the build on Windows (Swift 6.4).
        // Simulated goggles for several test targets.
        .target(name: "TestSupport", dependencies: ["GogglesProtocol", "GogglesDeploy", "GogglesStream"],
                path: "Tests/TestSupport"),
        .testTarget(name: "GogglesProtocolTests", dependencies: ["GogglesProtocol"], exclude: ["Golden"]),
        // DJI's USB driver as a test plays it.
        .target(name: "CFakeLibUSB0", dependencies: ["CWindowsUSB"], path: "Tests/CFakeLibUSB0"),
        .testTarget(name: "GogglesUSBTests", dependencies: ["GogglesUSB", "GogglesProtocol", "CFakeLibUSB0", "CWindowsUSB"],
                    exclude: ["Golden"]),
        .testTarget(name: "GogglesDeployTests", dependencies: ["GogglesDeploy", "GogglesProtocol", "TestSupport"],
                    exclude: ["Golden"]),
        .testTarget(name: "GogglesStreamTests", dependencies: ["GogglesStream", "GogglesProtocol", "TestSupport"],
                    exclude: ["Golden"]),
        .testTarget(name: "GogglesSessionTests",
                    dependencies: ["GogglesSession", "GogglesProtocol", "GogglesUSB", "GogglesDeploy", "GogglesStream",
                                   "TestSupport"]),
        .testTarget(name: "GogglesViewTests", dependencies: ["GogglesView", "GogglesProtocol"], exclude: ["Golden"]),
        .testTarget(name: "GogglesAnalogTests", dependencies: ["GogglesAnalog", "GogglesProtocol", "GogglesUSB", "GogglesDeploy"] + hashing,
                    exclude: ["Golden"]),
        .testTarget(name: "GogglesBridgeTests", dependencies: ["GogglesBridge", "GogglesProtocol", "GogglesUSB", "GogglesStream"]),
        .testTarget(name: "GogglesPhoneTests", dependencies: ["GogglesPhone", "GogglesProtocol", "GogglesStream"]),
        .testTarget(name: "GogglesSupportTests", dependencies: ["GogglesSupport", "GogglesProtocol"] + hashing),
        .testTarget(name: "GogglesReceiveTests", dependencies: ["GogglesReceive", "GogglesProtocol", "GogglesDeploy", "TestSupport"] + hashing),
    ],
    swiftLanguageModes: [.v6]
)
