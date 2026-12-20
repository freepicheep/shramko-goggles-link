import GogglesProtocol
import Testing
@testable import GogglesUSB

@Suite("Windows' device list")
struct WindowsNodesTests {
    private static let id = #"USB\VID_2CA3&PID_0020\0123456789ABCDEF"#

    private static func interface(_ number: Int, _ tag: String, service: String = "", problem: Int = 0,
                                  parent: String = id) -> WindowsNode {
        WindowsNode(id: #"USB\VID_2CA3&PID_0020&MI_0\#(number)\6&1A2B3C4D&0&000\#(number)"#, parent: parent, service: service,
                    compatibleIDs: [#"USB\COMPAT_VID_2ca3&\#(tag)"#, #"USB\\#(tag)"#, #"USB\Class_ff"#], problem: problem)
    }

    /// As Windows lists stock Goggles 3, with a keyboard beside them.
    private static func goggles(control: String = "WinUSB", problem: Int = 0, revision: String = "0404") -> [WindowsNode] {
        [WindowsNode(id: #"USB\VID_046D&PID_C31C\5&2F"#, busName: "USB Keyboard"),
         WindowsNode(id: id, parent: #"USB\ROOT_HUB30\4&1"#, busName: "Goggles3-0123456789ABCDEF", location: "Port_#0003.Hub_#0001",
                     service: "usbccgp", hardwareIDs: [#"USB\VID_2CA3&PID_0020&REV_\#(revision)"#, #"USB\VID_2CA3&PID_0020"#]),
         interface(0, "Class_e0&SubClass_01&Prot_03", parent: id.lowercased()), interface(2, "Class_08&SubClass_06&Prot_50"),
         interface(3, "Class_ff&SubClass_43&Prot_01"),
         interface(4, "Class_ff&SubClass_43&Prot_01", service: control, problem: problem)]
    }

    @Test func gogglesAreDescribedAsOnAnyOtherSystem() throws {
        let device = try #require(WindowsDevice.all(in: Self.goggles()).first)
        let seen = device.description
        #expect(seen.verdict == .goggles3 && !seen.isInServiceMode && !seen.runsTinkerglass)
        #expect(seen.release == 0x0404 && seen.location == "Port_#0003.Hub_#0001")
        #expect(seen.interfaces.map(\.number) == [0, 2, 3, 4])
        #expect(seen.interfaces.map(\.tag) == [.rndis, .storage, .bulk, .bulk])
        #expect(seen.interfaces.filter { !$0.endpoints.isEmpty }.map(\.number) == [4])
        #expect(seen.interfaces[3].endpoints == [0x04, 0x85])
        #expect(WindowsDevice.all(in: Self.goggles(revision: "0540"))[0].description.runsTinkerglass)
    }

    @Test func serviceModeShowsAnAndroidInterface() {
        let nodes = Self.goggles().prefix(2) + [Self.interface(4, "Class_ff&SubClass_42&Prot_01", service: "WinUSB")]
        let seen = WindowsDevice.all(in: Array(nodes))[0].description
        // adb's own interface is never offered as the goggles' control link.
        #expect(seen.isInServiceMode && seen.interfaces.allSatisfy { $0.endpoints.isEmpty })
    }

    @Test func twoDevicesKeepTheirInterfaces() {
        let other = #"USB\VID_2CA3&PID_0020\7&33&0&2"#
        let nodes = Self.goggles() + [WindowsNode(id: other, busName: "GogglesIntegra-0123456789ABCDEF"),
                                      Self.interface(1, "Class_ff&SubClass_43&Prot_01", parent: other)]
        let all = WindowsDevice.all(in: nodes)
        #expect(all.map(\.interfaces.count) == [4, 1])
        #expect(all.map(\.description.verdict) == [.goggles3, .other(.integra)])
        #expect(all[1].location == other)      // Windows named no port
    }

    @Test(arguments: [("WinUSB", 0, nil), ("", 28, "no driver"), ("WinUSB", 10, "problem 10"), ("libusb0_dji", 0, nil), ("libusb0_dji", 28, "no driver"),
                      ("usbser", 0, "usbser")])
    func driver(service: String, problem: Int, says: String?) throws {
        let node = try #require(WindowsDevice.all(in: Self.goggles(control: service, problem: problem))[0].interface(4))
        let text = WindowsDevice.driverProblem(of: node)
        #expect(says == nil ? text == nil : text?.contains(says!) == true)
    }

    /// A link without a driver must not look like goggles that do not answer.
    @Test func aMissingDriverIsReported() {
        final class NoDriver: BulkLink {
            let endpoints = Duml.endpoints[0], interface = 4
            func open() throws(USBError) { throw .noDriver("none") }
            func close() {}
            func write(_: [UInt8], timeoutMilliseconds: Int) {}
            func read(timeoutMilliseconds: Int) -> [UInt8] { [] }
        }
        let device = WindowsDevice.all(in: Self.goggles(control: "", problem: 28))[0].description
        let goggles = GogglesConnection(device: device, links: [NoDriver()], clock: StopSignal())
        #expect(throws: USBError.noDriver("none")) { try goggles.identify() }
        #expect(throws: USBError.noDriver("none")) { try goggles.enableServiceMode { _ in } }
    }
}
