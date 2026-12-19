// Goggles 3 with tinkerglass' Analog FPV installed (Permanent mode): read-only detection,
// refusal decisions, rule S handover through `tgd stop`, UI settle wait and end texts.
// Ported from orchestrator/tg_coexist.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesDeploy
import GogglesProtocol

public struct CoexistRefusal: Error, Equatable, Sendable {
    public let code: String
    public let text: String

    public init(code: String, text: String? = nil) {
        self.code = code
        self.text = text ?? Coexist.texts[code] ?? Coexist.texts["B3"]!
    }
}

public struct CoexistLost: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

public enum CoexistAnalogState: String, Equatable, Sendable {
    case live, on, due, chosen, off
}

public struct CoexistUIProcess: Equatable, Sendable {
    public let pid: String
    public let isTinkerglass: Bool
    public let isOurs: Bool
    public let startTicks: Int64?
}

public struct CoexistState: Equatable, Sendable {
    public let complete: Bool
    public let doubt: [String]
    /// nil when T1 could not be read or /vendor/tinkerglass exists without tgd.
    public let installed: Bool?
    public let armed: Bool
    public let disabled: Bool
    public let t4: [String: String]
    public let uptime: Double?
    public let bootID: String?
    public let sel: String?
    public let props: [String: String]
    public let marker: String
    public let bootmode: String?
    public let locks: Set<Int64>
    public let locksReadable: Bool
    public let slockIno: Int64?
    public let vendorIno: Int64?
    public let svlockIno: Int64?
    public let analogView: [String]
    public let wd: [String]
    public let wdCheck: Bool
    public let wdSHA: String?
    public let uis: [CoexistUIProcess]
    public let liveTGD: [String]
    public let live: Bool
    public let sessionLine: String
    public let session: [String: String]
    public let sessionOK: Bool
    public let stale: Bool
    public let uiAge: Double?
    public let t5a: [String: String]?
    public let t5bState: String?
    public let t5bAge: Double?
    public let t5d: [String: String]
    public let t5dRC: String?
    public let t5c: Bool
}

public struct CoexistSessionFlags: Equatable, Sendable {
    public var tgPaused = false
    public var tgInstalled = false
    public var selinuxWrote = false
    public var radioNotBack = false

    public init(tgPaused: Bool = false, tgInstalled: Bool = false, selinuxWrote: Bool = false, radioNotBack: Bool = false) {
        self.tgPaused = tgPaused
        self.tgInstalled = tgInstalled
        self.selinuxWrote = selinuxWrote
        self.radioNotBack = radioNotBack
    }
}

/// Rule R cache: `tgd status` at most once per live session (keyed by boot_id and tgd pids).
public final class CoexistRuleR: Sendable {
    private struct Cache: Sendable {
        var asked = false
        var ram: Bool?
        var bootID: String?
        var sessionTGD: String?
        var liveTGD: [String] = []
    }
    private let cache = Locked(Cache())

    public init() {}

    public func reset() {
        cache.value = Cache()
    }

    public func statusRam(shell: any GogglesShell, state: CoexistState) -> Bool? {
        guard state.live else { return nil }
        let bootID = state.bootID
        let sessionTGD = state.session["tgd"]
        let liveTGD = state.liveTGD
        if let hit: Bool? = cache.with({ c -> Bool?? in
            if c.asked && c.bootID == bootID && c.sessionTGD == sessionTGD && c.liveTGD == liveTGD {
                return .some(c.ram)
            }
            c = Cache(asked: true, ram: nil, bootID: bootID, sessionTGD: sessionTGD, liveTGD: liveTGD)
            return nil
        }) {
            return hit
        }
        let out = (try? shell.run(Coexist.tgdStatusCommand, timeout: 15)) ?? ""
        let ram = Coexist.statusRam(out)
        cache.with { $0.ram = ram }
        return ram
    }
}

public enum Coexist {
    public static let tgRoot = "/vendor/tinkerglass"
    public static let tgd = tgRoot + "/current/bin/tgd"
    public static let tgData = "/data/tinkerglass"
    public static let marker = "/data/local/tmp/natartos_tg_paused"
    public static let wdScript = "/data/local/tmp/natartos_watchdog.sh"
    public static let bootmodePath = "/sys/devices/platform/soc/soc:bootmode/bootmode"
    public static let earlySeconds = 180.0
    public static let freshSeconds = 6.0
    public static let dueUISeconds = 10.0
    public static let clkTck = 100.0
    public static let tgReturnSession = false
    public static let stopTimeout = 40.0
    public static let uiSettleSeconds = 20.0
    public static let uiBoundSeconds = 60.0
    public static let sdrsSeconds = 10.0
    public static let pollSeconds = 2.0

    public static let tgStateCommand: String = [
        "D=\(tgData); T=\(tgRoot);",
        "if [ -x $T/current/bin/tgd ]; then echo t1=1; else echo t1=0; fi;",
        "if [ -e $T ]; then echo t1dir=1; else echo t1dir=0; fi;",
        "ls $D/state >/dev/null 2>&1; echo state_rc=$?;",
        "for f in armed disabled; do if [ -e $D/state/$f ]; then echo $f=1; else echo $f=0; fi; done;",
        "for f in attempts last_boot last_crash; do echo \"t4.$f=$(head -n 1 $D/state/$f 2>/dev/null)\"; done;",
        "echo \"session=$(head -n 1 $D/run/session 2>/dev/null)\";",
        "for p in $(pidof tgd); do case \"$(cat /proc/$p/cmdline 2>/dev/null)\" in *tgdboot*|*tgd?boot*) echo \"tgd=$p boot\";;",
        "*tgdstart*|*tgd?start*) echo \"tgd=$p start\";; *) echo \"tgd=$p other\";; esac; done;",
        "for p in $(pidof dji_glasses); do m=0; o=0; grep -q /vendor/tinkerglass /proc/$p/maps 2>/dev/null && m=1;",
        "grep -q natartos /proc/$p/maps 2>/dev/null && o=1;",
        "echo \"ui=$p tg=$m ours=$o start=$(cut -d \" \" -f 22 /proc/$p/stat 2>/dev/null)\"; done;",
        "echo \"uptime=$(cut -d \" \" -f 1 /proc/uptime 2>/dev/null)\";",
        "echo \"boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)\";",
        "if [ -r /proc/locks ]; then echo locks_rc=0; while read l; do echo \"lock=$l\"; done < /proc/locks;",
        "else echo locks_rc=1; fi;",
        "echo \"slock_ino=$(stat -c %i $D/run/session.lock 2>/dev/null)\";",
        "echo \"vendor_ino=$(stat -c %i /vendor 2>/dev/null)\";",
        "echo \"svlock_ino=$(stat -c %i $D/data/analog/service.lock 2>/dev/null)\";",
        "echo \"analog_view=$(pidof analog_view)\";",
        "sed \"s/^/t5a./\" $D/run/analog/status 2>/dev/null; echo;",
        "F=$D/data/analog/analog.status; if [ -r $F ]; then echo \"t5b=$(head -n 1 $F)\";",
        "echo \"t5b_age=$(( $(date +%s) - $(stat -c %Y $F) ))\"; fi;",
        "C=$D/data/analog/analog.conf; if [ ! -e $C ]; then echo t5d_rc=absent;",
        "elif sed \"s/^/t5d./\" $C 2>/dev/null; then echo; echo t5d_rc=0; else echo; echo t5d_rc=unread; fi;",
        "echo \"sel=$(getenforce 2>&1)\"; echo \"enf=$(cat /sys/fs/selinux/enforce 2>&1)\";",
        "echo \"p_boot=$(getprop init.svc.tinkerglass_boot)\"; echo \"p_tg=$(getprop init.svc.tinkerglass)\";",
        "echo \"p_ui=$(getprop init.svc.dji_glasses)\"; echo \"p_sdrs=$(getprop init.svc.dji_sdrs_agent)\";",
        "echo \"marker=$(head -n 1 \(marker) 2>/dev/null)\";",
        "for p in $(pidof sh); do [ \"$p\" != \"$$\" ] && case \"$(cat /proc/$p/cmdline 2>/dev/null)\" in",
        "*sh/data/local/tmp/natartos_watchdo[g].s[h]|*sh?/data/local/tmp/natartos_watchdo[g].s[h]) echo wd=$p;;",
        "esac; done; echo wd_check=done;",
        "echo \"wd_sha=$(sha256sum \(wdScript) 2>/dev/null | cut -d \" \" -f 1)\";",
        "echo \"bootmode=$(cat \(bootmodePath) 2>/dev/null)\";",
        "echo tg_check=done",
    ].joined(separator: " ")

    public static let vendorRWCommand =
        "I=$(stat -c %i /vendor 2>/dev/null); "
        + "held() { [ -z \"$I\" ] || [ ! -r /proc/locks ] || grep -Eq \"FLOCK.*:$I( |$)\" /proc/locks; }; "
        + "if held; then echo REFUSED_B10; elif held; then echo REFUSED_B10; "
        + "else mount -o remount,rw /vendor; echo VENDOR_RW_RC=$?; fi"

    public static let tgdStatusCommand = "ulimit -c 0; \(tgd) status"

    public static let uiAfterCommand: String = [
        "for p in $(pidof dji_glasses); do m=0; o=0; grep -q /vendor/tinkerglass /proc/$p/maps 2>/dev/null && m=1;",
        "grep -q natartos /proc/$p/maps 2>/dev/null && o=1;",
        "echo \"ui=$p tg=$m ours=$o start=$(cut -d \" \" -f 22 /proc/$p/stat 2>/dev/null)\"; done;",
        "echo \"uptime=$(cut -d \" \" -f 1 /proc/uptime 2>/dev/null)\";",
        "echo \"p_sdrs=$(getprop init.svc.dji_sdrs_agent)\"; echo ui_check=done",
    ].joined(separator: " ")

    private static let o4 = "Choose O4 in the goggles' menu, then start the PC screen again. Nothing was changed on the goggles."
    private static let same = "Nothing was changed on the goggles."

    public static let texts: [String: String] = [
        "B0": "Analog FPV (Permanent) runs on these goggles, and this version cannot pause it. " + same,
        "B1": "Analog FPV is showing its picture now. " + o4,
        "B1_on": "Analog FPV is on (searching or waiting for a channel). " + o4,
        "B1_o4": "Analog FPV is chosen in the goggles' menu. " + o4,
        "B2": "The goggles are still starting Analog FPV. Wait one minute, then start again. " + same,
        "B2b": "The goggles are still starting. Wait up to three minutes, then start again. " + same,
        "B3": "Analog FPV is installed, but this program cannot tell its state. Open the Analog FPV panel (Status, Boot "
            + "off or Remove), or switch the goggles off and on, then start again. " + same,
        "B4": "Analog FPV did not pause when asked, so the PC screen did not start. Switch the goggles off and on.",
        "B6a": "The Analog FPV panel or its command line is working on the goggles. Start again when it has finished. " + same,
        "B6g": "Another Shramko Goggles Link window or command is working on the goggles. Start again when it has finished. " + same,
        "B6": "Another program is working on the goggles (the Analog FPV panel or Shramko Goggles Link). Start again "
            + "when it has finished. " + same,
        "B6n": "Analog FPV is installed, and this program cannot check it from here, so the PC screen did not start. " + same,
        "B6n_u": "Analog FPV is installed, and this program cannot check it from here, so the receiver files were not removed. " + same,
        "B7": "Analog FPV was started from a computer (Temporary). End it in the Analog FPV panel first. Nothing was changed.",
        "B7b": "Analog FPV was started from a computer. Switch the goggles off and on, then start again. " + same,
        "B8": "A run of another version of this program is still ending on the goggles. Wait two minutes, then start again.",
        "B10": "Analog FPV is being installed, updated or started on the goggles. Wait one minute, then start again. " + same,
        "E2": "SELinux stays permissive until you switch the goggles off and on: Analog FPV is installed, and this "
            + "program does not switch SELinux back while it is.",
        "LOG_BOOT": "SELinux was already permissive: tinkerglass' boot start switched it at power-on. This run writes nothing to it.",
        "LOG_MARKER": "SELinux was already permissive: permissive since this program paused Analog FPV earlier in this "
            + "power-on. This run writes nothing to it.",
        "P1": "These goggles have Analog FPV (Permanent). The PC screen pauses it: ANALOG leaves the goggles' menu until "
            + "you switch the goggles off and on. Continue?",
        "P1_no": "Analog FPV was left running, so the PC screen did not start. " + same,
        "P1_win": "These goggles have Analog FPV (Permanent). The window cannot pause it yet, so the PC screen did not "
            + "start. To pause it until the next power-on, run Shramko Goggles Link with --cli --pause-analog. " + same,
        "B11": "These goggles were switched on by charging, not with the power button, so the PC screen did not start. "
            + "Switch them off, then on with the power button, and start again. " + same,
        "B11_u": "These goggles were switched on by charging, not with the power button, so the receiver files were not "
            + "removed. Switch them off, then on with the power button, and start again. " + same,
        "B6t": "This program could not create its lock in the PC's temporary folder (TMP or TEMP), so it did not start. "
            + "Check that the folder exists and can be written, then start again. " + same,
        "B5": "These goggles have Analog FPV (Permanent). Add --pause-analog to pause it until the next power-on.",
        "B9": "The goggles' own screen did not come back after Analog FPV paused, so the PC screen did not start. Switch "
            + "the goggles off and on.",
        "E1": "The PC screen has ended. Switch the goggles off and on to get ANALOG back. SELinux stays permissive until "
            + "then, as Analog FPV set it.",
        "R1": "The goggles' own O4 radio did not come back after Analog FPV paused. Switch the goggles off and on before you fly.",
    ]

    public static let refusalCodes: [String] = [
        "B0", "B1", "B1_on", "B1_o4", "B2", "B2b", "B3", "B4", "B5", "B6", "B6a", "B6g", "B6n",
        "B7", "B7b", "B8", "B9", "B10", "B11", "B6t", "P1_no", "P1_win",
    ]

    public static func refusal(_ code: String, paused: Bool = false, changed: Bool = false) -> CoexistRefusal {
        let base = CoexistRefusal(code: code)
        if paused {
            let stripped = base.text.replacing(/\s*Nothing was changed(?: on the goggles)?\./, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return CoexistRefusal(code: code, text: (stripped + " " + texts["E1"]!).trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if changed {
            let stripped = base.text.replacing(/\s*Nothing was changed(?: on the goggles)?\./, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return CoexistRefusal(code: code, text: stripped)
        }
        return base
    }

    // MARK: - T1-T10 parsing

    private static func kvPairs(in text: String) -> [(String, String)] {
        text.matches(of: /(\w+)=(\S*)/).map { (String($0.1), String($0.2)) }
    }

    private static func kvDict(in text: String) -> [String: String] {
        var out: [String: String] = [:]
        for (k, v) in kvPairs(in: text) { out[k] = v }
        return out
    }

    private static func parseSELinux(word: String?, enf: String?) -> String? {
        let w: String? = switch (word ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "enforcing": "enforcing"
        case "permissive": "permissive"
        default: nil
        }
        let e: String? = switch (enf ?? "").trimmingCharacters(in: .whitespacesAndNewlines) {
        case "1": "enforcing"
        case "0": "permissive"
        default: nil
        }
        guard let w, let e, w == e else { return nil }
        return w
    }

    public static func parseTGState(_ text: String) -> CoexistState {
        var kv: [String: String] = [:]
        var lists: [String: [String]] = ["tgd": [], "ui": [], "lock": [], "wd": [], "t5a": [], "t5d": []]
        for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = line.firstIndex(of: "=") else { continue }
            let k = String(line[..<eq])
            let v = String(line[line.index(after: eq)...])
            if k.hasPrefix("t5a.") || k.hasPrefix("t5d.") {
                lists[String(k.prefix(3)), default: []].append(String(line.dropFirst(4)))
            } else if lists[k] != nil {
                lists[k, default: []].append(v.trimmingCharacters(in: .whitespacesAndNewlines))
            } else if kv[k] == nil {
                kv[k] = v.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let complete = kv["tg_check"] == "done"
        let installed: Bool? = switch (kv["t1"], kv["t1dir"]) {
        case ("1", _): true
        case ("0", "0"): false
        default: nil
        }
        let armed = kv["armed"] == "1"
        let disabled = kv["disabled"] == "1"
        let t4 = [
            "attempts": kv["t4.attempts"] ?? "",
            "last_boot": kv["t4.last_boot"] ?? "",
            "last_crash": kv["t4.last_crash"] ?? "",
        ]
        let uptime = kv["uptime"].flatMap(Double.init)
        let bootID = kv["boot_id"].flatMap { $0.isEmpty ? nil : $0 }
        let sel = parseSELinux(word: kv["sel"], enf: kv["enf"])
        let props = [
            "p_boot": kv["p_boot"] ?? "",
            "p_tg": kv["p_tg"] ?? "",
            "p_ui": kv["p_ui"] ?? "",
            "p_sdrs": kv["p_sdrs"] ?? "",
        ]
        let markerVal = kv["marker"] ?? ""
        let bootmode = kv["bootmode"].flatMap { $0.isEmpty ? nil : $0 }

        var locks: Set<Int64> = []
        for ln in lists["lock"] ?? [] {
            if let m = (ln + " ").firstMatch(of: /\bFLOCK\b.*?\s[0-9a-fA-F]+:[0-9a-fA-F]+:(\d+)\s/),
               let ino = Int64(m.1) {
                locks.insert(ino)
            }
        }
        let locksReadable = kv["locks_rc"] == "0"
        let slockIno = kv["slock_ino"].flatMap(Int64.init)
        let vendorIno = kv["vendor_ino"].flatMap(Int64.init)
        let svlockIno = kv["svlock_ino"].flatMap(Int64.init)
        let analogView = (kv["analog_view"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        let wd = (lists["wd"] ?? []).filter { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
        let wdCheck = kv["wd_check"] == "done"
        let wdSHA = kv["wd_sha"].flatMap { $0.isEmpty ? nil : $0 }

        var uis: [CoexistUIProcess] = []
        for entry in lists["ui"] ?? [] {
            let parts = entry.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            let pid = String(parts[0])
            let rest = parts.count > 1 ? String(parts[1]) : ""
            let f = kvDict(in: rest)
            uis.append(CoexistUIProcess(
                pid: pid,
                isTinkerglass: f["tg"] == "1",
                isOurs: f["ours"] == "1",
                startTicks: f["start"].flatMap(Int64.init)
            ))
        }

        let liveTGD: [String] = (lists["tgd"] ?? []).compactMap { entry in
            let parts = entry.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            let mode = parts.count > 1 ? String(parts[1]) : ""
            return (mode == "boot" || mode == "start") ? String(parts[0]) : nil
        }
        let live = !liveTGD.isEmpty || (slockIno.map(locks.contains) ?? false)
        let sessionLine = kv["session"] ?? ""
        let session = kvDict(in: sessionLine)
        let ui = uis.first { $0.pid == session["ui"] }
        let sessionOK = live
            && (session["tgd"].map(liveTGD.contains) ?? false)
            && (ui?.isTinkerglass == true)
            && (session["mode"] == "boot" || session["mode"] == "start")
        let stale = !sessionLine.isEmpty && !live
        let uiAge: Double? = if let ui, let start = ui.startTicks, let uptime {
            uptime - Double(start) / clkTck
        } else {
            nil
        }

        var t5aRaw: [String: String] = [:]
        for line in lists["t5a"] ?? [] {
            for (k, v) in kvPairs(in: line) { t5aRaw[k] = v }
        }
        let t5a: [String: String]? = if let ui, t5aRaw["pid"] == ui.pid,
                                        t5aRaw["start"].flatMap(Int64.init) == ui.startTicks {
            t5aRaw
        } else {
            nil
        }
        let t5bState = kv["t5b"].flatMap { $0.isEmpty ? nil : kvDict(in: $0)["state"] }
        let t5bAge = kv["t5b_age"].flatMap(Double.init)

        var t5d: [String: String] = [:]
        for line in lists["t5d"] ?? [] {
            for (k, v) in kvPairs(in: line) { t5d[k] = v }
        }
        let t5dRC = kv["t5d_rc"]
        let t5c = !analogView.isEmpty || (svlockIno.map(locks.contains) ?? false)

        var doubt: [String] = []
        let checks: [(String, Bool)] = [
            ("complete", !complete),
            ("uptime", uptime == nil),
            ("boot_id", bootID == nil),
            ("selinux", sel == nil),
            ("locks", !locksReadable),
            ("state", kv["state_rc"] != "0"),
            ("watchdog", !wdCheck),
            ("analog_conf", t5dRC != "0" && t5dRC != "absent"),
        ]
        for (name, bad) in checks where bad { doubt.append(name) }

        return CoexistState(
            complete: complete, doubt: doubt, installed: installed, armed: armed, disabled: disabled,
            t4: t4, uptime: uptime, bootID: bootID, sel: sel, props: props, marker: markerVal,
            bootmode: bootmode, locks: locks, locksReadable: locksReadable, slockIno: slockIno,
            vendorIno: vendorIno, svlockIno: svlockIno, analogView: analogView, wd: wd, wdCheck: wdCheck,
            wdSHA: wdSHA, uis: uis, liveTGD: liveTGD, live: live, sessionLine: sessionLine, session: session,
            sessionOK: sessionOK, stale: stale, uiAge: uiAge, t5a: t5a, t5bState: t5bState, t5bAge: t5bAge,
            t5d: t5d, t5dRC: t5dRC, t5c: t5c
        )
    }

    public static func analogState(_ st: CoexistState) -> CoexistAnalogState {
        if st.t5c {
            let fresh = st.t5bState == "viewing" && (st.t5bAge.map { -1 <= $0 && $0 <= freshSeconds } ?? false)
            return fresh ? .live : .on
        }
        func on(_ k: String) -> Bool {
            let v = st.t5d[k] ?? ""
            return (v.isEmpty ? "0" : v) != "0"
        }
        if on("mode") && on("locked") && on("freq"), let age = st.uiAge, age < dueUISeconds {
            return .due
        }
        if st.t5d["mode"] == "1" { return .chosen }
        return .off
    }

    /// Parses field `ram` from `tgd status` output: JSON object (preferred) or key=value fallback.
    public static func statusRam(_ out: String) -> Bool? {
        if out.contains("{") {
            var candidates: [String] = []
            if let i = out.firstIndex(of: "{"), let j = out.lastIndex(of: "}"), i < j {
                candidates.append(String(out[i...j]))
            }
            for raw in out.split(whereSeparator: \.isNewline).reversed() {
                let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if s.hasPrefix("{") { candidates.append(s) }
            }
            var parsed: [String: JSONValue]?
            for c in candidates {
                if let obj = try? StrictJSON.parse(c, asciiOnly: false).objectValue {
                    parsed = obj
                    break
                }
            }
            guard let obj = parsed, obj["ok"]?.boolValue != false else { return nil }
            return obj["ram"]?.boolValue
        }
        guard let m = out.firstMatch(of: /\bram\s*[=:]\s*(true|false|yes|no|1|0)\b/.ignoresCase()) else { return nil }
        let word = m.1.lowercased()
        return word == "true" || word == "yes" || word == "1"
    }

    /// The T1 decision order: returns `"today"`, `"today_e"`, `"owner_tg"`, `"C"`, or a refusal code.
    public static func decide(_ st: CoexistState, wdSHA: String?, ram: (() -> Bool?)? = nil) -> String {
        guard let installed = st.installed else { return "B3" }
        if !installed { return "today" }
        if !st.wd.isEmpty && (st.wdSHA == nil || wdSHA == nil || wdSHA?.isEmpty == true || st.wdSHA != wdSHA) {
            return "B8"
        }
        if (st.uptime.map { $0 < earlySeconds } ?? false) || (st.props["p_boot"] == "running" && !st.sessionOK) {
            return "B2b"
        }
        if !st.doubt.isEmpty { return "B3" }

        let enforcing = st.sel == "enforcing"
        let ses = st.sessionOK ? st.session : nil
        var asked = false
        var cachedRam: Bool?
        func ramNow() -> Bool? {
            if !asked {
                asked = true
                cachedRam = ram?()
            }
            return cachedRam
        }

        let markerFirst = st.marker.split(whereSeparator: \.isWhitespace).first.map(String.init)
        if !st.marker.isEmpty, markerFirst == st.bootID {
            if st.live {
                guard let ses else { return "B3" }
                if ses["mode"] == "boot" { return "B4" }
                guard let r = ramNow() else { return "B3" }
                return r ? "B7" : "B7b"
            }
            return enforcing ? "B3" : "owner_tg"
        }
        if st.live {
            guard let ses else { return "B3" }
            guard let r = ramNow() else { return "B3" }
            if r { return "B7" }
            if ses["mode"] == "start" { return "B7b" }
            if enforcing || !st.armed || st.disabled { return "B3" }
            switch analogState(st) {
            case .live: return "B1"
            case .on: return "B1_on"
            case .chosen: return "B1_o4"
            case .due: return "B2"
            case .off:
                return ses["healthy"] == "1" ? "C" : "B2"
            }
        }
        if st.props["p_tg"] == "running" || (st.props["p_ui"] == "stopped" && !st.uis.contains(where: \.isOurs)) {
            return "B3"
        }
        return enforcing ? "today_e" : "B3"
    }

    public static func tgUIDoubt(_ st: CoexistState, oursSeen: Bool = false) -> String {
        if st.installed == false { return "" }
        let required: Set<String> = ["complete", "locks", "state", "boot_id"]
        if st.installed == nil || st.doubt.contains(where: required.contains) {
            return "Analog FPV (tinkerglass) could not be read in full"
        }
        if st.props["p_tg"] == "running" || st.props["p_boot"] == "running" {
            return "a tinkerglass service runs"
        }
        if st.live {
            return "a tinkerglass session holds its lock"
        }
        if !st.sessionLine.isEmpty && st.slockIno == nil {
            return "tinkerglass' session lock could not be checked"
        }
        let markerFirst = st.marker.split(whereSeparator: \.isWhitespace).first.map(String.init)
        let oursMarker = st.bootID != nil && markerFirst == st.bootID
        if !(oursSeen || oursMarker) {
            return "the goggles' own screen program was stopped by something this PC cannot see"
        }
        return ""
    }

    public static func vendorRWRefused(_ out: String) -> Bool {
        out.contains("REFUSED_B10")
    }

    // MARK: - Stage C2 Handover

    public static func tgStopCommand(
        session: [String: String],
        bootID: String,
        data: String = tgData,
        tgd: String = tgd,
        marker: String = marker,
        proc: String = "/proc"
    ) -> String? {
        let p = session["tgd"] ?? ""
        let q = session["ui"] ?? ""
        guard !p.isEmpty, p.allSatisfy(\.isNumber),
              !q.isEmpty, q.allSatisfy(\.isNumber),
              bootID.wholeMatch(of: /[0-9A-Za-z-]+/) != nil else { return nil }
        return [
            "echo S_BEGIN; D=\(data); R=; r() { [ -n \"$R\" ] || R=$1; };",
            "case \"$(head -n 1 \(marker) 2>/dev/null)\" in \"\(bootID) \"*) r B4;; esac;",
            "S=$(head -n 1 $D/run/session 2>/dev/null);",
            "case \" $S \" in *\" tgd=\(p) \"*) ;; *) r B3;; esac;",
            "case \" $S \" in *\" ui=\(q) \"*) ;; *) r B3;; esac;",
            "case \" $S \" in *\" mode=boot \"*) ;; *) r B3;; esac;",
            "case \"$(cat \(proc)/\(p)/cmdline 2>/dev/null)\" in *tgdboot*|*tgd?boot*) ;; *) r B3;; esac;",
            "grep -q /vendor/tinkerglass \(proc)/\(q)/maps 2>/dev/null || r B3;",
            "[ \"$(cat \(proc)/sys/kernel/random/boot_id 2>/dev/null)\" = \"\(bootID)\" ] || r B3;",
            "[ -r \(proc)/locks ] || r B3;",
            "I=$(stat -c %i $D/data/analog/service.lock 2>/dev/null); A=$(pidof analog_view 2>/dev/null);",
            "if [ -n \"$A\" ] || { [ -n \"$I\" ] && grep -Eq \"FLOCK.*:$I( |$)\" \(proc)/locks; }; then",
            "case \"$(head -n 1 $D/data/analog/analog.status 2>/dev/null)\" in *state=viewing*) r B1;; *) r B1_on;; esac;",
            "fi;",
            "C=$D/data/analog/analog.conf; if [ -e $C ]; then M=$(sed -n \"s/^mode=//p\" $C 2>/dev/null) || r B3;",
            "M=$(echo \"$M\" | head -n 1); [ \"${M:-0}\" = 0 ] || r B1_o4; fi;",
            "case \" $S \" in *\" healthy=1 \"*) ;; *) r B2;; esac;",
            "if [ -n \"$R\" ]; then echo REFUSED_$R;",
            "elif echo \"\(bootID) $S\" > \(marker); then ( ulimit -c 0; \(tgd) stop ); echo \"S_END rc=$?\";",
            "else echo REFUSED_B3; fi",
        ].joined(separator: " ")
    }

    public static func tgStopCommand(_ st: CoexistState) -> String? {
        tgStopCommand(session: st.session, bootID: st.bootID ?? "")
    }

    /// Stage C2 steps 1-4: pauses Permanent Analog FPV via `tgd stop`.
    @discardableResult
    public static func handover(
        shell: any GogglesShell,
        state st: CoexistState,
        log: (String) -> Void = { _ in },
        ask: ((String) -> Bool)? = nil,
        askHasNoDialog: Bool = false,
        session: inout CoexistSessionFlags,
        onPause: ((Bool) -> Void)? = nil
    ) throws -> Int? {
        func setPaused(_ flag: Bool) {
            session.tgPaused = flag
            onPause?(flag)
        }
        setPaused(false)
        guard let ask else { throw CoexistRefusal(code: "B5") }
        if !ask(texts["P1"]!) {
            throw CoexistRefusal(code: askHasNoDialog ? "P1_win" : "P1_no")
        }
        guard let cmd = tgStopCommand(st) else { throw CoexistRefusal(code: "B3") }
        setPaused(true)
        log("Pausing Analog FPV (tgd stop) ...")
        var out = ""
        var hadError = false
        do {
            out = try shell.run(cmd, timeout: stopTimeout)
        } catch {
            hadError = true
        }
        let lines = out.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let begun = lines.contains { $0.wholeMatch(of: /S_BEGIN\s*/) != nil }
        if begun, let refLine = lines.first(where: { $0.hasPrefix("REFUSED_") }),
           let m = refLine.firstMatch(of: /^REFUSED_(\w+)/) {
            setPaused(false)
            let code = String(m.1)
            throw CoexistRefusal(code: texts[code] != nil ? code : "B3")
        }
        let endRC: Int? = lines.compactMap { ln -> Int? in
            ln.firstMatch(of: /^S_END rc=(\d+)/).flatMap { Int($0.1) }
        }.first
        if begun, endRC == 0 {
            log("Analog FPV paused (tgd stop rc=0).")
            return 0
        }
        if !begun && !hadError {
            throw CoexistLost("the goggles went away before Analog FPV was paused (no S_BEGIN)")
        }
        log("tgd stop: \(hadError ? "timeout or adb error" : "rc=" + (endRC.map(String.init) ?? "none")); re-reading the session.")
        let st2: CoexistState?
        if let raw2 = try? shell.run(tgStateCommand, timeout: 30) {
            st2 = parseTGState(raw2)
        } else {
            st2 = nil
        }
        guard let st2, st2.complete else {
            throw CoexistLost("the goggles went away while Analog FPV was pausing")
        }
        let markerFirst = st2.marker.split(whereSeparator: \.isWhitespace).first.map(String.init)
        let mine = !st2.marker.isEmpty && markerFirst == st.bootID && st.bootID == st2.bootID
        if !mine {
            setPaused(false)
            if st2.live {
                throw CoexistLost("the goggles went away before Analog FPV was paused (no marker)")
            }
            throw CoexistRefusal(code: "B3")
        }
        if st2.live {
            throw CoexistRefusal(code: "B4")
        }
        let uiState = st2.props["p_ui"] ?? ""
        log("Analog FPV session ended (dji_glasses: \(uiState.isEmpty ? "unknown" : uiState)).")
        return endRC
    }

    /// Steps 5 and 6 after `tgd stop`: waits for exactly one stock `dji_glasses` >= 20s old (max 60s -> B9)
    /// and checks rule P (`dji_sdrs_agent` running within 10s -> else `radioNotBack`).
    @discardableResult
    public static func afterStop(
        shell: any GogglesShell,
        clock: any SessionClock,
        log: (String) -> Void = { _ in },
        session: inout CoexistSessionFlags
    ) throws -> String {
        let t0 = clock.now
        var radio: Bool?
        var ready: String?
        while true {
            let elapsed = clock.now - t0
            let out = (try? shell.run(uiAfterCommand, timeout: 15)) ?? ""
            ready = nil
            if out.contains("ui_check=done") {
                let st = parseTGState(out)
                if radio == nil && elapsed <= sdrsSeconds && st.props["p_sdrs"] == "running" {
                    radio = true
                }
                if st.uis.count == 1 {
                    let one = st.uis[0]
                    if !one.isTinkerglass && !one.isOurs, let start = one.startTicks, let uptime = st.uptime,
                       uptime - Double(start) / clkTck >= uiSettleSeconds {
                        ready = one.pid
                    }
                }
            }
            if radio == nil && elapsed > sdrsSeconds {
                radio = false
                session.radioNotBack = true
                log("dji_sdrs_agent was not running 10 s after Analog FPV paused (the O4 radio); the PC screen goes on.")
            }
            if let ready, radio != nil {
                log("The goggles' own screen is back (dji_glasses \(ready)).")
                return ready
            }
            if ready == nil && elapsed >= uiBoundSeconds {
                throw CoexistRefusal(code: "B9")
            }
            try clock.sleep(pollSeconds)
        }
    }

    public static func endLines(_ session: CoexistSessionFlags) -> [String] {
        var out: [String] = []
        if session.tgPaused {
            out.append(texts["E1"]!)
        } else if session.tgInstalled && session.selinuxWrote {
            out.append(texts["E2"]!)
        }
        if session.radioNotBack {
            out.append(texts["R1"]!)
        }
        return out
    }
}
