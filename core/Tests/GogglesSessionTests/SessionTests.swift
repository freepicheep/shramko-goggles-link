import Foundation
import GogglesDeploy
import GogglesProtocol
import GogglesStream
import GogglesUSB
import Testing
@testable import GogglesSession
@testable import TestSupport

/// A USB bus with at most one device on it. The goggles' answers are put together here from the protocol's own
/// handshake texts, see `Script`.
private final class FakeBus: USBBus, @unchecked Sendable {
    final class Link: BulkLink {
        let endpoints = Duml.endpoints[0], interface = 3
        private let bus: FakeBus
        private var pending: [[UInt8]] = []

        init(_ bus: FakeBus) { self.bus = bus }

        func open() throws(USBError) {
            bus.looks.with { $0 += 1 }
            if bus.driver.value.isMissing { throw .noDriver("no driver") }
            if bus.isBusy() { throw .busy("claimed") }
        }
        func close() {}

        func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError) {
            bus.written.with { $0.append(packet) }
            guard bus.answers else { return }
            if packet == Duml.serviceModeRequest() {
                bus.switched.value = true
            } else {
                pending.append(bus.reply)
            }
        }

        func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
            if bus.switched.value { throw .gone("gone") }
            return pending.isEmpty ? [] : pending.removeFirst()
        }
    }

    var name = "Goggles3-X", release: UInt16 = 0x0100
    var isConnected = Locked(true), isBusy: () -> Bool = { false }, answers = true, inServiceMode = false
    let switched = Locked(false), written = Locked<[[UInt8]]>([])
    /// What only Windows has.
    let driver = Locked(Driver()), looks = Locked(0)
    struct Driver { var isMissing = false, declines = false, hasInterface = true, assistantRuns = false, asked: [DriverUse] = [] }
    var reply: [UInt8] = Array("<dji><device id=\"E3T ZV902\"/><release version=\"01.00.1400\"/></dji>".utf8)

    func devices() throws(USBError) -> [USBDeviceDescription] {
        guard isConnected.value else { return [] }
        let bulk = USBInterface(number: 3, class: 0xFF, subclass: 0x43, protocol: 1,
                                endpoints: [Duml.endpoints[0].out, Duml.endpoints[0].in])
        let adb = USBInterface(number: 2, class: 0xFF, subclass: 0x42, protocol: 1, endpoints: [])
        return [USBDeviceDescription(productName: name, location: "1-1", release: release,
                                     interfaces: inServiceMode ? [bulk, adb] : driver.value.hasInterface ? [bulk] : [])]
    }

    func checkForAssistant() throws(USBError) {
        if driver.value.assistantRuns { throw .assistantRuns("Assistant is open") }
    }

    func installDriver(on: USBDeviceDescription, for use: DriverUse, notice: (String) -> Void) throws(USBError) -> Bool {
        driver.with { $0.asked.append(use) }
        notice("click Yes")
        if driver.value.declines { throw .noDriver("You chose No") }
        driver.with { $0.isMissing = false }
        return true
    }

    func link(to: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) -> Link { Link(self) }
}

/// adb that plays a recorded run back, and sees the goggles once `isOnline`.
private final class FakeADB: GogglesADB {
    let tape: Tape
    let online: @Sendable () -> Bool
    let background: Background
    let looked = Locked(0), tiedAgain = Locked(0)
    let listed = ["unauthorized"]

    /// The shell of the background threads.
    final class Background: GogglesShell {
        let commands = Locked<[String]>([])
        func run(_ command: String, timeout: Double) -> String {
            commands.with { $0.append(command) }
            return command.contains("thermal") ? "TZ /z 41000 cpu\n" : ""
        }
        func readBytes(_: String, timeout: Double) -> [UInt8] { [] }
        func push(_: URL, to: String) {}
        func forward(port: UInt16) {}
    }

    init(_ recording: String = "plain/install", online: @escaping @Sendable () -> Bool) {
        tape = Tape(Recordings.all.recordings[recording] == nil ? [] : Recordings.all.steps(of: recording))
        (self.online, background) = (online, Background())
    }

    func findGoggles() throws -> Bool { looked.with { $0 += 1 }; return online() }
    func tieAgain() { tiedAgain.with { $0 += 1 } }
    func uninterrupted() -> any GogglesShell { background }
    func run(_ command: String, timeout: Double) throws(Interrupted) -> String { try tape.run(command, timeout: timeout) }
    func readBytes(_ command: String, timeout: Double) throws(Interrupted) -> [UInt8] { try tape.readBytes(command, timeout: timeout) }
    func push(_ file: URL, to remote: String) throws(TransferError) { try tape.push(file, to: remote) }
    func forward(port: UInt16) throws(TransferError) { try tape.forward(port: port) }
}

@Suite("A whole run")
final class SessionTests {
    private let bus = FakeBus(), signal = StopSignal(), events = Locked<[String]>([])

    private static var fast: ServiceMode<FakeBus>.Timing {
        var timing = ServiceMode<FakeBus>.Timing()
        (timing.poll, timing.usbPoll, timing.adbPoll) = (0.002, 0.002, 0.002)
        (timing.hint, timing.giveUp, timing.busyRounds, timing.adbRounds) = (0.02, 0.05, 12, 5)
        (timing.settle, timing.afterDriver, timing.adbDriverRound) = (0.002, 0.002, 3)
        return timing
    }

    private func session(_ adb: FakeADB) -> Session<FakeBus> {
        let events = events
        return Session(bus: bus, adb: adb, files: ReceiverFiles(folder: Recordings.folder.appendingPathComponent("receiver-files")),
                       signal: signal, options: .init(), timing: Self.fast, clock: adb.tape) { event in
            events.with {
                switch event {
                case .state(let state): $0.append("state " + state.rawValue)
                case .log(let line): $0.append("log " + line)
                case .warning(let line): $0.append("warn " + line)
                case .device(let device): $0.append("device \(device.isConnected) \(device.model ?? "-") \(device.firmware ?? "-")")
                case .numbers: break
                case .picture(_, _, let fps, _): $0.append("picture \(fps)")
                }
            }
        }
    }

    private var states: [String] { events.value.filter { $0.hasPrefix("state ") }.map { String($0.dropFirst(6)) } }

    private func problem(_ body: () throws -> Void) -> SessionProblem.Code? {
        do { try body() } catch { return (error as? SessionProblem)?.code }
        return nil
    }

    private func stopOnce(_ event: String) {
        let (events, signal) = (events, signal)
        Thread.detachNewThread {
            for _ in 0..<10_000 { if events.value.contains(event) { break }; Thread.sleep(forTimeInterval: 0.001) }
            signal.request()
        }
    }

    @Test func fromUSBToTheCheckedStop() throws {
        let switched = bus.switched
        let adb = FakeADB { switched.value }
        let source = FakeSource(), goggles = FakeGoggles()
        stopOnce("state streaming")
        #expect(throws: Interrupted.self) {
            try self.session(adb).stream(from: source, options: .init(), connect: { goggles })
        }
        #expect(states == ["enabling_service", "waiting_adb", "deploying", "starting_stream", "streaming", "stopping", "stopped"])
        #expect(events.value.contains { $0.hasPrefix("device true DJI Goggles 3 ") })
        // Every step on the goggles was the recorded one, the checked stop after the stream included.
        #expect(adb.tape.difference == nil && adb.tape.left.isEmpty)
        #expect(adb.tiedAgain.value == 1)
        #expect(goggles.state.value.isClosed && bus.written.value.contains(Duml.serviceModeRequest()))
    }

    @Test func aLostConnectionStillGetsTheStop() {
        let adb = FakeADB { true }, goggles = FakeGoggles(), events = events
        Thread.detachNewThread {
            for _ in 0..<10_000 { if events.value.contains("state streaming") { break }; Thread.sleep(forTimeInterval: 0.001) }
            goggles.state.with { $0.fails = "Broken pipe" }
        }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init(), connect: { goggles }) } == .gogglesLost)
        #expect(adb.tape.difference == nil && adb.tape.left.isEmpty)
        #expect(states.suffix(2) == ["stopping", "stopped"])
        #expect(bus.written.value.isEmpty)      // in service mode already: nothing went over USB
    }

    @Test func aStopWhileWaitingTouchesNothing() {
        bus.isConnected.value = false
        let adb = FakeADB("none") { false }
        stopOnce("state waiting_usb")
        #expect(throws: Interrupted.self) { try self.session(adb).stream(from: FakeSource(), options: .init()) }
        #expect(states == ["waiting_usb", "stopped"] && adb.looked.value == 0)
    }

    @Test func tinkerglassIsLeftAlone() {
        bus.release = 0x0540
        let adb = FakeADB("none") { true }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init()) } == .tinkerglass)
        #expect(bus.written.value.isEmpty && adb.looked.value == 0)
    }

    @Test func anotherModelIsLeftAlone() {
        bus.name = "Integra-X"
        let adb = FakeADB("none") { true }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init()) } == .notGoggles3)
        #expect(bus.written.value.isEmpty && adb.looked.value == 0)
    }

    @Test func nothingIsSentWhileDJIAssistantRuns() {
        bus.driver.with { $0.assistantRuns = true }
        let adb = FakeADB("none") { true }
        for run in [{ try self.session(adb).stream(from: FakeSource(), options: .init()) }, { try self.session(adb).uninstall() },
                    { try self.session(adb).detect() }] {
            #expect(problem(run) == .assistantOpen)
        }
        #expect(bus.written.value.isEmpty && adb.looked.value == 0)
    }

    @Test func aMissingDriverIsSetUpOnceWindowsHasSettled() throws {
        bus.driver.with { $0.isMissing = true }
        let switched = bus.switched, adb = FakeADB { switched.value }
        stopOnce("state streaming")
        #expect(throws: Interrupted.self) {
            try self.session(adb).stream(from: FakeSource(), options: .init(), connect: { FakeGoggles() })
        }
        #expect(bus.driver.value.asked == [.control] && events.value.contains("warn click Yes"))
        #expect(bus.looks.value > 4 && adb.tape.difference == nil && adb.tape.left.isEmpty)
    }

    @Test func aDriverThatIsDeclinedEndsTheRun() {
        bus.driver.with { ($0.isMissing, $0.declines) = (true, true) }
        #expect(problem { try session(FakeADB("none") { false }).stream(from: FakeSource(), options: .init()) } == .noDriver)
        #expect(bus.written.value.isEmpty && bus.driver.value.asked == [.control])
    }

    @Test func adbGetsItsDriverOnce() {
        bus.inServiceMode = true
        #expect(problem { try session(FakeADB("none") { false }).stream(from: FakeSource(), options: .init()) } == .adbNeverOnline)
        #expect(bus.driver.value.asked == [.adb] && bus.written.value.isEmpty)
    }

    @Test func gogglesWithoutTheirInterfaceAreWaitedFor() {
        bus.driver.with { $0.hasInterface = false }
        stopOnce("warn The goggles are on USB, but without the interface this program talks to. Pull the USB-C cable out, wait 5 "
                 + "seconds and plug it in again. This continues by itself.")
        #expect(throws: Interrupted.self) { try self.session(FakeADB("none") { false }).stream(from: FakeSource(), options: .init()) }
        #expect(bus.written.value.isEmpty && bus.driver.value.asked.isEmpty)
    }

    @Test func silentGoggles() {
        bus.answers = false
        let adb = FakeADB("none") { false }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init()) } == .gogglesSilent)
        #expect(events.value.contains { $0.contains("switched off and only charging") })
        #expect(!bus.written.value.contains(Duml.serviceModeRequest()))
    }

    @Test func anotherProgramHoldsThem() {
        bus.isBusy = { true }
        let adb = FakeADB("none") { false }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init()) } == .usbBusy)
        #expect(states.filter { $0 == "usb_busy" }.count == 2)
    }

    @Test func adbNeverSeesThem() {
        bus.inServiceMode = true
        let adb = FakeADB("none") { false }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init()) } == .adbNeverOnline)
        #expect(bus.written.value.isEmpty)
    }

    @Test(arguments: [("write_does_not_stick", SessionProblem.Code.deploySafetyStop), ("first_push_refused", .deployRefused),
                      ("analog", .tinkerglass), ("loader_never", .deployFailed)])
    func installProblems(recording: String, code: SessionProblem.Code) {
        let adb = FakeADB(recording + "/install") { true }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init()) } == code)
        #expect(adb.tape.difference == nil && adb.tape.left.isEmpty)
    }

    @Test func gogglesThatWentAwayWhileSettingUp() {
        let looks = Locked(0)
        let adb = FakeADB("loader_never/install") { looks.with { $0 += 1; return $0 == 1 } }
        #expect(problem { try session(adb).stream(from: FakeSource(), options: .init()) } == .gogglesLost)
    }

    @Test func uninstallAndDetect() throws {
        let adb = FakeADB("files_there/uninstall") { true }
        try session(adb).uninstall()
        #expect(adb.tape.difference == nil && adb.tape.left.isEmpty)
        #expect(states.last == "done" && !signal.interrupts)
        try session(adb).detect()
        #expect(events.value.last?.hasPrefix("device true DJI Goggles 3") == true)
        #expect(!bus.written.value.contains(Duml.serviceModeRequest()))
        bus.isConnected.value = false
        try session(adb).detect()
        #expect(events.value.last == "device false - -")
    }

    @Test func aQuickCloseSendsOneRequest() {
        let adb = FakeADB { true }, goggles = FakeGoggles()
        let session = session(adb)
        session.closeQuickly(because: "test")
        #expect(adb.background.commands.value.isEmpty)
        let (events, signal) = (events, signal)
        Thread.detachNewThread {
            for _ in 0..<10_000 { if events.value.contains("state streaming") { break }; Thread.sleep(forTimeInterval: 0.001) }
            session.closeQuickly(because: "signal SIGTERM")
            signal.request()
        }
        #expect(throws: Interrupted.self) { try session.stream(from: FakeSource(), options: .init(), connect: { goggles }) }
        #expect(adb.background.commands.value.filter { $0.hasPrefix("touch ") }.count == 1)
        #expect(events.value.contains("log signal SIGTERM: asked the goggles to return to their own state now"))
    }
}
