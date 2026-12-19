import Foundation
import GogglesProtocol
import GogglesSession
import GogglesUSB
import Testing
@testable import GogglesWindows

@Suite("The program")
struct ProgramTests {
    @Test func options() throws {
        let request = try Request(["run", "--output", "1", "--adapter", "2", "--fps", "50", "--mbit", "22.5", "--pose-port", "0"])
        #expect(request.command == .run && request.screen == .init(adapter: 2, output: 1))
        #expect(request.fps == 50 && request.megabits == 22.5 && request.posePort == 0)
        let plain = try Request(["run"])
        #expect(plain.fps == 100 && plain.megabits == 30 && plain.posePort == 4242 && plain.screen == .init())
        #expect(try Request([]).command == .help && Request(["--help"]).command == .help)
    }

    @Test(arguments: [["fly"], ["run", "--fps", "60"], ["run", "--fps"], ["run", "--mbit", "61"], ["run", "--mbit", "nan"],
                      ["run", "--output", "1.5"], ["run", "--output", "-1"], ["run", "--zoom", "1"], ["uninstall", "--fps", "50"],
                      ["detect", "now"]])
    func badOptions(arguments: [String]) {
        #expect(throws: Request.Problem.self) { try Request(arguments) }
        #expect(Program.run(arguments, Places(environment: [:], program: URL(fileURLWithPath: "/x/y")), on: NoBus()) == 2)
    }

    private struct NoBus: USBBus {
        func devices() -> [USBDeviceDescription] { [] }
        func link(to: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) -> NoLink { fatalError() }
    }

    private final class NoLink: BulkLink {
        let endpoints = Duml.endpoints[0], interface = 4
        func open() {}
        func close() {}
        func write(_: [UInt8], timeoutMilliseconds: Int) {}
        func read(timeoutMilliseconds: Int) -> [UInt8] { [] }
    }

    @Test func detectWithoutGoggles() {
        #expect(Program.run(["detect"], Places(environment: [:], program: URL(fileURLWithPath: "/x/y")), on: NoBus()) == 0)
    }

    @Test func whatTheUserReads() {
        #expect(Program.line(for: .device(.init(model: "DJI Goggles 3", firmware: "01.00.1400"))) == "DJI Goggles 3, firmware 01.00.1400")
        #expect(Program.line(for: .device(.init(isConnected: false))) == "No goggles are connected.")
        #expect(Program.line(for: .warning("hot")) == "WARNING: hot")
        #expect(Program.line(for: .state(.deploying)) == nil)
    }

    @Test func filesAreFoundNextToTheProgramOrInTheCheckout() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func make(_ path: String) throws {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
        let program = root.appendingPathComponent("windows-app/.build/release/goggles-link.exe")
        let nothing = Places(environment: [:], program: program)
        #expect(nothing.adb.isEmpty && nothing.helper == nil && nothing.receiver == nil)

        try make("windows-native/sgl-capture-win.exe")
        try make("goggles-mods/dist/SHA256SUMS.txt")
        #expect(nothing.helper?.path.hasSuffix("windows-native/sgl-capture-win.exe") == true)
        #expect(nothing.receiver?.path.hasSuffix("goggles-mods/dist") == true)

        try make("windows-app/.build/release/sgl-capture-win.exe")
        try make("windows-app/.build/release/adb.exe")
        #expect(nothing.helper?.path.hasSuffix("release/sgl-capture-win.exe") == true)
        #expect(nothing.adb.count == 1)
        let chosen = Places(environment: ["SHRAMKO_ADB": "my-adb", "SHRAMKO_NATIVE_HELPER": "/my/helper"], program: program)
        #expect(chosen.adb.first == "my-adb" && chosen.adb.count == 2 && chosen.helper?.lastPathComponent == "helper")
    }
}
