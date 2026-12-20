// Linux USB bus implementation over dynamic libusb-1.0 (CLinuxUSB).
// Selects every device strictly by bus and address; never scans for "the first DJI device".
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#if os(Linux)
import CLinuxUSB
import Foundation
import GogglesProtocol

public struct LinuxUSB: USBBus, Sendable {
    public init() {}

    public func devices() throws(USBError) -> [USBDeviceDescription] {
        var raw = [sgl_linux_dev](repeating: sgl_linux_dev(), count: 16)
        let count = raw.withUnsafeMutableBufferPointer { buf in
            sgl_linux_usb_list(Duml.vendorID, Duml.productID, buf.baseAddress, Int32(buf.count))
        }
        if count == -99 {
            throw .unusable("libusb-1.0.so.0 was not found. Install libusb-1.0-0 (e.g. sudo apt install libusb-1.0-0).")
        }
        if count < 0 {
            throw .unusable("libusb device listing failed (code \(count)).")
        }

        var result: [USBDeviceDescription] = []
        for idx in 0..<Int(count) {
            let item = raw[idx]
            let product = withUnsafeBytes(of: item.product_name) { bytes in
                let slice = bytes.prefix { $0 != 0 }
                return String(decoding: slice, as: UTF8.self)
            }
            let location = withUnsafeBytes(of: item.location) { bytes in
                let slice = bytes.prefix { $0 != 0 }
                return String(decoding: slice, as: UTF8.self)
            }
            var interfaces: [USBInterface] = []
            withUnsafePointer(to: item.interfaces) { tuplePtr in
                tuplePtr.withMemoryRebound(to: sgl_linux_iface.self, capacity: Int(SGL_LINUX_MAX_IFACES)) { arr in
                    for k in 0..<Int(item.interface_count) {
                        let iface = arr[k]
                        var eps = Set<UInt8>()
                        withUnsafePointer(to: iface.endpoints) { epTuple in
                            epTuple.withMemoryRebound(to: UInt8.self, capacity: Int(SGL_LINUX_MAX_EPS)) { epArr in
                                for e in 0..<Int(iface.endpoint_count) {
                                    eps.insert(epArr[e])
                                }
                            }
                        }
                        interfaces.append(USBInterface(
                            number: Int(iface.number),
                            class: iface.iface_class,
                            subclass: iface.iface_subclass,
                            protocol: iface.iface_protocol,
                            endpoints: eps
                        ))
                    }
                }
            }
            result.append(USBDeviceDescription(
                productName: product,
                location: location,
                release: item.bcd_device,
                interfaces: interfaces
            ))
        }
        return result
    }

    public func link(to device: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) throws(USBError) -> LinuxBulkLink {
        guard let (bus, addr) = Self.parseLocation(device.location) else {
            throw .unusable("Unknown Linux USB location: \(device.location)")
        }
        return LinuxBulkLink(bus: bus, address: addr, interface: interface, endpoints: endpoints)
    }

    static func parseLocation(_ location: String) -> (bus: UInt8, address: UInt8)? {
        // Format: "bus-<N>-addr-<M>"
        let parts = location.split(separator: "-")
        guard parts.count == 4, parts[0] == "bus", parts[2] == "addr",
              let b = UInt8(parts[1]), let a = UInt8(parts[3]) else { return nil }
        return (b, a)
    }
}

public final class LinuxBulkLink: BulkLink, @unchecked Sendable {
    public let endpoints: Duml.Endpoints
    public let interface: Int
    private let bus: UInt8
    private let address: UInt8
    private let lock = NSLock()
    private var handle: OpaquePointer?

    init(bus: UInt8, address: UInt8, interface: Int, endpoints: Duml.Endpoints) {
        self.bus = bus
        self.address = address
        self.interface = interface
        self.endpoints = endpoints
    }

    deinit { close() }

    public func open() throws(USBError) {
        var ptr: OpaquePointer?
        let rc = sgl_linux_usb_open(bus, address, Int32(interface), endpoints.out, endpoints.in, &ptr)
        if rc == 0, let ptr {
            lock.withLock { handle = ptr }
            return
        }
        switch rc {
        case -3:
            throw .unusable("Permission denied opening USB device. Install linux-app/70-dji-goggles.rules into /etc/udev/rules.d/ and replug the goggles.")
        case -4:
            throw .gone("The goggles disconnected from USB.")
        case -6:
            throw .busy("Another program holds the goggles USB interface.")
        case -99:
            throw .unusable("libusb-1.0.so.0 was not found.")
        default:
            throw .unusable("Could not open Linux USB interface \(interface) (libusb code \(rc)).")
        }
    }

    public func close() {
        let old: OpaquePointer? = lock.withLock {
            let h = handle
            handle = nil
            return h
        }
        if let old { sgl_linux_usb_close(old) }
    }

    public func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError) {
        let h = lock.withLock { handle }
        guard let h else { throw .gone("USB link is closed") }
        let rc: Int32 = packet.withUnsafeBufferPointer { buf in
            sgl_linux_usb_write(h, buf.baseAddress, Int32(buf.count), UInt32(max(1, timeoutMilliseconds)))
        }
        if rc == 0 { return }
        switch rc {
        case -7: throw .writeTimedOut
        case -4, -9: throw .gone("USB device disconnected during write (code \(rc))")
        case -6: throw .busy("USB interface busy during write")
        default: throw .unusable("Linux USB write failed (code \(rc))")
        }
    }

    public func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
        let h = lock.withLock { handle }
        guard let h else { throw .gone("USB link is closed") }
        var buf = [UInt8](repeating: 0, count: 4096)
        var length = Int32(buf.count)
        let rc = buf.withUnsafeMutableBufferPointer { ptr in
            sgl_linux_usb_read(h, ptr.baseAddress, &length, UInt32(max(1, timeoutMilliseconds)))
        }
        if rc == 0 || rc == -7 {
            let n = max(0, min(Int(length), buf.count))
            return n == 0 ? [] : Array(buf[0..<n])
        }
        switch rc {
        case -4, -9: throw .gone("USB device disconnected during read (code \(rc))")
        default: throw .unusable("Linux USB read failed (code \(rc))")
        }
    }
}
#endif
