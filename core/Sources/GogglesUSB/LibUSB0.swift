// The goggles' USB link on a PC with DJI Assistant 2, whose driver is of the libusb-win32 family.
// Ported from _libusb0_links and _node_bus_name in orchestrator/goggles_usb.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import CWindowsUSB
import GogglesProtocol

/// One library of that family. Its nodes have numbers, not the names Windows gives them.
struct LibUSB0 {
    private enum Limit {
        static let nodes = 64
        /// Strings a device is asked for, how long one answer may take, and all of them.
        static let strings = 16, answer: Int32 = 200, all = Duration.seconds(1)
        /// Asked whatever the time: a slow device is not taken for an unknown one.
        static let first = 2
    }

    let library: sgl_libusb0

    /// Whether a node belongs to the device that was chosen.
    private enum Owner { case chosen, other, unknown }

    /// Opens the interface with these endpoints. nil when the library lists none of the chosen device.
    /// - Parameters:
    ///   - name: what the chosen device calls itself.
    ///   - isOnly: no other DJI device is connected. Only then a node that does not say whose it is counts, as not proven.
    func open(_ endpoints: Duml.Endpoints, of name: String, isOnly: Bool) throws(USBError) -> LibUSB0Handle? {
        var nodes = [sgl_libusb0_node](repeating: sgl_libusb0_node(), count: Limit.nodes)
        let library = library
        let count = withUnsafePointer(to: library) { sgl_libusb0_nodes($0, &nodes, Int32(Limit.nodes)) }
        guard count >= 0 else { throw .unusable("its list of devices has an unknown form") }
        for node in nodes.prefix(Int(count)) {
            let found = withUnsafeBytes(of: node.endpoints) { Set($0) }
            guard found.isSuperset(of: [endpoints.out, endpoints.in]), let handle = library.open(node.device) else { continue }
            let owner = owner(of: handle, productIndex: Int32(node.product_index), chosen: name)
            guard owner == .chosen || (owner == .unknown && isOnly) else {
                _ = library.close(handle)
                continue
            }
            guard library.claim(handle, Int32(node.interface)) >= 0 else {
                let why = lastError
                _ = library.close(handle)
                let isBusy = ["in use", "busy", "denied"].contains { why.lowercased().contains($0) }
                throw isBusy ? .busy("another program holds the USB interface (\(why))") : .unusable(why)
            }
            return LibUSB0Handle(self, handle, interface: Int32(node.interface), isProven: owner == .chosen)
        }
        return nil
    }

    /// The driver gives every interface a node of its own and puts the interface's name in place of the product's, but the strings
    /// still come from the device, and one of them is its product name. Never decided by the serial number: Goggles 3 and
    /// Integra share it.
    private func owner(of handle: UnsafeMutableRawPointer, productIndex: Int32, chosen: String) -> Owner {
        let chosen = Self.plain(chosen), end = ContinuousClock.now + Limit.all
        guard !chosen.isEmpty, let languages = descriptor(0, language: 0, of: handle), languages.count >= 4 else { return .unknown }
        let language = Int32(languages[2]) | Int32(languages[3]) << 8
        var order: [Int32] = []
        // Goggles 3 have it at 2.
        for index in [productIndex, 2] + (1..<Int32(Limit.strings)) where index != 0 && !order.contains(index) { order.append(index) }
        var answered = false
        for (i, index) in order.enumerated() {
            guard i < Limit.first || ContinuousClock.now < end, let bytes = descriptor(index, language: language, of: handle)
            else { return .unknown }
            guard bytes.count >= 2 else { continue }        // it has no such string
            answered = true
            let units = stride(from: 2, to: min(bytes.count, Int(bytes[0])) - 1, by: 2).map { UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8 }
            if Self.plain(String(decoding: units, as: UTF16.self)) == chosen { return .chosen }
        }
        return answered ? .other : .unknown
    }

    private static func plain(_ name: String) -> String { String(name.lowercased().filter { !$0.isWhitespace }) }

    /// A string descriptor; empty when the device has none there, nil when it did not answer in time. A standard request: nothing
    /// for the goggles' own software.
    private func descriptor(_ index: Int32, language: Int32, of handle: UnsafeMutableRawPointer) -> [UInt8]? {
        var bytes = [CChar](repeating: 0, count: 254)
        let count = library.control(handle, 0x80, 6, 0x0300 | index, language, &bytes, Int32(bytes.count), Limit.answer)
        if count < 0 { return isTimeout(count) ? nil : [] }
        return bytes.prefix(Int(count)).map { UInt8(bitPattern: $0) }
    }

    fileprivate var lastError: String { library.last_error().map { String(cString: $0) } ?? "unknown error" }

    /// libusb-win32 has a number of its own for it.
    fileprivate func isTimeout(_ code: Int32) -> Bool {
        if code == -116 { return true }
        let text = lastError.lowercased()
        return text.contains("timeout") || text.contains("timed out")
    }
}

/// An interface that is held for this program until `close`.
final class LibUSB0Handle {
    let isProven: Bool
    private let owner: LibUSB0
    private let interface: Int32
    private var handle: UnsafeMutableRawPointer?

    fileprivate init(_ owner: LibUSB0, _ handle: UnsafeMutableRawPointer, interface: Int32, isProven: Bool) {
        (self.owner, self.handle, self.interface, self.isProven) = (owner, handle, interface, isProven)
    }

    deinit { close() }

    func close() {
        guard let handle else { return }
        _ = owner.library.release(handle, interface)
        _ = owner.library.close(handle)
        self.handle = nil
    }

    func write(_ packet: [UInt8], to endpoint: UInt8, timeoutMilliseconds: Int) throws(USBError) {
        let bytes = packet.map { CChar(bitPattern: $0) }
        let count = owner.library.write(handle, Int32(endpoint), bytes, Int32(bytes.count), Int32(timeoutMilliseconds))
        guard count < 0 else { return }
        throw owner.isTimeout(count) ? .writeTimedOut : .gone(owner.lastError)
    }

    /// Empty when nothing arrived in time.
    func read(_ buffer: inout [UInt8], from endpoint: UInt8, timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
        let count = buffer.withUnsafeMutableBytes { bytes in
            owner.library.read(handle, Int32(endpoint), bytes.bindMemory(to: CChar.self).baseAddress, Int32(bytes.count),
                               Int32(timeoutMilliseconds))
        }
        if count >= 0 { return Array(buffer.prefix(Int(count))) }
        if owner.isTimeout(count) { return [] }
        throw .gone(owner.lastError)
    }
}
