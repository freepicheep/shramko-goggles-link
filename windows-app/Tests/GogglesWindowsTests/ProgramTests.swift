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
        let bridge = try Request(["bridge", "--fps", "60", "--mbit", "16", "--goggles2-consent"])
        #expect(bridge.command == .bridge && bridge.fps == 60 && bridge.megabits == 16 && bridge.goggles2Consent)
        let phone = try Request(["phone", "--phone-bind", "192.168.1.20", "--phone-port", "42425", "--phone-code", "1234", "--phone-fps", "60"])
        #expect(phone.command == .phone && phone.phoneBind == "192.168.1.20" && phone.phoneCode == "1234" && phone.phoneFPS == 60)
        let framed = try Request(["run", "--window", "Sim", "--picture", "fill", "--zoom", "1.5", "--pan-x", "40", "--pan-y", "60", "--dim-still", "5"])
        #expect(framed.windowTitle == "Sim" && framed.picture == .fill && framed.zoom == 1.5 && framed.dimStillMinutes == 5)
        #expect(try !plain.sendsEvents && Request(["detect", "--events"]).sendsEvents)
        #expect(try Request([]).command == .help && Request(["--help"]).command == .help)
    }

    @Test(arguments: [["fly"], ["run", "--fps", "60"], ["run", "--fps"], ["run", "--mbit", "61"], ["run", "--mbit", "nan"],
                      ["run", "--output", "1.5"], ["run", "--output", "-1"], ["run", "--unknown-flag", "1"], ["uninstall", "--fps", "50"],
                      ["detect", "now"], ["restore-usb", "now"], ["driver-step", "restore"]])
    func badOptions(arguments: [String]) {
        #expect(throws: Request.Problem.self) { try Request(arguments) }
        #expect(Program.run(arguments, Places(environment: [:], program: URL(fileURLWithPath: "/x/y")), on: NoBus()) == 2)
    }

    @Test func argumentsSayWhatTheRequestSays() throws {
        var request = Request()
        (request.command, request.screen, request.fps, request.megabits) = (.run, .init(adapter: 1, output: 2), 50, 12.5)
        (request.posePort, request.sendsEvents) = (0, true)
        #expect(try Request(request.arguments) == request)
        (request.command, request.sendsEvents) = (.uninstall, false)
        #expect(request.arguments == ["uninstall"])
    }

    @Test func eventsForTheWindow() throws {
        let pipe = Pipe(), journal = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: journal) }
        let reporter = Reporter(sendsEvents: true, journal: journal, listener: pipe.fileHandleForWriting)
        reporter.say("Press Ctrl+C to stop.")
        reporter.report(.warning("hot"))
        reporter.problem(.init(.gogglesLost, "gone"))
        reporter.exit(1)
        try pipe.fileHandleForWriting.close()
        let lines = pipe.fileHandleForReading.readDataToEndOfFile().split(separator: UInt8(ascii: "\n"))
        #expect(lines.map { EventLine($0) } == [.event(.warning("hot")), .problem(.init(.gogglesLost, "gone")), .exit(1)])
        let journaled = try String(contentsOf: journal, encoding: .utf8).split(separator: "\n").map { $0.dropFirst(24) }
        #expect(journaled == ["WARNING: hot", "Problem (goggles_lost): gone"])
    }

    @Test func theDriverIsNotGivenBackWhileDJIAssistantRuns() throws {
        struct Bus: USBBus {
            var assistantRuns = false
            let restored = Locked(false)
            func devices() -> [USBDeviceDescription] { [] }
            func link(to: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) -> NoLink { fatalError() }
            func checkForAssistant() throws(USBError) { if assistantRuns { throw .assistantRuns("open") } }
            func restoreDriver(log: (String) -> Void) { restored.value = true }
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let places = Places(environment: ["LOCALAPPDATA": folder.path], program: URL(fileURLWithPath: "/x/y"))
        let closed = Bus(), open = Bus(assistantRuns: true)
        #expect(Program.run(["restore-usb"], places, on: closed) == 0 && closed.restored.value)
        #expect(Program.run(["restore-usb"], places, on: open) == 1 && !open.restored.value)
        #expect(Program.run(["detect"], places, on: open) == 1)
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
        #expect(Reporter.line(for: .device(.init(model: "DJI Goggles 3", firmware: "01.00.1400"))) == "DJI Goggles 3, firmware 01.00.1400")
        #expect(Reporter.line(for: .device(.init(isConnected: false))) == "No goggles are connected.")
        #expect(Reporter.line(for: .warning("hot")) == "WARNING: hot")
        #expect(Reporter.line(for: .state(.deploying)) == nil)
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
        #expect(nothing.adb.isEmpty && nothing.helper == nil && nothing.receiver == nil && nothing.builtinAnalogChannel == nil)

        try make("windows-native/sgl-capture-win.exe")
        try make("goggles-mods/dist/SHA256SUMS.txt")
        try make("assets/analog_channel_builtin.json")
        try make("assets/analog_channel_builtin.json.sig")
        #expect(nothing.helper?.path.hasSuffix("windows-native/sgl-capture-win.exe") == true)
        #expect(nothing.receiver?.path.hasSuffix("goggles-mods/dist") == true)
        #expect(nothing.builtinAnalogChannel?.path.hasSuffix("assets/analog_channel_builtin.json") == true)

        try make("windows-app/.build/release/sgl-capture-win.exe")
        try make("windows-app/.build/release/adb.exe")
        #expect(nothing.helper?.path.hasSuffix("release/sgl-capture-win.exe") == true)
        #expect(nothing.adb.count == 1)
        let chosen = Places(environment: ["SHRAMKO_ADB": "my-adb", "SHRAMKO_NATIVE_HELPER": "/my/helper"], program: program)
        #expect(chosen.adb.first == "my-adb" && chosen.adb.count == 2 && chosen.helper?.lastPathComponent == "helper")
    }

    @Test func analogCommandOptionsAndGate() throws {
        let status = try Request(["analog", "status"])
        #expect(status.command == .analog && status.analogAction == .status && !status.acceptRisk)
        #expect(try Request(status.arguments) == status)

        let install = try Request(["analog", "install", "--accept-risk", "--events"])
        #expect(install.command == .analog && install.analogAction == .install && install.acceptRisk && install.sendsEvents)
        #expect(try Request(install.arguments) == install)

        #expect(throws: Request.Problem.self) { try Request(["analog"]) }
        #expect(throws: Request.Problem.self) { try Request(["analog", "bogus"]) }
        #expect(throws: Request.Problem.self) { try Request(["analog", "status", "--fps", "50"]) }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let places = Places(environment: ["LOCALAPPDATA": root.path], program: URL(fileURLWithPath: "/x/y"))

        // Risk-bearing analog command without --accept-risk exits 2 (bad options).
        #expect(Program.run(["analog", "install"], places, on: NoBus()) == 2)
        // Status on clean base exits 0.
        #expect(Program.run(["analog", "status"], places, on: NoBus()) == 0)

        // Persisted Analog Keep fact blocks `goggles-link run` immediately before touching USB/adb.
        let analogDir = root.appendingPathComponent("ShramkoGogglesLink/analog")
        try FileManager.default.createDirectory(at: analogDir, withIntermediateDirectories: true)
        try Data(#"{"keep": true}"#.utf8).write(to: analogDir.appendingPathComponent("panel-state.json"))
        #expect(Program.run(["run"], places, on: NoBus()) == 1)
    }
}
