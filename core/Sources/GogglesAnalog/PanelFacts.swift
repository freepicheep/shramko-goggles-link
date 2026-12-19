// Per-goggles persistent facts, PC-screen gate, USB slot mutex, lock-owner inspection and safety predicates.
// Ported from gui/analog.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

public enum KeepGateReason: String, Equatable, Sendable {
    case analogBusy = "analog_busy"
    case keep
    case afterTry = "after_try"
    case powerCycle = "power_cycle"
}

public struct RunFacts: Equatable, Sendable {
    public struct USBState: Equatable, Sendable {
        public let now: Bool?
        public let atPowerOn: Bool?
        public init(now: Bool?, atPowerOn: Bool?) {
            self.now = now
            self.atPowerOn = atPowerOn
        }
    }

    public let verb: String
    public let outcome: RunOutcome?
    public let code: String?
    public let rc: Int32?
    public let text: String?
    public let state: AnalogDeviceState?
    public let tinkerglassUSB: USBState?
    public let stockNow: Bool?
    public let needsPowerCycle: Bool?
    public let left: [String]?
}

/// The goggles' one USB user between the PC screen and the Analog FPV panel.
public final class UsbSlot: Sendable {
    private let owner = Locked<ObjectIdentifier?>(nil)

    public init() {}

    /// Sets owner BEFORE asking `busy`: a concurrent PC-screen Start either sees it or ran first and makes `busy()` true.
    public func take(owner token: AnyObject, busy: (() -> Bool)? = nil) -> Bool {
        let id = ObjectIdentifier(token)
        return owner.with { current in
            if let current, current != id { return false }
            let prev = current
            current = id
            if let busy, busy() {
                current = prev
                return false
            }
            return true
        }
    }

    public func release(owner token: AnyObject) {
        let id = ObjectIdentifier(token)
        owner.with { current in
            if current == id { current = nil }
        }
    }

    public func isHeld(by token: AnyObject) -> Bool {
        owner.value == ObjectIdentifier(token)
    }

    public var isHeld: Bool { owner.value != nil }
}

public enum PanelFacts {
    public static let panelStateFilename = "panel-state.json"
    public static let keepFactsKey = "keep_goggles"
    public static let powerCycleFactsKey = "power_cycle_goggles"
    public static let cycleUnknownKey = "power_cycle_unknown"
    public static let analogSeenKey = "analog_seen"
    public static let restoreOnKey = "restore_on"
    public static let olderOurs = "older_ours"
    public static let otherTinkerglass = "other_tinkerglass"
    public static let cliRefusals: Set<String> = ["usage", "tampered", "cli_busy", "dji_assistant", "refused"]
    public static let notOursVerbs: Set<AnalogVerb> = [.try, .install]
    public static let textCap = 600

    /// Lead decision D2: SHA-256 of the uppercased unit serial inside a bus name (never the shared adb serial).
    public static func gogglesKey(_ unit: String) -> String {
        sha256Hex(Data(unit.uppercased().utf8))
    }

    /// `gogglesKey` of the unit serial in `Goggles3-<SN>` or `e3t-<SN>`, else nil (unknown key).
    public static func busKey(_ busName: String?) -> String? {
        guard let busName else { return nil }
        guard let m = busName.wholeMatch(of: /\s*(?:goggles3|e3t)-([A-Za-z0-9]{1,64})\s*/.ignoresCase()) else {
            return nil
        }
        return gogglesKey(String(m.1))
    }

    static func stringList(in saved: [String: JSONValue], key: String) -> [String]? {
        guard let val = saved[key] else { return [] }
        guard let arr = val.arrayValue else { return nil }
        let strings = arr.compactMap(\.stringValue)
        return strings.count == arr.count ? strings : nil
    }

    /// Reads `panel-state.json` facts for goggles `bus` (nil = unknown key: every stored fact blocks).
    public static func keepGate(saved: [String: JSONValue]?, bus: String? = nil, pauseOK: Bool = false) -> KeepGateReason? {
        guard let saved else { return .keep }
        let key = busKey(bus)
        guard let keepKeys = stringList(in: saved, key: keepFactsKey) else { return .keep }
        let hasKeep = saved["keep"]?.boolValue == true
            || (!keepKeys.isEmpty && (key == nil || keepKeys.contains(key!)))
        if hasKeep && !pauseOK {
            return .keep
        }
        if isTruthy(saved["try_up"]) {
            return .afterTry
        }
        guard let cycleKeys = stringList(in: saved, key: powerCycleFactsKey) else { return .powerCycle }
        let hasCycle = saved[cycleUnknownKey]?.boolValue == true
            || (!cycleKeys.isEmpty && (key == nil || cycleKeys.contains(key!)))
        if hasCycle {
            return .powerCycle
        }
        return nil
    }

    static func isTruthy(_ value: JSONValue?) -> Bool {
        switch value {
        case nil, .null: false
        case .bool(let b): b
        case .int(let i): i != 0
        case .double(let d): d != 0
        case .string(let s): !s.isEmpty
        case .array(let a): !a.isEmpty
        case .object(let o): !o.isEmpty
        }
    }

    /// Loads `panel-state.json`: empty dict if missing, nil if unreadable/corrupt.
    public static func readStateFile(_ url: URL) -> [String: JSONValue]? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return [:]
        } catch {
            return nil
        }
        guard let doc = try? StrictJSON.parse(data, asciiOnly: false) else { return nil }
        return doc.objectValue
    }

    /// Default per-user Analog FPV data directory (`%LOCALAPPDATA%\ShramkoGogglesLink\analog` or `~/ShramkoGogglesLink/analog`).
    public static func defaultBase(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        defaultAnalogBase(environment: environment)
    }

    /// Standalone PC-screen gate when no `AnalogController` is active in this process.
    public static func standalonePCScreenGate(
        base: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bus: String? = nil,
        pauseOK: Bool = false
    ) -> KeepGateReason? {
        let dir = base ?? defaultAnalogBase(environment: environment)
        if AnalogJournal(path: dir.appendingPathComponent("journal.json")).live() != nil {
            return .analogBusy
        }
        return keepGate(saved: readStateFile(dir.appendingPathComponent(panelStateFilename)), bus: bus, pauseOK: pauseOK)
    }

    /// Plain text safe for UI display: replaces non-printable characters with spaces and caps length.
    public static func plain(_ text: String?, cap: Int = textCap) -> String? {
        guard let text else { return nil }
        let clean = String(text.unicodeScalars.map { s in
            (s.value >= 0x20 && s.value != 0x7F && !s.properties.isDefaultIgnorableCodePoint) ? Character(s) : " "
        })
        return String(clean.prefix(cap))
    }

    public static func panelCode(code: String?, final: [String: JSONValue]?) -> String? {
        if code == "busy" { return "cli_busy" }
        let text = final?["text"]?.stringValue ?? ""
        if code == "refused" && text.contains("DJI Assistant") { return "dji_assistant" }
        return code
    }

    public static func panelCode(_ run: AnalogRun) -> String? {
        panelCode(code: run.code, final: run.final)
    }

    public static func runFacts(_ run: AnalogRun) -> RunFacts {
        let fin = run.final ?? [:]
        let res = fin["result"]?.objectValue ?? [:]
        let usb = fin["tinkerglass_usb"]?.objectValue.map {
            RunFacts.USBState(now: $0["now"]?.boolValue, atPowerOn: $0["at_power_on"]?.boolValue)
        }
        let leftRaw = fin["left"] ?? res["left"]
        let left = leftRaw?.arrayValue.map { arr in
            arr.prefix(20).compactMap { $0.stringValue.flatMap { plain($0, cap: 200) } }
        }
        return RunFacts(
            verb: run.verb.rawValue,
            outcome: run.outcome,
            code: panelCode(run),
            rc: run.rc,
            text: plain(fin["text"]?.stringValue),
            state: fin["state"]?.stringValue.flatMap(AnalogDeviceState.init(rawValue:)),
            tinkerglassUSB: usb,
            stockNow: fin["stock_now"]?.boolValue,
            needsPowerCycle: fin["needs_power_cycle"]?.boolValue,
            left: left
        )
    }

    /// Reads the PID holding the analog CLI's lock (directory with `owner` or plain PID file).
    /// Returns nil when absent, -1 when present but unreadable (counted as held). Read-only.
    public static func lockOwner(_ url: URL) -> Int32? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return nil }
        if isDir.boolValue {
            let ownerURL = url.appendingPathComponent("owner")
            guard let data = try? Data(contentsOf: ownerURL) else { return -1 }
            let text = String(decoding: data.prefix(300), as: UTF8.self)
            guard let m = text.firstMatch(of: /\bpid (\d{1,10})\b/), let pid = Int32(m.1) else { return -1 }
            return pid
        }
        guard let data = try? Data(contentsOf: url) else { return -1 }
        let text = String(decoding: data.prefix(200), as: UTF8.self)
        guard let m = text.wholeMatch(of: /\s*(?:pid[=: ]\s*)?([0-9]{1,10})\s*(?:\r?\n)?/),
              let pid = Int32(m.1) else { return -1 }
        return pid
    }

    /// Reads `(ours_pkg, ours_reason)` from a CLI final JSON (top-level or inside `result`).
    public static func cliOurs(_ fin: [String: JSONValue]?) -> (oursPkg: Bool?, reason: String?) {
        guard let fin else { return (nil, nil) }
        let res = fin["result"]?.objectValue ?? [:]
        let pkg = fin["ours"]?.boolValue ?? res["ours"]?.boolValue
        func validReason(_ dict: [String: JSONValue]) -> String? {
            guard let s = dict["ours_reason"]?.stringValue,
                  s.wholeMatch(of: /[a-z][a-z0-9_]{0,39}/) != nil else { return nil }
            return s
        }
        return (pkg, validReason(fin) ?? validReason(res))
    }

    /// Item 8(d): an earlier analog version of ours is on the goggles.
    public static func olderVersionOn(oursPkg: Bool?, oursReason: String?) -> Bool {
        oursPkg == false && oursReason == olderOurs
    }

    /// Lead 38 item 5: whether a restore verb is still needed on this read.
    public static func restoreNeeded(verb: AnalogVerb, state: AnalogDeviceState?, ours: Bool?) -> Bool {
        let oursLeft = state == .leftovers && ours == true
        switch verb {
        case .end: return state == .temporaryUntilPowerOff || oursLeft
        case .remove: return (state?.isInstalled == true) || state == .firmwareChanged || oursLeft
        case .bootOff: return state == .onAtPowerOn
        default: return false
        }
    }

    /// 172-c B1: restore rule for a `not_restored` fact of unknown goggles (never counts a Keep install or outside Try).
    public static func restoreNeededUnknown(
        verb: AnalogVerb,
        ok: Bool,
        state: AnalogDeviceState?,
        ours: Bool?,
        foreign: Bool
    ) -> Bool {
        restoreNeeded(verb: verb, state: state, ours: ours)
            && (state == .temporaryUntilPowerOff || state == .leftovers)
            && !outsideTemporary(ok: ok, state: state, ours: ours, foreign: foreign)
    }

    /// 172-c M1: whether the user's End / Remove / Boot-off button makes sense on this read.
    public static func meaningfulNow(verb: AnalogVerb, state: AnalogDeviceState?, ours: Bool?, held: Bool = false) -> Bool {
        switch verb {
        case .end: return restoreNeeded(verb: .end, state: state, ours: ours)
        case .remove: return (state?.isInstalled == true) || state == .firmwareChanged || state == .leftovers || held
        case .bootOff: return state == .onAtPowerOn
        default: return true
        }
    }

    /// 172-c m1: an ok read of a Temporary started outside this program.
    public static func outsideTemporary(ok: Bool, state: AnalogDeviceState?, ours: Bool?, foreign: Bool) -> Bool {
        ok && state == .temporaryUntilPowerOff && (foreign || ours == false)
    }

    /// Lead 38 item 7: an ok read showing a Try session of ours left running by another run.
    public static func tryLeftUp(ok: Bool, state: AnalogDeviceState?, ours: Bool?) -> Bool {
        ok && ours == true && (state == .temporaryUntilPowerOff || state == .leftovers)
    }
}
