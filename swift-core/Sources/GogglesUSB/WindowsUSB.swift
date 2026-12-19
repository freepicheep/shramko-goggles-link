// The goggles on a Windows PC's USB, through Windows' own WinUSB driver.
// Ported from orchestrator/winpnp.py and WinUsbLink in orchestrator/goggles_usb.py.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#if os(Windows)
import CWindowsUSB
import GogglesProtocol

/// DJI's goggles on this PC's USB. Listing them opens nothing and sends nothing to the goggles' software.
public struct WindowsUSB: USBBus, Sendable {
    public init() {}

    public func devices() throws(USBError) -> [USBDeviceDescription] {
        WindowsDevice.all(in: Self.nodes()).map(\.description)
    }

    public func link(to device: USBDeviceDescription, interface: Int,
                     endpoints: Duml.Endpoints) throws(USBError) -> WindowsBulkLink {
        WindowsBulkLink(device: device, interface: interface, endpoints: endpoints)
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

    private static func wide(_ text: String) -> [UInt16] { Array(text.utf16) + [0] }

    private static func texts(length: Int, _ fill: (UnsafeMutablePointer<UInt16>, UInt32) -> Bool) -> [String] {
        var buffer = [UInt16](repeating: 0, count: length)
        let isFilled = buffer.withUnsafeMutableBufferPointer { fill($0.baseAddress!, UInt32(length)) }
        guard isFilled else { return [] }
        return buffer.split(separator: 0, omittingEmptySubsequences: false).prefix { !$0.isEmpty }
            .map { String(decoding: $0, as: UTF16.self) }
    }
}

/// One pair of bulk endpoints of the goggles, held for this program while it is open.
public final class WindowsBulkLink: BulkLink {
    private enum Code {
        static let accessDenied: UInt32 = 5, sharingViolation: UInt32 = 32, timeout: UInt32 = 121
    }

    public let endpoints: Duml.Endpoints
    public let interface: Int
    private let device: USBDeviceDescription
    private var held: OpaquePointer?
    private var buffer = [UInt8](repeating: 0, count: 65536)

    init(device: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) {
        (self.device, self.interface, self.endpoints) = (device, interface, endpoints)
    }

    deinit { close() }

    public func open() throws(USBError) {
        guard held == nil else { return }
        // The same device at the same place: what is plugged in there by now may be another one.
        let found = WindowsDevice.all(in: WindowsUSB.nodes()).first {
            $0.location == device.location && $0.head.busName == device.productName
        }
        guard let found else { throw .gone("the goggles left the bus") }
        guard let node = found.interface(interface) else { throw .unusable("Windows does not offer interface \(interface)") }
        if let problem = WindowsDevice.driverProblem(of: node) { throw .noDriver(problem) }
        guard let path = WindowsUSB.path(of: node) else {
            throw .noDriver("Windows' USB driver is on the goggles' link, but it offers no way to open it. Nothing was sent to the "
                            + "goggles.")
        }
        let code = sgl_link_open(path, endpoints.out, endpoints.in, &held)
        switch code {
        case 0: break
        case Code.accessDenied, Code.sharingViolation:
            throw .busy("another program holds the USB interface (Windows error \(code))")
        default: throw .unusable("Windows error \(code)")
        }
    }

    public func close() {
        if let held { sgl_link_close(held) }
        held = nil
    }

    public func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError) {
        guard let held else { throw .unusable("not open") }
        switch sgl_link_write(held, packet, UInt32(packet.count), UInt32(timeoutMilliseconds)) {
        case 0: break
        case Code.timeout: throw .writeTimedOut
        case let code: throw .gone("Windows error \(code)")
        }
    }

    public func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
        guard let held else { throw .unusable("not open") }
        var count = UInt32(buffer.count)
        switch sgl_link_read(held, &buffer, &count, UInt32(timeoutMilliseconds)) {
        case 0, Code.timeout: return Array(buffer.prefix(Int(count)))
        case let code: throw .gone("Windows error \(code)")
        }
    }
}
#endif
