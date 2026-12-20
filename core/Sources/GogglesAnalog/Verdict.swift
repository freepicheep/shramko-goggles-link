// Menu-cli/1 verbs, states, strict final-line parsing and outcome judgement (1.7.1 spec A0).
// Ported from gui/analog_runner.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public enum AnalogVerb: String, CaseIterable, Sendable {
    case status
    case `try` = "try"
    case end
    case install
    case remove
    case bootOn = "boot-on"
    case bootOff = "boot-off"
    case usbOff = "usb-off"
    case usbOn = "usb-on"

    public var isWrite: Bool {
        switch self {
        case .install, .remove, .bootOn, .bootOff, .usbOff, .usbOn: true
        case .status, .try, .end: false
        }
    }

    public var isRestore: Bool {
        switch self {
        case .end, .remove, .bootOff: true
        default: false
        }
    }

    public var isWayOut: Bool { isRestore }

    public var requiresConsent: Bool {
        switch self {
        case .try, .install, .bootOn, .usbOn: true
        default: false
        }
    }

    public var expectedStates: Set<AnalogDeviceState> {
        switch self {
        case .status: Set(AnalogDeviceState.allCases)
        case .try: [.temporaryUntilPowerOff]
        case .end, .remove: [.notInstalled]
        case .install, .bootOn: [.onAtPowerOn]
        case .bootOff: [.installedNotAtPowerOn, .turnedOff]
        case .usbOff, .usbOn: AnalogDeviceState.installedStates
        }
    }
}

public enum AnalogDeviceState: String, CaseIterable, Sendable {
    case notInstalled = "not_installed"
    case temporaryUntilPowerOff = "temporary_until_power_off"
    case onAtPowerOn = "on_at_power_on"
    case installedNotAtPowerOn = "installed_not_at_power_on"
    case turnedOff = "turned_off"
    case pausedAfterFailedStarts = "paused_after_failed_starts"
    case firmwareChanged = "firmware_changed"
    case leftovers

    public static let installedStates: Set<AnalogDeviceState> = [
        .onAtPowerOn, .installedNotAtPowerOn, .turnedOff, .pausedAfterFailedStarts,
    ]

    public var isInstalled: Bool { Self.installedStates.contains(self) }
}

public enum RunOutcome: String, Equatable, Sendable {
    case done
    case restored
    case notRestored = "not_restored"
    case notAsDeclared = "not_as_declared"
    case needsRisk = "needs_risk"
    case refused
    case failed
}

public enum Verdict {
    public static let contract: Int64 = 1
    public static let `protocol` = "menu-cli/1"
    public static let notFullyRestored = "NOT FULLY RESTORED"
    public static let usageRC: Int32 = 64
    public static let maxFinalLine = 64 * 1024

    public static func serialOK(_ serial: String) -> Bool {
        serial.wholeMatch(of: /[A-Za-z0-9._:][A-Za-z0-9._:-]{0,63}/) != nil
    }

    public static func incrementalOK(_ incremental: String) -> Bool {
        incremental.wholeMatch(of: /[0-9]{1,12}/) != nil
    }

    public static func labelOK(_ label: String) -> Bool {
        label.wholeMatch(of: /[A-Za-z0-9._-]{1,40}/) != nil
    }

    public static func adbVersionOK(_ version: String) -> Bool {
        version.wholeMatch(of: /[0-9][0-9A-Za-z.+-]{0,39}/) != nil
    }

    /// Parses the CLI's last stdout line as a strict JSON object (no duplicate keys, no NaN/Infinity).
    public static func parseFinal(_ line: String?) -> [String: JSONValue]? {
        guard let line else { return nil }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, line.count <= maxFinalLine else { return nil }
        guard let doc = try? StrictJSON.parse(trimmed, asciiOnly: false) else { return nil }
        return doc.objectValue
    }

    static func speaks(_ final: [String: JSONValue]?, verb: AnalogVerb) -> Bool {
        guard let final else { return false }
        return final["contract"]?.intValue == contract
            && final["protocol"]?.stringValue == `protocol`
            && final["verb"]?.stringValue == verb.rawValue
    }

    static func hasNotFully(_ final: [String: JSONValue]?, logText: String = "") -> Bool {
        if logText.contains(notFullyRestored) { return true }
        guard let final else { return false }
        if let text = final["text"]?.stringValue, text.contains(notFullyRestored) { return true }
        if let code = final["code"]?.stringValue, code.contains(notFullyRestored) { return true }
        if let result = final["result"] {
            let encoded = String(decoding: StrictJSON.encode(result, pretty: false, asciiOnly: false), as: UTF8.self)
            if encoded.contains(notFullyRestored) { return true }
        }
        return false
    }

    /// Evaluates one verb from its exit code, final JSON object, declared `writes` and log text.
    public static func judge(
        verb: AnalogVerb,
        rc: Int32,
        final: [String: JSONValue]?,
        writes: [String]? = nil,
        logText: String = ""
    ) -> (outcome: RunOutcome, code: String?) {
        let valid = speaks(final, verb: verb)
        let code = valid ? final?["code"]?.stringValue : nil
        if rc == usageRC {
            return (verb.isRestore ? .notRestored : .refused, "usage")
        }
        if valid, let writes {
            if let resultObj = final?["result"]?.objectValue, let wroteVal = resultObj["wrote"], wroteVal != .null {
                guard let arr = wroteVal.arrayValue, arr.allSatisfy({ $0.stringValue != nil }) else {
                    return (.notAsDeclared, code)
                }
                let wrote = arr.compactMap(\.stringValue)
                if !WritePolicy.wroteAsDeclared(writes: writes, wrote: wrote) {
                    return (.notAsDeclared, code)
                }
            }
        }
        let state = final?["state"]?.stringValue.flatMap(AnalogDeviceState.init(rawValue:))
        var good = rc == 0 && valid && final?["ok"]?.boolValue == true
            && (state.map(verb.expectedStates.contains) ?? false)
            && !hasNotFully(final, logText: logText)
        if verb.isRestore {
            if good && verb != .bootOff
                && final?["stock_now"]?.boolValue == false
                && final?["needs_power_cycle"]?.boolValue == false {
                good = false
            }
            return (good ? .restored : .notRestored, code)
        }
        if good { return (.done, code) }
        if rc == 2 { return (.needsRisk, code) }
        if rc == 3 { return (.refused, code) }
        return (.failed, code)
    }

    /// True when the immediate `status --json` after a restore verb agrees with its expected state.
    public static func statusAgrees(
        for verb: AnalogVerb,
        rc: Int32,
        final: [String: JSONValue]?,
        logText: String = ""
    ) -> Bool {
        let state = final?["state"]?.stringValue.flatMap(AnalogDeviceState.init(rawValue:))
        return rc == 0
            && speaks(final, verb: .status)
            && final?["ok"]?.boolValue == true
            && (state.map(verb.expectedStates.contains) ?? false)
            && !hasNotFully(final, logText: logText)
    }
}
