// The goggles on a Windows PC's USB, through Windows' own WinUSB driver or the one of DJI Assistant 2.
// Ported from orchestrator/winpnp.py and WinUsbLink in orchestrator/goggles_usb.py.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#if os(Windows)
import CWindowsUSB
import GogglesProtocol

/// DJI's goggles on this PC's USB. Listing them opens nothing and sends nothing to the goggles' software.
public struct WindowsUSB: USBBus, Sendable {
    /// The program that Windows starts with administrator rights to set up a driver: this one, which knows `DriverStep`.
    let program: String

    public init(program: String = "") { self.program = program }

    public func devices() throws(USBError) -> [USBDeviceDescription] {
        WindowsDevice.all(in: Self.nodes()).map(\.description)
    }

    public func link(to device: USBDeviceDescription, interface: Int,
                     endpoints: Duml.Endpoints) throws(USBError) -> WindowsBulkLink {
        WindowsBulkLink(device: device, interface: interface, endpoints: endpoints)
    }

    public func checkForAssistant() throws(USBError) {
        var numbers = [UInt32](repeating: 0, count: 4096)
        func look() -> [String]? { Self.list(length: 1 << 18) { sgl_programs($0, $1, &numbers, UInt32(numbers.count)) } }
        var programs = look()
        if programs == nil {
            sgl_wait(200)
            programs = look()
        }
        try DJIAssistant.check(programs) { i in Self.texts(length: 4096) { sgl_program_path(numbers[i], $0, $1) }.first }
    }

    /// The same device at the same place: what is plugged in there by now may be another one.
    static func find(_ device: USBDeviceDescription, in nodes: [WindowsNode]) -> WindowsDevice? {
        WindowsDevice.all(in: nodes).first { $0.location == device.location && $0.head.busName == device.productName }
    }

    static func nodes() -> [WindowsNode] {
        // Room for every USB device a PC ever has.
        texts(length: 1 << 17) { sgl_usb_nodes($0, $1) }.filter { WindowsNode(id: $0).isDJI }.map { id in
            let name = wide(id)
            func list(_ property: sgl_property) -> [String] {
                texts(length: 4096) { sgl_node_property(name, property, $0, $1) }
            }
            func text(_ property: sgl_property) -> String { list(property).first ?? "" }
            return WindowsNode(id: id, parent: text(SGL_PARENT), busName: text(SGL_BUS_NAME), location: text(SGL_LOCATION),
                               service: text(SGL_SERVICE), hardwareIDs: list(SGL_HARDWARE_IDS),
                               compatibleIDs: list(SGL_COMPATIBLE_IDS), problem: Int(sgl_node_problem(name)))
        }
    }

    static func path(of node: WindowsNode) -> [UInt16]? {
        texts(length: 4096) { sgl_node_path(wide(node.id), $0, $1) }.first.map(wide)
    }

    static func wide(_ text: String) -> [UInt16] { Array(text.utf16) + [0] }

    private static func texts(length: Int, _ fill: (UnsafeMutablePointer<UInt16>, UInt32) -> Bool) -> [String] {
        list(length: length, fill) ?? []
    }

    /// nil when Windows did not say.
    private static func list(length: Int, _ fill: (UnsafeMutablePointer<UInt16>, UInt32) -> Bool) -> [String]? {
        var buffer = [UInt16](repeating: 0, count: length)
        let isFilled = buffer.withUnsafeMutableBufferPointer { fill($0.baseAddress!, UInt32(length)) }
        guard isFilled else { return nil }
        return buffer.split(separator: 0, omittingEmptySubsequences: false).prefix { !$0.isEmpty }
            .map { String(decoding: $0, as: UTF16.self) }
    }
}

/// One pair of bulk endpoints of the goggles, held for this program while it is open.
public final class WindowsBulkLink: BulkLink {
    private enum Code {
        static let accessDenied: UInt32 = 5, sharingViolation: UInt32 = 32, timeout: UInt32 = 121
    }

    private enum Held { case winUSB(OpaquePointer), libUSB0(LibUSB0Handle) }

    public let endpoints: Duml.Endpoints
    public let interface: Int
    private let device: USBDeviceDescription
    private var held: Held?
    private var buffer = [UInt8](repeating: 0, count: 65536)

    init(device: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) {
        (self.device, self.interface, self.endpoints) = (device, interface, endpoints)
    }

    deinit { close() }

    public var isProven: Bool { if case .libUSB0(let handle) = held { handle.isProven } else { true } }

    public func open() throws(USBError) {
        guard held == nil else { return }
        let nodes = WindowsUSB.nodes()
        guard let found = WindowsUSB.find(device, in: nodes) else { throw .gone("the goggles left the bus") }
        guard let node = found.interface(interface) else { throw .unusable("Windows does not offer interface \(interface)") }
        if let problem = WindowsDevice.driverProblem(of: node) { throw .noDriver(problem) }
        if node.hasAssistantDriver {
            held = .libUSB0(try openLibUSB0(service: node.service, isOnly: WindowsDevice.all(in: nodes).count == 1))
            return
        }
        guard let path = WindowsUSB.path(of: node) else {
            throw .noDriver("Windows' USB driver is on the goggles' link, but it offers no way to open it. Nothing was sent to the "
                            + "goggles.")
        }
        var link: OpaquePointer?
        let code = sgl_link_open(path, endpoints.out, endpoints.in, &link)
        switch code {
        case 0: held = link.map(Held.winUSB)
        case Code.accessDenied, Code.sharingViolation:
            throw .busy("another program holds the USB interface (Windows error \(code))")
        default: throw .unusable("Windows error \(code)")
        }
    }

    /// The library has the name of the driver. Another one of the family may do as well.
    private func openLibUSB0(service: String, isOnly: Bool) throws(USBError) -> LibUSB0Handle {
        var names = [service.lowercased()], why: [String] = []
        for name in ["libusb0_device", "libusb0_dji", "libusb0"] where name != names[0] { names.append(name) }
        for name in names {
            var library = sgl_libusb0()
            guard sgl_libusb0_load(WindowsUSB.wide(name + ".dll"), &library) else { continue }
            do {
                if let handle = try LibUSB0(library: library).open(endpoints, of: device.productName, isOnly: isOnly) { return handle }
                why.append("\(name).dll does not list them")
            } catch .unusable(let text) {
                why.append("\(name).dll: \(text)")
            }
        }
        throw .noDriver("The goggles' USB link has the driver of DJI Assistant 2 (\(service)), but its library does not reach them ("
                        + (why.isEmpty ? "it is not in Windows' folder" : why.joined(separator: "; ")) + "). Nothing was sent to the goggles.")
    }

    public func close() {
        switch held {
        case .winUSB(let link): sgl_link_close(link)
        case .libUSB0(let handle): handle.close()
        case nil: break
        }
        held = nil
    }

    public func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError) {
        switch held {
        case nil: throw .unusable("not open")
        case .libUSB0(let handle): try handle.write(packet, to: endpoints.out, timeoutMilliseconds: timeoutMilliseconds)
        case .winUSB(let link):
            switch sgl_link_write(link, packet, UInt32(packet.count), UInt32(timeoutMilliseconds)) {
            case 0: break
            case Code.timeout: throw .writeTimedOut
            case let code: throw .gone("Windows error \(code)")
            }
        }
    }

    public func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
        switch held {
        case nil: throw .unusable("not open")
        case .libUSB0(let handle):
            return try handle.read(&buffer, from: endpoints.in, timeoutMilliseconds: timeoutMilliseconds)
        case .winUSB(let link):
            var count = UInt32(buffer.count)
            switch sgl_link_read(link, &buffer, &count, UInt32(timeoutMilliseconds)) {
            case 0, Code.timeout: return Array(buffer.prefix(Int(count)))
            case let code: throw .gone("Windows error \(code)")
            }
        }
    }
}
#endif
