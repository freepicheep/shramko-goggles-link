// The A2 row table (`chooseRow`): turns panel facts into the exact row, primary button, actions and banner.
// Ported from gui/analog.py (`choose_row`, `asks_check`). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public struct OfferCard: Equatable, Sendable {
    public let version: String
    public let status: String
    public let cards: [String]
    public let runnable: Bool
    public let whyNot: [String]
    public let headline: String?
    public let zipSize: Int64
    public let writes: [String]
    public let needsChannel: Bool
    public let statusText: String?
    public let limits: [String]
    public let notesURL: String?
    public let colour: Bool?
    public let use: [String]

    public init(
        version: String,
        status: String = "recommended",
        cards: [String] = [],
        runnable: Bool = true,
        whyNot: [String] = [],
        headline: String? = nil,
        zipSize: Int64 = 0,
        writes: [String] = [],
        needsChannel: Bool = false,
        statusText: String? = nil,
        limits: [String] = [],
        notesURL: String? = nil,
        colour: Bool? = nil,
        use: [String] = []
    ) {
        self.version = version
        self.status = status
        self.cards = cards
        self.runnable = runnable
        self.whyNot = whyNot
        self.headline = headline
        self.zipSize = zipSize
        self.writes = writes
        self.needsChannel = needsChannel
        self.statusText = statusText
        self.limits = limits
        self.notesURL = notesURL
        self.colour = colour
        self.use = use
    }

    public init(from offer: ChannelOffer) {
        let v = offer.version
        self.init(
            version: v.version, status: v.status, cards: offer.cards, runnable: offer.runnable,
            whyNot: offer.whyNot, headline: v.headline, zipSize: v.zipSize, writes: v.writes,
            needsChannel: v.needsChannel, statusText: v.statusText, limits: Array(v.limits.prefix(6)),
            notesURL: v.notesURL, colour: v.colour, use: Array(v.use.prefix(8))
        )
    }
}

public struct NewerVersionInfo: Equatable, Sendable {
    public let version: String
    public let headline: String?
    public init(version: String, headline: String? = nil) {
        self.version = version
        self.headline = headline
    }
}

public struct WithdrawnRowInfo: Equatable, Sendable {
    public let reason: String?
    public let nextVersion: String?
    public init(reason: String? = nil, nextVersion: String? = nil) {
        self.reason = reason
        self.nextVersion = nextVersion
    }
}

public struct PanelRead: Equatable, Sendable {
    public var ok: Bool
    public var why: String?
    public var detail: String?
    public var firmware: String?
    public var usbKey: String?
    public var serial: String?
    public var transport: String?
    public var device: String?
    public var incremental: String?
    public var guardActive: Bool
    public var state: AnalogDeviceState?
    public var known: Bool
    public var hasBusKey: Bool
    public var busKey: String?
    public var fwName: String?
    public var fwList: [String]
    public var key: String?
    public var mainFW: Bool
    public var main: OfferCard?
    public var others: [OfferCard]
    public var statusOutcome: RunOutcome?
    public var statusWhy: String?
    public var usbAtPowerOn: Bool
    public var needsPowerCycle: Bool
    public var stockNow: Bool
    public var nothingInMemory: Bool
    public var analogInMemory: Bool
    public var oursPkg: Bool?
    public var oursReason: String?
    public var foreign: Bool
    public var ours: Bool?
    public var installedVersion: String?
    public var installedSHA: String?
    public var withdrawn: WithdrawnRowInfo?
    public var newer: NewerVersionInfo?

    public init(
        ok: Bool = false,
        why: String? = nil,
        detail: String? = nil,
        firmware: String? = nil,
        usbKey: String? = nil,
        serial: String? = nil,
        transport: String? = nil,
        device: String? = nil,
        incremental: String? = nil,
        guardActive: Bool = false,
        state: AnalogDeviceState? = nil,
        known: Bool = false,
        hasBusKey: Bool = false,
        busKey: String? = nil,
        fwName: String? = nil,
        fwList: [String] = [],
        key: String? = nil,
        mainFW: Bool = false,
        main: OfferCard? = nil,
        others: [OfferCard] = [],
        statusOutcome: RunOutcome? = nil,
        statusWhy: String? = nil,
        usbAtPowerOn: Bool = false,
        needsPowerCycle: Bool = false,
        stockNow: Bool = false,
        nothingInMemory: Bool = false,
        analogInMemory: Bool = false,
        oursPkg: Bool? = nil,
        oursReason: String? = nil,
        foreign: Bool = false,
        ours: Bool? = nil,
        installedVersion: String? = nil,
        installedSHA: String? = nil,
        withdrawn: WithdrawnRowInfo? = nil,
        newer: NewerVersionInfo? = nil
    ) {
        self.ok = ok
        self.why = why
        self.detail = detail
        self.firmware = firmware
        self.usbKey = usbKey
        self.serial = serial
        self.transport = transport
        self.device = device
        self.incremental = incremental
        self.guardActive = guardActive
        self.state = state
        self.known = known
        self.hasBusKey = hasBusKey
        self.busKey = busKey
        self.fwName = fwName
        self.fwList = fwList
        self.key = key
        self.mainFW = mainFW
        self.main = main
        self.others = others
        self.statusOutcome = statusOutcome
        self.statusWhy = statusWhy
        self.usbAtPowerOn = usbAtPowerOn
        self.needsPowerCycle = needsPowerCycle
        self.stockNow = stockNow
        self.nothingInMemory = nothingInMemory
        self.analogInMemory = analogInMemory
        self.oursPkg = oursPkg
        self.oursReason = oursReason
        self.foreign = foreign
        self.ours = ours
        self.installedVersion = installedVersion
        self.installedSHA = installedSHA
        self.withdrawn = withdrawn
        self.newer = newer
    }
}

public struct RowFacts: Equatable, Sendable {
    public var usb: String = "none"
    public var chosen: String?
    public var model: String?
    public var code: String?
    public var key: String?
    public var adb: Bool = false
    public var asks: Bool = false
    public var guardActive: Bool = false
    public var journalLive: Bool = false
    public var runner: String?
    public var channelPresent: Bool = false
    public var channelProblem: String?
    public var installAllowed: Bool = true
    public var pcScreen: Bool = false
    public var djiAssistant: Bool = false
    public var lockHeld: Bool = false
    public var notRestored: Bool = false
    public var notRestoredOther: Bool = false
    public var unfinished: String?
    public var removed: Bool = false
    public var held: Bool = false
    public var sizeMB: Double?
    public var read: PanelRead?
    public var codes: [String] = []

    public init() {}
}

public struct RowDecision: Equatable, Sendable {
    public let row: String
    public let primary: String?
    public let actions: [String]
    public let banner: String?
    public let tryOnly: Bool
    public let params: [String: JSONValue]
}

public enum RowChoice {
    public static let checkRows: Set<String> = [
        "adb_other", "goggles3", "dji_assistant", "lock_held", "removed", "firmware_changed",
        "not_read", "not_restored", "goggles3_asks", "not_restored_other", "running_outside",
    ]
    public static let noCheckCodes: Set<String> = [
        "busy", "consent", "foreign", "not_startable", "pc_screen", "run_live", "write_verb",
        "usb_guard", "nothing_to_cancel", "usage", "refused", "arguments", "serial", "no_browser",
        "no_panel", "not_ours", "not_needed", "started_outside",
    ]
    public static let rowSaysCodes: Set<String> = [
        "usb_chosen_not_g3", "usb_chosen_gone", "usb_adb_other", "usb_no_goggles3",
    ]

    /// True when the UI text for `code` tells the person to press "Check my goggles".
    public static func asksCheck(_ code: String?) -> Bool {
        guard let code else { return false }
        let base = String(code.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        return !base.isEmpty && !noCheckCodes.contains(base) && !rowSaysCodes.contains(base)
    }

    public static func chooseRow(_ f: RowFacts) -> RowDecision {
        var r = chooseBaseRow(f)
        if r.primary != "check" && !r.actions.contains("check")
            && (checkRows.contains(r.row) || f.codes.contains(where: asksCheck)) {
            r = RowDecision(
                row: r.row, primary: r.primary, actions: r.actions + ["check"],
                banner: r.banner, tryOnly: r.tryOnly, params: r.params
            )
        }
        return r
    }

    private static func chooseBaseRow(_ f: RowFacts) -> RowDecision {
        let banner: String? = switch f.channelProblem {
        case "check_failed": "check_failed"
        case "offline": "offline"
        default: nil
        }
        let tryOnly = f.channelProblem == "offline" || !f.installAllowed

        func makeRow(_ name: String, primary: String? = nil, actions: [String] = [], params: [String: JSONValue] = [:]) -> RowDecision {
            let acts = actions.filter { !(tryOnly && ($0 == "install" || $0 == "update")) }
            return RowDecision(row: name, primary: primary, actions: acts, banner: banner, tryOnly: tryOnly, params: params)
        }

        func otherRow(_ r: PanelRead) -> RowDecision {
            let code = r.detail
            let model = code.flatMap { AnalogUSB.modelNames[$0] }
            let status = AnalogUSB.modelStatus(model: AnalogUSB.modelOf(code: code), firmware: r.firmware)
            return makeRow("other_goggles", primary: "ask_analog", params: [
                "model": model.map(JSONValue.string) ?? .null,
                "code": code.map(JSONValue.string) ?? .null,
                "status": status.map(JSONValue.string) ?? .null,
                "fw": r.firmware.map(JSONValue.string) ?? .null,
                "need": .string(AnalogUSB.n3AnalogFW),
            ])
        }

        if f.journalLive || f.runner == "write" { return makeRow("run_live") }
        if f.channelProblem == "contract_newer" { return makeRow("contract_newer", primary: "update_program") }

        switch f.usb {
        case "none": return makeRow("none")
        case "two": return makeRow("two")
        case "chosen_not_g3", "chosen_gone":
            return makeRow(f.usb, params: ["chosen": f.chosen.map(JSONValue.string) ?? .null])
        case "adb_other": return makeRow("adb_other", primary: "check")
        case "no_goggles3": return makeRow("no_goggles3")
        case "other_goggles":
            return makeRow("other_goggles", primary: "ask_analog", params: [
                "model": f.model.map(JSONValue.string) ?? .null,
                "code": f.code.map(JSONValue.string) ?? .null,
            ])
        case "model_unread":
            let r: PanelRead? = (f.read?.usbKey == f.key) ? f.read : nil
            if let r, r.why == "not_goggles3" { return otherRow(r) }
            if let r, r.why == "adb_other" { return makeRow("adb_other", primary: "check") }
            return makeRow("model_unread", primary: f.adb ? "check" : nil,
                           params: ["need": .string(AnalogUSB.n3AnalogFW)])
        case "goggles3": break
        default: return makeRow("other_dji")
        }

        let r = f.read
        let older = (r != nil) && (r?.known == true) && (r?.mainFW == false)
        if f.notRestoredOther && r == nil && f.runner != "try" {
            return makeRow("not_restored_other", primary: "check")
        }
        if f.notRestored && f.runner != "try" {
            return makeRow("not_restored", primary: "retry_restore", actions: ["report"])
        }
        if let r, PanelFacts.outsideTemporary(ok: r.ok, state: r.state, ours: r.ours, foreign: r.foreign),
           f.runner != "try" {
            return makeRow("running_outside", primary: "check")
        }
        if f.runner == "try" || r?.state == .temporaryUntilPowerOff {
            return makeRow(older ? "running_older" : "running", primary: "stop")
        }
        if f.pcScreen { return makeRow("pc_screen", primary: "stop_pc_screen") }
        if f.djiAssistant { return makeRow("dji_assistant", primary: "check") }
        if f.lockHeld { return makeRow("lock_held") }

        guard let r else {
            if !f.channelPresent {
                return makeRow("internet_once", primary: "retry", params: ["size_mb": f.sizeMB.map(JSONValue.double) ?? .null])
            }
            if f.asks { return makeRow("goggles3_asks", primary: "check") }
            return makeRow("goggles3", primary: "check", params: ["size_mb": f.sizeMB.map(JSONValue.double) ?? .null])
        }
        if !r.ok {
            if r.why == "not_goggles3" { return otherRow(r) }
            if r.why == "adb_other" || r.why == "wrong_model" { return makeRow("adb_other", primary: "check") }
            return makeRow("not_read", primary: "check", params: ["why": r.why.map(JSONValue.string) ?? .null])
        }

        let state = r.state
        if r.foreign || (state == .leftovers && r.ours != true) {
            return makeRow("foreign")
        }
        if let unfinished = f.unfinished, !unfinished.isEmpty {
            return makeRow("unfinished", primary: "remove", params: ["verb": .string(unfinished)])
        }
        if f.guardActive || (state?.isInstalled == true && r.usbAtPowerOn) {
            let acts = (state?.isInstalled == true || state == .firmwareChanged) ? ["remove"] : []
            return makeRow("guard", primary: "usb_off", actions: acts)
        }
        if state == .firmwareChanged {
            return makeRow("firmware_changed", primary: "remove")
        }
        if !f.channelPresent {
            return makeRow("internet_once", primary: "retry", params: ["size_mb": f.sizeMB.map(JSONValue.double) ?? .null])
        }
        if !r.known {
            return makeRow("fw_unknown", primary: "tell_firmware",
                           actions: state?.isInstalled == true ? ["remove"] : [],
                           params: [
                            "fw": r.incremental.map(JSONValue.string) ?? .null,
                            "fw_list": .array(r.fwList.map(JSONValue.string)),
                           ])
        }
        if state == .leftovers {
            return makeRow("leftovers", primary: "clean_up")
        }
        if state?.isInstalled == true {
            if let withdrawn = r.withdrawn {
                return makeRow("installed_withdrawn", primary: "remove", params: [
                    "reason": withdrawn.reason.map(JSONValue.string) ?? .null,
                    "version": withdrawn.nextVersion.map(JSONValue.string) ?? .null,
                ])
            }
            if let newer = r.newer {
                return makeRow("update", primary: "update", actions: ["remove", "boot_switch"], params: [
                    "old": r.installedVersion.map(JSONValue.string) ?? .null,
                    "new": .string(newer.version),
                    "headline": newer.headline.map(JSONValue.string) ?? .null,
                ])
            }
            return makeRow("installed", primary: nil, actions: ["boot_switch", "remove"], params: [
                "version": r.installedVersion.map(JSONValue.string) ?? .null,
            ])
        }
        if f.removed && r.needsPowerCycle {
            return makeRow("removed")
        }
        if PanelFacts.olderVersionOn(oursPkg: r.oursPkg, oursReason: r.oursReason) {
            return makeRow("older_ours", primary: "remove")
        }
        let held = f.held ? ["remove"] : []
        let cards = r.main?.cards ?? []
        if cards.isEmpty {
            if older {
                return makeRow("older_not_startable", primary: nil, actions: held,
                               params: ["fw_name": r.fwName.map(JSONValue.string) ?? .null])
            }
            return makeRow("nothing_startable", primary: "tell_firmware", actions: held,
                           params: ["fw_name": r.fwName.map(JSONValue.string) ?? .null])
        }
        if older {
            return makeRow("ready_older", primary: "start", actions: ["start"] + held,
                           params: ["fw_name": r.fwName.map(JSONValue.string) ?? .null])
        }
        let acts = (cards.contains("permanent") ? ["install"] : []) + ["start"] + held
        let ready = makeRow("ready", primary: "start", actions: acts, params: [
            "fw_name": r.fwName.map(JSONValue.string) ?? .null,
            "version": (r.main?.version).map(JSONValue.string) ?? .null,
        ])
        if ready.actions.contains("install") {
            return RowDecision(row: ready.row, primary: "install", actions: ready.actions,
                               banner: ready.banner, tryOnly: ready.tryOnly, params: ready.params)
        }
        return ready
    }
}
