// The goggles on a Mac's USB, through Apple's IOKit and IOUSBHost.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#if os(macOS)
import Foundation
import GogglesProtocol
import IOKit
import IOKit.usb
import IOUSBHost

/// DJI's goggles on this Mac's USB, through Apple's own frameworks. Listing them opens nothing and sends
/// nothing to the goggles' software.
public struct MacUSB: USBBus, Sendable {
    static let vendor = 0x2CA3, product = 0x0020

    public init() {}

    public func devices() throws(USBError) -> [USBDeviceDescription] {
        Self.services("IOUSBHostDevice", ["idVendor": Self.vendor, "idProduct": Self.product]).compactMap { device in
            // A device that goes away while it is read is not there.
            guard let name = Self.name(of: device), let location = device.number("locationID"),
                  let descriptor = Self.configuration(of: device) else { return nil }
            return USBDeviceDescription(productName: name, location: Self.text(location: location),
                                        release: UInt16(truncatingIfNeeded: device.number("bcdDevice") ?? 0),
                                        interfaces: Self.interfaces(inConfiguration: descriptor))
        }
    }

    public func link(to device: USBDeviceDescription, interface: Int,
                     endpoints: Duml.Endpoints) throws(USBError) -> MacBulkLink {
        MacBulkLink(device: device, interface: interface, endpoints: endpoints)
    }

    // MARK: - Registry

    static func text(location: Int) -> String { "0x" + String(location, radix: 16) }

    static func name(of device: RegistryEntry) -> String? {
        (device["USB Product Name"] ?? device["kUSBProductString"]) as? String
    }

    static func services(_ name: String, _ properties: [String: Int]) -> [RegistryEntry] {
        guard let matching = IOServiceMatching(name) as NSMutableDictionary? else { return [] }
        if !properties.isEmpty { matching["IOPropertyMatch"] = properties }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        return RegistryEntry.all(of: iterator)
    }

    // MARK: - Descriptors

    /// The descriptor of the configuration in use. Read from the system's copy; the device is not opened.
    private static func configuration(of device: RegistryEntry) -> [UInt8]? {
        var plugin: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(device.object, deviceUserClient, plugInInterface, &plugin,
                                                &score) == KERN_SUCCESS, let plugin, let methods = plugin.pointee else { return nil }
        defer { IODestroyPlugInInterface(plugin) }
        var found: LPVOID?
        guard methods.pointee.QueryInterface(plugin, CFUUIDGetUUIDBytes(deviceInterface), &found) == S_OK,
              let found else { return nil }
        let interface = found.assumingMemoryBound(to: UnsafeMutablePointer<IOUSBDeviceInterface942>?.self)
        guard let usb = interface.pointee else { return nil }
        defer { _ = usb.pointee.Release(interface) }

        var count: UInt8 = 0
        guard usb.pointee.GetNumberOfConfigurations(interface, &count) == kIOReturnSuccess else { return nil }
        let descriptors = (0..<count).compactMap { index -> [UInt8]? in
            var pointer: IOUSBConfigurationDescriptorPtr?
            guard usb.pointee.GetConfigurationDescriptorPtr(interface, index, &pointer) == kIOReturnSuccess,
                  let pointer else { return nil }
            let length = Int(UInt16(littleEndian: pointer.pointee.wTotalLength))
            return Array(UnsafeRawBufferPointer(start: pointer, count: length))
        }
        let current = device.number("kUSBCurrentConfiguration")
        return descriptors.first { $0.count > 5 && Int($0[5]) == current } ?? descriptors.first
    }

    /// Interfaces and their endpoints, alternate settings included, in the order of the descriptor.
    static func interfaces(inConfiguration bytes: [UInt8]) -> [USBInterface] {
        var found: [(head: ArraySlice<UInt8>, endpoints: Set<UInt8>)] = []
        var at = 0
        while at + 2 <= bytes.count {
            let length = Int(bytes[at])
            guard length >= 2, at + length <= bytes.count else { break }
            let one = bytes[at..<(at + length)]
            switch (bytes[at + 1], length) {
            case (4, 9...): found.append((one, []))
            case (5, 7...) where !found.isEmpty: found[found.count - 1].endpoints.insert(bytes[at + 2])
            default: break
            }
            at += length
        }
        return found.map { head, endpoints in
            let i = head.startIndex
            return USBInterface(number: Int(head[i + 2]), class: head[i + 5], subclass: head[i + 6], protocol: head[i + 7],
                                endpoints: endpoints)
        }
    }

    // C macros that Swift does not import (IOKit/usb/IOUSBLib.h, IOKit/IOCFPlugIn.h).
    private static var deviceUserClient: CFUUID { uuid("9DC7B780-9EC0-11D4-A54F-000A27052861") }
    private static var plugInInterface: CFUUID { uuid("C244E858-109C-11D4-91D4-0050E4C6426F") }
    private static var deviceInterface: CFUUID { uuid("56AD089D-878D-4BEA-A1F5-2C8DC43E8A98") }
    private static func uuid(_ text: String) -> CFUUID { CFUUIDCreateFromString(nil, text as CFString) }
}

/// One object of the system's device registry, released with this one.
final class RegistryEntry {
    let object: io_object_t
    private init(_ object: io_object_t) { self.object = object }
    deinit { IOObjectRelease(object) }

    static func all(of iterator: io_iterator_t) -> [RegistryEntry] {
        Array(sequence(state: ()) { _ in
            let next = IOIteratorNext(iterator)
            return next == 0 ? nil : RegistryEntry(next)
        })
    }

    subscript(_ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(object, key as CFString, nil, 0)?.takeRetainedValue()
    }

    func number(_ key: String) -> Int? { (self[key] as? NSNumber)?.intValue }

    var children: [RegistryEntry] {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(object, kIOServicePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        return Self.all(of: iterator)
    }
}

/// One pair of bulk endpoints of the goggles, held for this program while it is open.
public final class MacBulkLink: BulkLink {
    public let endpoints: Duml.Endpoints
    public let interface: Int
    private let device: USBDeviceDescription
    private var held: (interface: IOUSBHostInterface, out: IOUSBHostPipe, in: IOUSBHostPipe)?
    private let buffer = NSMutableData(length: 65536)!

    init(device: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) {
        (self.device, self.interface, self.endpoints) = (device, interface, endpoints)
    }

    public func open() throws(USBError) {
        guard held == nil else { return }
        // The same device at the same place: what is plugged in there by now may be another one.
        let found = MacUSB.services("IOUSBHostDevice", ["idVendor": MacUSB.vendor, "idProduct": MacUSB.product]).first {
            $0.number("locationID").map(MacUSB.text) == device.location && MacUSB.name(of: $0) == device.productName
        }
        guard let found else { throw .gone("the goggles left the bus") }
        guard let service = found.children.first(where: {
            IOObjectConformsTo($0.object, "IOUSBHostInterface") != 0 && $0.number("bInterfaceNumber") == interface
        }) else { throw .unusable("macOS does not offer interface \(interface)") }
        do {
            let opened = try IOUSBHostInterface(__ioService: service.object, options: [], queue: nil, interestHandler: nil)
            do {
                held = (opened, try opened.copyPipe(withAddress: Int(endpoints.out)),
                         try opened.copyPipe(withAddress: Int(endpoints.in)))
            } catch {
                opened.destroy()
                throw error
            }
        } catch {
            throw Self.problem(error, whileOpening: true)
        }
    }

    public func close() {
        held?.interface.destroy()
        held = nil
    }

    public func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError) {
        guard let held else { throw .unusable("not open") }
        do {
            var sent = 0
            try held.out.__sendIORequest(with: NSMutableData(bytes: packet, length: packet.count), bytesTransferred: &sent,
                                          completionTimeout: Double(timeoutMilliseconds) / 1000)
        } catch {
            throw Self.problem(error)
        }
    }

    public func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
        guard let held else { throw .unusable("not open") }
        var count = 0
        do {
            try held.in.__sendIORequest(with: buffer, bytesTransferred: &count,
                                         completionTimeout: Double(timeoutMilliseconds) / 1000)
        } catch {
            // Nothing, or not everything, arrived in time.
            let problem = Self.problem(error)
            guard problem == .writeTimedOut else { throw problem }
        }
        return Array(UnsafeRawBufferPointer(start: buffer.bytes, count: min(count, buffer.length)))
    }

    static func problem(_ error: any Error, whileOpening: Bool = false) -> USBError {
        let code = IOReturn(truncatingIfNeeded: (error as NSError).code)
        let text = "0x" + String(UInt32(bitPattern: code), radix: 16)
        let timeout = IOReturn(bitPattern: 0xE000_4051)     // kIOUSBTransactionTimeout
        switch code {
        case timeout, kIOReturnTimeout: return .writeTimedOut
        case kIOReturnExclusiveAccess, kIOReturnBusy, kIOReturnNotPermitted, kIOReturnNotPrivileged:
            return whileOpening ? .busy("another program holds the USB interface (\(text))") : .gone(text)
        default: return whileOpening ? .unusable(text) : .gone(text)
        }
    }
}
#endif
