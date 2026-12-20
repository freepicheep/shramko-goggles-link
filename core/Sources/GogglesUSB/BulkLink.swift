// What a platform has to provide to reach the goggles over USB.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import GogglesProtocol

public enum USBError: Error, Equatable, Sendable {
    /// Another program holds the interface.
    case busy(String)
    /// The device went away in the middle of a transfer: what a successful switch to service mode looks like.
    case gone(String)
    /// The packet was not sent in time. Not a disconnect (#12): the goggles are still there.
    case writeTimedOut
    /// The interface could not be used for another reason.
    case unusable(String)
    /// Windows has no driver on the interface that this program can use. The text is for the user.
    case noDriver(String)
    /// DJI Assistant 2 runs, or nobody can say whether it does. It may be updating the goggles' firmware, and an update that is
    /// cut off can leave them unusable: nothing may be sent to them. The text is for the user.
    case assistantRuns(String)
}

/// One pair of bulk endpoints on one interface of one device.
public protocol BulkLink: AnyObject {
    var endpoints: Duml.Endpoints { get }
    var interface: Int { get }
    /// False when the open link may belong to another device than the one it was made for. Then the goggles have to say who they
    /// are, whatever name the device has.
    var isProven: Bool { get }
    func open() throws(USBError)
    func close()
    func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError)
    /// Empty when nothing arrived in time.
    func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8]
}

extension BulkLink {
    public var isProven: Bool { true }
}

public struct USBInterface: Equatable, Sendable {
    public let number: Int
    public let `class`, subclass, `protocol`: UInt8
    public let endpoints: Set<UInt8>

    public init(number: Int, class: UInt8, subclass: UInt8, protocol: UInt8, endpoints: Set<UInt8>) {
        self.number = number
        self.class = `class`
        self.subclass = subclass
        self.protocol = `protocol`
        self.endpoints = endpoints
    }

    public var tag: InterfaceTag { InterfaceTag(class: `class`, subclass: subclass, protocol: `protocol`) }
}

/// A DJI device (2CA3:0020) as its descriptors describe it. Reading them sends nothing to the goggles'
/// own software.
public struct USBDeviceDescription: Equatable, Sendable {
    public let productName: String
    public let location: String
    /// bcdDevice, the device's release number.
    public let release: UInt16
    public let interfaces: [USBInterface]

    public init(productName: String, location: String, release: UInt16, interfaces: [USBInterface]) {
        self.productName = productName
        self.location = location
        self.release = release
        self.interfaces = interfaces
    }

    public var verdict: USBVerdict {
        USBVerdict(productName: productName,
                   interfaces: Dictionary(interfaces.map { ($0.number, $0.tag) }, uniquingKeysWith: { $1 }))
    }

    /// Goggles 3 that were switched on by charging show on USB exactly like an Integra: "e3t-<serial>" and these interfaces. Only
    /// their answer to the identity request can tell (found on a PC, 2026-12-13).
    public var mayBeGoggles3OrIntegra: Bool {
        let name = productName.prefix { $0 != "-" }.filter { $0 != " " }.lowercased()
        var tags = Dictionary(interfaces.map { ($0.number, $0.tag) }, uniquingKeysWith: { $1 })
        // The second half of the network interface, which Windows does not list.
        if tags[1] == .serial { tags[1] = nil }
        return name == "e3t" && tags == [0: .rndis, 2: .storage, 3: .bulk, 4: .bulk, 5: .bulk, 6: .bulk, 7: .bulk]
    }

    /// An Android debug interface is there, so service mode is on already.
    public var isInServiceMode: Bool { interfaces.contains { $0.tag == .adb } }

    /// The release number of tinkerglass' own USB mode (its contract/device.json; measured on a
    /// Goggles 3 with firmware 01.00.1600 and tinkerglass 0.1.1).
    public var runsTinkerglass: Bool { release == 0x0540 }
}

public protocol USBBus {
    associatedtype Link: BulkLink
    /// Every 2CA3:0020 device that is connected now.
    func devices() throws(USBError) -> [USBDeviceDescription]
    func link(to device: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) throws(USBError) -> Link

    // Only Windows has these.

    /// Throws `.assistantRuns` when the goggles must be left alone.
    func checkForAssistant() throws(USBError)
    /// Gives the interface the system's own driver. False when that is not what is missing; `.noDriver` when it did not work.
    /// - Parameter notice: what the user has to know now, because Windows is about to ask them.
    func installDriver(on device: USBDeviceDescription, for use: DriverUse, notice: (String) -> Void) throws(USBError) -> Bool
    /// Undoes `installDriver`: the system chooses the driver again.
    func restoreDriver(log: (String) -> Void) throws(USBError)
}

public enum DriverUse: String, Sendable {
    /// The interface that switches service mode on.
    case control
    /// The Android interface that is there in service mode.
    case adb
}

extension USBBus {
    public func checkForAssistant() throws(USBError) {}
    public func installDriver(on: USBDeviceDescription, for: DriverUse, notice: (String) -> Void) throws(USBError) -> Bool { false }
    public func restoreDriver(log: (String) -> Void) throws(USBError) { log("This system needs no driver for the goggles.") }
}
