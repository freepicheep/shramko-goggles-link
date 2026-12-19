// What Windows lists about USB devices, read as the goggles' own descriptors would say it.
// Ported from orchestrator/winpnp.py (dji_devices). Part of Shramko Goggles Link (AGPL-3.0-or-later).

import GogglesProtocol

/// One node of Windows' device list: a whole USB device, or one interface of it.
struct WindowsNode: Equatable, Sendable {
    /// "USB\VID_2CA3&PID_0020&MI_04\6&1A2B3C4D&0&0004"
    var id: String
    var parent = "", busName = "", location = "", service = ""
    var hardwareIDs: [String] = [], compatibleIDs: [String] = []
    /// The Device Manager's problem code, 0 = works.
    var problem = 0

    /// nil for a whole device.
    var interface: Int? { Self.number(after: "&MI_", digits: 2, in: id) }
    var isDJI: Bool { id.uppercased().contains(#"USB\VID_2CA3&PID_0020"#) }

    /// Class, subclass and protocol of an interface, which Windows takes over from the descriptor:
    /// "USB\Class_FF&SubClass_42&Prot_01".
    var tag: (class: UInt8, subclass: UInt8, protocol: UInt8)? {
        for id in compatibleIDs {
            func part(_ name: String) -> UInt8? { Self.number(after: name, digits: 2, in: id).map { UInt8($0) } }
            if let one = part(#"\CLASS_"#) ?? part("&CLASS_"), let two = part("&SUBCLASS_"), let three = part("&PROT_") {
                return (one, two, three)
            }
        }
        return nil
    }

    /// bcdDevice, from "USB\VID_2CA3&PID_0020&REV_0540".
    var release: UInt16 {
        hardwareIDs.lazy.compactMap { Self.number(after: "&REV_", digits: 4, in: $0) }.first.map { UInt16($0) } ?? 0
    }

    private static func number(after tag: String, digits: Int, in text: String) -> Int? {
        let (text, tag) = (Array(text.uppercased().utf8), Array(tag.utf8))
        guard text.count >= tag.count + digits else { return nil }
        for start in 0...(text.count - tag.count - digits) where text[start..<(start + tag.count)].elementsEqual(tag) {
            let number = text[(start + tag.count)..<(start + tag.count + digits)]
            return Int(String(decoding: number, as: UTF8.self), radix: 16)
        }
        return nil
    }
}

/// One DJI device with the nodes of its interfaces.
struct WindowsDevice {
    /// The interface the goggles answer on. Windows does not list endpoints; opening the link checks them.
    static let control = 4

    let head: WindowsNode
    let interfaces: [WindowsNode]

    /// Grouped by the node above, never by the serial number: Goggles 3 and Integra share one.
    static func all(in nodes: [WindowsNode]) -> [WindowsDevice] {
        let dji = nodes.filter(\.isDJI)
        return dji.filter { $0.interface == nil }.map { head in
            WindowsDevice(head: head, interfaces: dji.filter {
                $0.interface != nil && $0.parent.uppercased() == head.id.uppercased()
            })
        }
    }

    var location: String { head.location.isEmpty ? head.id : head.location }

    func interface(_ number: Int) -> WindowsNode? { interfaces.first { $0.interface == number } }

    /// Without the id, which holds the goggles' serial number.
    var description: USBDeviceDescription {
        USBDeviceDescription(productName: head.busName, location: location, release: head.release, interfaces: interfaces.map { node in
            let tag = node.tag ?? (0xFF, 0, 0), number = node.interface!
            let isControl = number == Self.control && InterfaceTag(class: tag.class, subclass: tag.subclass, protocol: tag.protocol) == .bulk
            let pair = Duml.endpoints[0]
            return USBInterface(number: number, class: tag.class, subclass: tag.subclass, protocol: tag.protocol,
                                endpoints: isControl ? [pair.out, pair.in] : [])
        })
    }

    /// Why the interface cannot be used, when its driver is the reason.
    static func driverProblem(of node: WindowsNode) -> String? {
        let service = node.service.lowercased()
        if node.hasAssistantDriver || (service == "winusb" && node.problem == 0) { return nil }
        let what = if service.isEmpty || node.problem == 28 {
            "Windows has no driver for the goggles' USB link yet."
        } else if service == "winusb" {
            "Windows cannot start the driver of the goggles' USB link (problem \(node.problem) in the Device Manager)."
        } else {
            "The goggles' USB link has a driver this program cannot use (\(node.service))."
        }
        return what + " Nothing was sent to the goggles."
    }

    /// The interface that may get Windows' own driver: only one of Goggles 3, or of a device that says nothing about itself, and
    /// only when it cannot be used as it is.
    func interfaceToSetUp(for use: DriverUse, canBeOpened: (WindowsNode) -> Bool) -> WindowsNode? {
        let description = description
        guard !description.runsTinkerglass else { return nil }
        if case .other = description.verdict { return nil }
        func tag(_ node: WindowsNode) -> InterfaceTag? { description.interfaces.first { $0.number == node.interface }?.tag }
        switch use {
        case .control:
            guard let node = interface(Self.control), tag(node) == .bulk else { return nil }
            return Self.driverProblem(of: node) == nil && canBeOpened(node) ? nil : node
        case .adb:
            return interfaces.first { tag($0) == .adb && ($0.service.isEmpty || $0.problem != 0) }
        }
    }

    /// What `installDriver` may have set up.
    var interfacesToRestore: [WindowsNode] {
        if case .other = description.verdict { return [] }
        return interfaces.filter { (3...7).contains($0.interface!) && $0.service.uppercased() == "WINUSB" }
    }
}

extension WindowsNode {
    /// DJI Assistant 2 installs a driver of the libusb-win32 family.
    var hasAssistantDriver: Bool { service.lowercased().hasPrefix("libusb0") && problem == 0 }
}
