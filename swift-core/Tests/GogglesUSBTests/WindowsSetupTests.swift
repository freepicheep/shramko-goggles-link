import CFakeLibUSB0
import CWindowsUSB
import GogglesProtocol
import Testing
@testable import GogglesUSB

@Suite("DJI Assistant 2 on the PC")
struct DJIAssistantTests {
    private func refusal(_ programs: [String]?, path: @escaping (Int) -> String? = { _ in nil }) -> String? {
        do { try DJIAssistant.check(programs, path: path) } catch .assistantRuns(let text) { return text } catch { return "\(error)" }
        return nil
    }

    @Test func otherProgramsDoNotMatter() {
        #expect(refusal(["System", "explorer.exe", "DJI Assistant.txt"]) == nil)
        #expect(refusal(["DJIService.exe"], path: { _ in #"C:\Program Files\DJI Fly\DJIService.exe"# }) == nil)
    }

    @Test func itsWindowCountsFromAnyFolder() throws {
        let text = try #require(refusal(["a.exe", "DJIBrowser.exe", "DJI Assistant 2.exe", "djibrowser.exe"]) { _ in #"D:\Anna\x.exe"# })
        #expect(text.hasSuffix("Running now: DJI Assistant 2.exe, DJIBrowser.exe") && !text.contains("Anna"))
    }

    @Test func itsServiceCountsInItsFolderOrAnUnknownOne() {
        let programs = ["a.exe", "DJIService.exe"]
        #expect(refusal(programs) { $0 == 1 ? #"C:\Program Files (x86)\DJI ASSISTANT 2\DJIService.exe"# : "" } != nil)
        #expect(refusal(programs) { _ in nil } != nil)
    }

    @Test func aListThatCannotBeReadCountsAsRunning() {
        #expect(refusal(nil)?.contains("Could not check") == true)
    }
}

/// The fake library is one for all tests.
@Suite("The driver of DJI Assistant 2", .serialized)
struct LibUSB0Tests {
    private let control = Duml.endpoints[0]

    private func open(_ form: fake_form = FAKE_DJI, _ strings: fake_strings = FAKE_NAMED, busy: Bool = false,
                      isOnly: Bool = true) throws(USBError) -> LibUSB0Handle? {
        try LibUSB0(library: fake_library(form, strings, busy)).open(control, of: "Goggles3-X", isOnly: isOnly)
    }

    @Test(arguments: [FAKE_STOCK, FAKE_DJI]) func bothFormsOfTheList(form: fake_form) throws {
        let handle = try #require(try open(form, isOnly: false))
        #expect(handle.isProven && fake_claimed_interface() == 4 && fake_open_count() == 1)
        #expect(fake_requests() == 3)           // the languages, the interface's name, the product's name
        handle.close()
        handle.close()
        #expect(fake_claimed_interface() == -1 && fake_open_count() == 0)
    }

    @Test func anUnknownFormIsNotGuessed() {
        #expect(throws: USBError.unusable("its list of devices has an unknown form")) { try open(FAKE_UNKNOWN) }
    }

    @Test(arguments: [true, false]) func anotherDeviceIsLeftAlone(isOnly: Bool) throws {
        #expect(try open(FAKE_DJI, FAKE_OTHER_NAME, isOnly: isOnly) == nil)
        #expect(fake_claimed_interface() == -1 && fake_open_count() == 0)
    }

    @Test(arguments: [FAKE_NO_STRINGS, FAKE_SILENT]) func aDeviceThatDoesNotSayItsNameIsNotProven(strings: fake_strings) throws {
        #expect(try open(FAKE_DJI, strings, isOnly: false) == nil)
        let handle = try #require(try open(FAKE_DJI, strings))
        #expect(!handle.isProven)
    }

    @Test func heldByAnotherProgram() {
        #expect(throws: USBError.busy("another program holds the USB interface (could not claim interface, device is BUSY)")) {
            try open(busy: true)
        }
        #expect(fake_open_count() == 0)
    }

    @Test func transfers() throws {
        let handle = try #require(try open())
        try handle.write([0x55, 0xFF], to: control.out, timeoutMilliseconds: 500)
        var bytes = [CChar](repeating: 0, count: 8), endpoint: Int32 = 0
        #expect(fake_last_write(&bytes, 8, &endpoint) == 2 && endpoint == 4 && bytes[0] == 0x55 && bytes[1] == -1)
        var buffer = [UInt8](repeating: 0, count: 64)
        fake_answer([1, -2, 3], 3)
        #expect(try handle.read(&buffer, from: control.in, timeoutMilliseconds: 300) == [1, 254, 3])
        fake_answer(nil, -116)
        #expect(try handle.read(&buffer, from: control.in, timeoutMilliseconds: 300) == [])
        #expect(throws: USBError.writeTimedOut) { try handle.write([1], to: control.out, timeoutMilliseconds: 500) }
        fake_answer(nil, -5)
        #expect(throws: USBError.gone("gone")) { try handle.read(&buffer, from: control.in, timeoutMilliseconds: 300) }
        #expect(throws: USBError.gone("gone")) { try handle.write([1], to: control.out, timeoutMilliseconds: 500) }
    }
}

@Suite("Setting up Windows' driver")
struct WindowsDriverTests {
    private func device(_ name: String = "Goggles3-X", control: String = "", problem: Int = 28, release: String = "0404",
                        adb: String? = nil) -> WindowsDevice {
        let id = #"USB\VID_2CA3&PID_0020\X"#
        func node(_ number: Int, _ tag: String, _ service: String, _ problem: Int = 0) -> WindowsNode {
            WindowsNode(id: #"USB\VID_2CA3&PID_0020&MI_0\#(number)\6&1&0&000\#(number)"#, parent: id, service: service,
                        compatibleIDs: [#"USB\\#(tag)"#], problem: problem)
        }
        let nodes = [WindowsNode(id: id, busName: name, hardwareIDs: [#"USB\VID_2CA3&PID_0020&REV_\#(release)"#]),
                     node(4, "Class_ff&SubClass_43&Prot_01", control, problem)]
            + (adb.map { [node(2, "Class_ff&SubClass_42&Prot_01", $0, $0.isEmpty ? 28 : 0)] } ?? [])
        return WindowsDevice.all(in: nodes)[0]
    }

    @Test func onlyWhatIsMissing() {
        #expect(device().interfaceToSetUp(for: .control) { _ in false }?.interface == 4)
        #expect(device("").interfaceToSetUp(for: .control) { _ in false }?.interface == 4)
        #expect(device(control: "WinUSB", problem: 0).interfaceToSetUp(for: .control) { _ in true } == nil)
        // The driver is there but names no way to open the interface.
        #expect(device(control: "WinUSB", problem: 0).interfaceToSetUp(for: .control) { _ in false }?.interface == 4)
        #expect(device(adb: "").interfaceToSetUp(for: .adb) { _ in false }?.interface == 2)
        #expect(device(adb: "WinUSB").interfaceToSetUp(for: .adb) { _ in false } == nil)
        #expect(device().interfaceToSetUp(for: .adb) { _ in false } == nil)
    }

    @Test func neverOnAnotherDevice() {
        #expect(device("GogglesIntegra-X").interfaceToSetUp(for: .control) { _ in false } == nil)
        #expect(device(release: "0540").interfaceToSetUp(for: .control) { _ in false } == nil)
        #expect(device("GogglesIntegra-X", control: "WinUSB", problem: 0).interfacesToRestore.isEmpty)
    }

    @Test func theWayBackTakesOnlyWinUSB() {
        #expect(device(control: "WINUSB", problem: 0, adb: "WinUSB").interfacesToRestore.map(\.interface) == [4])
        #expect(device(control: "libusb0_dji", problem: 0).interfacesToRestore.isEmpty)
    }

    @Test func theStepTellsItselfWhatToDo() throws {
        let node = #"USB\VID_2CA3&PID_0020&MI_04\6&1A2B&0&0004"#
        #expect(DriverStep(["driver-step", "install", "control", node]) == .install(node: node, .control))
        #expect(DriverStep.install(node: node, .adb).commandLine == #"driver-step install adb "\#(node)""#)
        #expect(DriverStep(DriverStep.restore.commandLine.split(separator: " ").map(String.init)) == .restore)
        for other in [[], ["run"], ["driver-step"], ["driver-step", "install", "x", node], ["driver-step", "install", "adb"]] {
            #expect(DriverStep(other) == nil)
        }
    }

    @Test func howTheStepWent() {
        #expect(ElevatedStep(code: 0, exitCode: 5, seconds: 1) == .ended(5))
        #expect(ElevatedStep(code: 1223, exitCode: 1, seconds: 4) == .declined)
        #expect(ElevatedStep(code: 1223, exitCode: 1, seconds: 119) == .noAnswer)
        #expect(ElevatedStep(code: 258, exitCode: 1, seconds: 120) == .unfinished)
        #expect(ElevatedStep(code: 2, exitCode: 1, seconds: 0) == .notStarted(2))
        #expect(ElevatedStep.ended(0).outcome(or: "x") == .done && ElevatedStep.ended(3010).outcome(or: "x") == .doneAfterReplugging)
        #expect(ElevatedStep.ended(1168).outcome(or: "nothing was changed") == .failed("Windows did not do it (error 1168), so nothing was changed."))
    }

    /// Over a link that may belong to another device, the goggles have to say who they are before anything else.
    @Test func anUnprovenLinkAsksFirst() throws {
        final class Link: BulkLink {
            let endpoints = Duml.endpoints[0], interface = 4, isProven = false
            var written: [[UInt8]] = []
            func open() {}
            func close() {}
            func write(_ packet: [UInt8], timeoutMilliseconds: Int) { written.append(packet) }
            func read(timeoutMilliseconds: Int) -> [UInt8] { [] }
        }
        let link = Link()
        let goggles = GogglesConnection(device: device(control: "libusb0_dji", problem: 0).description, links: [link], clock: StopSignal())
        #expect(try goggles.identify() == .silent)
        #expect(link.written == [Duml.identityRequest()])
        #expect(try !goggles.enableServiceMode { _ in })
        #expect(link.written.count == 1)
    }
}
