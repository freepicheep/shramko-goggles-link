// USB census/selection and read-only adb identity checks for the Analog FPV panel (1.7.1, 1.7.2 item 6, T17-7).
// Ported from gui/analog.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import GogglesUSB

public struct AnalogUSBCensusEntry: Equatable, Sendable {
    public let key: String
    public let busName: String
    public let code: String?
    public let verdict: String
    public let tinkerglass: Bool
    public let g3: Bool
    public let adb: Bool
    public let asks: Bool

    public init(
        key: String,
        busName: String,
        code: String?,
        verdict: String,
        tinkerglass: Bool,
        g3: Bool,
        adb: Bool,
        asks: Bool = false
    ) {
        self.key = key
        self.busName = busName
        self.code = code
        self.verdict = verdict
        self.tinkerglass = tinkerglass
        self.g3 = g3
        self.adb = adb
        self.asks = asks
    }

    /// Converts a `USBDeviceDescription` from `GogglesUSB` into a panel census entry.
    public static func from(_ devices: [USBDeviceDescription]) -> [AnalogUSBCensusEntry] {
        devices.map { dev in
            let verdictStr: String
            let code: String?
            switch dev.verdict {
            case .goggles3:
                verdictStr = "zv902"
                code = "zv902"
            case .other(let m):
                verdictStr = "not_zv902"
                code = m?.rawValue
            case .unknown:
                verdictStr = "unknown"
                code = nil
            }
            let tg = dev.runsTinkerglass
            let g3 = tg || verdictStr == "zv902"
            let adb = dev.isInServiceMode
            let e3tName = dev.productName.split(separator: "-").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } == "e3t"
            let asks = devices.count == 1 && !tg && !g3 && e3tName && (adb || dev.mayBeGoggles3OrIntegra)
            return AnalogUSBCensusEntry(
                key: dev.location.uppercased(),
                busName: dev.productName,
                code: code,
                verdict: verdictStr,
                tinkerglass: tg,
                g3: g3,
                adb: adb,
                asks: asks
            )
        }
    }
}

public struct AnalogUSBFacts: Equatable, Sendable {
    public var usb: String
    public var guardActive: Bool
    public var bus: String?
    public var adb: Bool
    public var asks: Bool
    public var chosen: String?
    public var key: String?
    public var model: String?
    public var code: String?

    public init(
        usb: String,
        guardActive: Bool = false,
        bus: String? = nil,
        adb: Bool = false,
        asks: Bool = false,
        chosen: String? = nil,
        key: String? = nil,
        model: String? = nil,
        code: String? = nil
    ) {
        self.usb = usb
        self.guardActive = guardActive
        self.bus = bus
        self.adb = adb
        self.asks = asks
        self.chosen = chosen
        self.key = key
        self.model = model
        self.code = code
    }
}

public struct AnalogADBRow: Equatable, Sendable {
    public let serial: String
    public let state: String
    public let description: String

    public init(serial: String, state: String, description: String) {
        self.serial = serial
        self.state = state
        self.description = description
    }
}

public struct NotReadError: Error, Equatable, Sendable {
    public let why: String
    public let detail: String

    public init(_ why: String, _ detail: String = "") {
        self.why = why
        self.detail = detail
    }
}

public struct VerifiedADBIdentity: Equatable, Sendable {
    public let serial: String
    public let transport: String
    public let device: String
    public let incremental: String
}

/// Minimal adb interface required by `AnalogController` (injectable for tests without real adb).
public protocol AnalogADBSession: AnyObject, Sendable {
    func devices() throws -> [AnalogADBRow]
    func pin(serial: String, transport: String)
    func shell(_ command: String, timeout: Double) throws -> String
}

public enum AnalogUSB {
    public static let goggles3Device = "e3t_zv902"
    public static let goggles3Code = "zv902"
    public static let n3AnalogFW = "01.00.0900"
    public static let getpropTimeoutSeconds = 10.0
    public static let nameCap = 80

    public static let modelNames: [String: String] = [
        "zv901": "DJI Goggles Integra",
        "zv900": "DJI Goggles 2",
        "zv300": "DJI Goggles N3",
    ]
    public static let productModels: [String: String] = [
        "e3t_zv902": "g3",
        "e3t_zv300": "n3",
        "e3t_zv900": "g2",
        "e3t_zv901": "integra",
    ]
    public static let codeModels: [String: String] = [
        "zv902": "g3",
        "zv300": "n3",
        "zv900": "g2",
        "zv901": "integra",
    ]

    public static func chosenName(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, value.count <= nameCap else { return nil }
        return trimmed
    }

    public static func usbFacts(census: [AnalogUSBCensusEntry], chosen: String? = nil) -> AnalogUSBFacts {
        let g3 = census.filter(\.g3)
        let target: AnalogUSBCensusEntry
        if let chosen, !chosen.isEmpty {
            let named = census.filter { !$0.busName.isEmpty && $0.busName.lowercased() == chosen.lowercased() }
            if named.isEmpty { return AnalogUSBFacts(usb: "chosen_gone", chosen: chosen) }
            if named.count > 1 { return AnalogUSBFacts(usb: "two") }
            if !(named[0].g3 || named[0].asks) { return AnalogUSBFacts(usb: "chosen_not_g3", chosen: chosen) }
            target = named[0]
        } else if census.isEmpty {
            return AnalogUSBFacts(usb: "none")
        } else if g3.isEmpty && census.count == 1 && census[0].asks {
            target = census[0]
        } else if g3.isEmpty {
            if census.count > 1 { return AnalogUSBFacts(usb: "no_goggles3") }
            let d = census[0]
            if let code = d.code, modelNames[code] != nil {
                return AnalogUSBFacts(usb: "model_unread", adb: d.adb, key: d.key)
            }
            return AnalogUSBFacts(usb: "other_dji")
        } else {
            target = g3[0]
        }
        if g3.count > 1 { return AnalogUSBFacts(usb: "two") }
        if census.contains(where: { $0.adb && $0 != target }) {
            return AnalogUSBFacts(usb: "adb_other")
        }
        return AnalogUSBFacts(
            usb: "goggles3",
            guardActive: target.tinkerglass,
            bus: target.busName,
            adb: target.adb,
            asks: !target.g3
        )
    }

    public static func strictDevice(_ text: String) -> String? {
        text.wholeMatch(of: /[a-z0-9_]{1,40}/) != nil ? text : nil
    }

    public static func strictIncremental(_ text: String) -> String? {
        text.wholeMatch(of: /[0-9]{1,12}/) != nil ? text : nil
    }

    public static func getprop(_ adb: any AnalogADBSession, _ name: String) -> String {
        guard let out = try? adb.shell("getprop " + name, timeout: getpropTimeoutSeconds) else { return "" }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
    }

    public static func oneADBRows(_ adb: any AnalogADBSession) throws(NotReadError) -> [AnalogADBRow] {
        do {
            return try adb.devices()
        } catch {
            throw NotReadError("adb", "\(error)")
        }
    }

    public static func oneADB(_ adb: any AnalogADBSession) throws(NotReadError) -> (serial: String, transport: String) {
        let rows = try oneADBRows(adb)
        if rows.count > 1 { throw NotReadError("adb_other", "\(rows.count) adb devices") }
        guard let first = rows.first else { throw NotReadError("no_adb") }
        guard first.state == "device", !first.serial.isEmpty,
              let match = first.description.firstMatch(of: /\btransport_id:(\d{1,9})\b/) else {
            throw NotReadError("no_adb")
        }
        guard Verdict.serialOK(first.serial) else { throw NotReadError("serial") }
        return (first.serial, String(match.1))
    }

    /// Reads and verifies `(serial, transport, device, incremental)` of the one adb device, pinning its transport id.
    public static func identity(_ adb: any AnalogADBSession) throws(NotReadError) -> VerifiedADBIdentity {
        let (serial, transport) = try oneADB(adb)
        adb.pin(serial: serial, transport: transport)
        guard let device = strictDevice(getprop(adb, "ro.product.device")) else {
            throw NotReadError("model_unread")
        }
        guard device == goggles3Device else {
            throw NotReadError("wrong_model", device)
        }
        guard let incremental = strictIncremental(getprop(adb, "ro.build.version.incremental")) else {
            throw NotReadError("firmware_unread")
        }
        return VerifiedADBIdentity(serial: serial, transport: transport, device: device, incremental: incremental)
    }

    public static func modelOf(device: String? = nil, code: String? = nil) -> String {
        if let d = device?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
            return productModels[d.lowercased()] ?? "unknown"
        }
        if let c = code?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
            return codeModels[c.lowercased()] ?? "unknown"
        }
        return "unknown"
    }

    public static func firmwareIn(_ listing: String) -> String? {
        for raw in listing.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            if let m = line.wholeMatch(of: /\s*\[([^\]]*)\]:\s*\[([^\]]*)\]/),
               String(m.1).contains("version") {
                let val = String(m.2).trimmingCharacters(in: .whitespacesAndNewlines)
                if val.wholeMatch(of: /\d{2}\.\d{2}\.\d{4}/) != nil {
                    return val
                }
            }
        }
        return nil
    }

    public static func modelStatus(model: String, firmware: String? = nil) -> String? {
        if model == "n3" {
            return firmware == n3AnalogFW ? "n3_fw" : "n3"
        }
        switch model {
        case "g2": return "g2"
        case "integra": return "integra"
        default: return nil
        }
    }

    public static func readOtherModel(_ adb: any AnalogADBSession, device: String, guardActive: Bool = false) -> PanelRead? {
        let model = modelOf(device: device)
        guard model != "g3" && model != "unknown" else { return nil }
        let listing = (try? adb.shell("getprop", timeout: getpropTimeoutSeconds)) ?? ""
        let code = device.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(separator: "_").last.map(String.init) ?? ""
        return PanelRead(
            ok: false, why: "not_goggles3", detail: code, firmware: firmwareIn(listing),
            guardActive: guardActive
        )
    }
}
