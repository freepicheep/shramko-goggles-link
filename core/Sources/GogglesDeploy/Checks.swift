// The questions asked before anything on the goggles is changed. All read-only.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

extension Receiver {
    static let product = "e3t_zv902"
    /// Free space to keep on /vendor above what is copied.
    static let spareKilobytes = 1024

    private func refuse(_ message: String) -> SetupFailure { SetupFailure(.refused, message) }

    /// Device-safety rule 2: only goggles that say they are Goggles 3. A product name is one word; anything
    /// else (empty, several lines, adb's own error text) is no answer, never a model name.
    @discardableResult
    func checkModel() throws -> String {
        let product = try shell.run("getprop ro.product.device").trimmed
        guard product.wholeMatch(of: /[A-Za-z0-9_.\-]{1,64}/) != nil else {
            let s = state
            throw refuse(s.receiverStarted || s.owesEnforcing ? Texts.noAnswerChanged : Texts.noAnswer)
        }
        guard product == Self.product else {
            throw refuse("these goggles report ro.product.device=\(product), "
                         + "only \(Self.product) (Goggles 3) is supported; nothing was changed")
        }
        return product
    }

    /// Device-safety rule 5: /vendor is only made writable when it is not protected by dm-verity, the
    /// goggles are Goggles 3, and there is room. `needed` 0 skips the question of room.
    func checkVendor(needed: Int) throws {
        guard let mount = VendorMount(in: try shell.run("mount")) else {
            throw refuse("/vendor not found in the mount table; nothing was changed")
        }
        guard !mount.isVerified else {
            throw refuse("/vendor is a verified (dm) device \(mount.device); nothing was changed")
        }
        let product = try checkModel()
        let free = VendorMount.freeKilobytes(in: try shell.run("df -k \(Remote.vendor)"))
        if needed > 0 {
            guard let free else { throw refuse("free space on /vendor not readable; nothing was changed") }
            let wanted = needed + Self.spareKilobytes
            guard free >= wanted else {
                throw refuse("/vendor has \(free) KB free, \(wanted) KB needed; nothing was changed")
            }
        }
        log("      /vendor gate ok: \(mount.device) (\(mount.options)), \(product), free \(free.map(String.init) ?? "None") KB")
    }

    enum Purpose { case install, uninstall }

    /// Analog FPV (tinkerglass) and this receiver must never act on the same goggles. The Windows program can
    /// hand over between the two; this one cannot, so it refuses whenever tinkerglass is, or may be, there.
    func checkNoAnalog(for purpose: Purpose) throws {
        let answer = try shell.run(AnalogState.command, timeout: 30)
        let analog = AnalogState(answer)
        guard answer.contains("t1=") else { throw SetupFailure(.failed, Texts.analogNoAnswer) }
        func refuse(_ reason: UntouchedReason, _ install: String, _ uninstall: String) -> SetupFailure {
            update { $0.refusedUntouched = reason }
            return SetupFailure(.tinkerglass, purpose == .install ? install : uninstall)
        }
        if let mode = analog.bootMode, mode != "0" {
            log("      boot mode \(mode): not a normal power-on (switched on by charging); nothing is written")
            throw refuse(.chargerBoot, Texts.chargerBoot, Texts.chargerBootUninstall)
        }
        guard analog.isInstalled == false else {       // "cannot tell" counts as installed
            log("      tinkerglass found; this run holds no analog lock: B6n")
            throw refuse(.analog, Texts.analogInstalled, Texts.analogInstalledUninstall)
        }
        guard purpose == .install else { return }
        let runs = analog.stillRuns
        if runs ?? options.analogWasSeen() {
            log("      Analog FPV (tinkerglass) is removed but "
                + (runs == true ? "still runs from this power-on" : "the check of its processes could not be read")
                + ": nothing is written")
            throw refuse(.analog, Texts.analogInMemory, Texts.analogInMemory)
        }
    }
}

/// The line of `mount` about /vendor.
struct VendorMount: Equatable {
    let device: String
    let options: String

    var isVerified: Bool { ["/dev/block/dm-", "/dev/block/mapper/", "/dev/dm-"].contains(where: device.hasPrefix) }
    var isReadOnly: Bool { options.split(separator: ",").contains("ro") }

    /// Reads both `DEV on /vendor type FS (OPTS)` and the /proc/mounts form `DEV /vendor FS OPTS 0 0`.
    init?(in answer: String) {
        for line in answer.lines {
            let w = line.words
            if w.count >= 6, w[1] == "on", w[2] == Remote.vendor {
                (device, options) = (w[0], w[5].trimmingCharacters(in: CharacterSet(charactersIn: "()")))
                return
            }
            if w.count >= 4, w[1] == Remote.vendor {
                (device, options) = (w[0], w[3])
                return
            }
        }
        return nil
    }

    /// Available KB from `df -k /vendor`: two columns before the last /vendor.
    static func freeKilobytes(in answer: String) -> Int? {
        let w = answer.words
        guard let at = w.lastIndex(of: Remote.vendor), at >= 2 else { return nil }
        return Int(w[at - 2])
    }
}

/// What the goggles say about tinkerglass, in one read-only answer (orchestrator/tg_coexist.py TG_STATE).
struct AnalogState {
    /// Nil when the answer does not say.
    let isInstalled: Bool?
    let bootMode: String?
    /// Something of it still runs although its files are gone. Nil when that part could not be read.
    let stillRuns: Bool?

    init(_ answer: String) {
        var first: [String: String] = [:]
        var all: [String: [String]] = [:]
        for line in answer.lines.map(\.trimmed) {
            guard let sign = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<sign]), value = String(line[line.index(after: sign)...]).trimmed
            all[key, default: []].append(value)
            first[key] = first[key] ?? value
        }
        isInstalled = switch (first["t1"], first["t1dir"]) {
        case ("1", _): true
        case ("0", "0"): false
        default: nil
        }
        bootMode = first["bootmode"].flatMap { $0.isEmpty ? nil : $0 }

        let readsLocks = all["locks_rc", default: []].allSatisfy { $0 == "0" }
        guard first["tg_check"] == "done", readsLocks else {
            stillRuns = nil
            return
        }
        let held = Set(all["lock", default: []].compactMap { lock in
            (lock + " ").firstMatch(of: /\bFLOCK\b.*?\s[0-9a-fA-F]+:[0-9a-fA-F]+:(\d+)\s/)?.1
        }.map(String.init))
        func holds(_ key: String) -> Bool { first[key].map(held.contains) ?? false }
        let active: Set = ["running", "stopping", "restarting"]
        stillRuns = all["tgd", default: []].contains { $0.first?.isNumber ?? false }
            || holds("slock_ino") || holds("svlock_ino")
            || !(first["analog_view"] ?? "").isEmpty
            || all["ui", default: []].contains { $0.words.contains("tg=1") }
            || ["p_boot", "p_tg"].contains { active.contains(first[$0] ?? "") }
    }
}

extension AnalogState {
    /// One read-only shell command; every line of its answer is key=value, the last one tg_check=done.
    static let command = #"""
        D=/data/tinkerglass; T=/vendor/tinkerglass; if [ -x $T/current/bin/tgd ]; then echo t1=1; else echo t1=0; fi; \#
        if [ -e $T ]; then echo t1dir=1; else echo t1dir=0; fi; ls $D/state >/dev/null 2>&1; echo state_rc=$?; \#
        for f in armed disabled; do if [ -e $D/state/$f ]; then echo $f=1; else echo $f=0; fi; done; \#
        for f in attempts last_boot last_crash; do echo "t4.$f=$(head -n 1 $D/state/$f 2>/dev/null)"; done; \#
        echo "session=$(head -n 1 $D/run/session 2>/dev/null)"; for p in $(pidof tgd); \#
        do case "$(cat /proc/$p/cmdline 2>/dev/null)" in *tgdboot*|*tgd?boot*) echo "tgd=$p boot";; \#
        *tgdstart*|*tgd?start*) echo "tgd=$p start";; *) echo "tgd=$p other";; esac; done; \#
        for p in $(pidof dji_glasses); do m=0; o=0; grep -q /vendor/tinkerglass /proc/$p/maps 2>/dev/null && m=1; \#
        grep -q natartos /proc/$p/maps 2>/dev/null && o=1; \#
        echo "ui=$p tg=$m ours=$o start=$(cut -d " " -f 22 /proc/$p/stat 2>/dev/null)"; done; \#
        echo "uptime=$(cut -d " " -f 1 /proc/uptime 2>/dev/null)"; \#
        echo "boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"; if [ -r /proc/locks ]; \#
        then echo locks_rc=0; while read l; do echo "lock=$l"; done < /proc/locks; else echo locks_rc=1; fi; \#
        echo "slock_ino=$(stat -c %i $D/run/session.lock 2>/dev/null)"; \#
        echo "vendor_ino=$(stat -c %i /vendor 2>/dev/null)"; \#
        echo "svlock_ino=$(stat -c %i $D/data/analog/service.lock 2>/dev/null)"; \#
        echo "analog_view=$(pidof analog_view)"; sed "s/^/t5a./" $D/run/analog/status 2>/dev/null; echo; \#
        F=$D/data/analog/analog.status; if [ -r $F ]; then echo "t5b=$(head -n 1 $F)"; \#
        echo "t5b_age=$(( $(date +%s) - $(stat -c %Y $F) ))"; fi; C=$D/data/analog/analog.conf; if [ ! -e $C ]; \#
        then echo t5d_rc=absent; elif sed "s/^/t5d./" $C 2>/dev/null; then echo; echo t5d_rc=0; else echo; \#
        echo t5d_rc=unread; fi; echo "sel=$(getenforce 2>&1)"; echo "enf=$(cat /sys/fs/selinux/enforce 2>&1)"; \#
        echo "p_boot=$(getprop init.svc.tinkerglass_boot)"; echo "p_tg=$(getprop init.svc.tinkerglass)"; \#
        echo "p_ui=$(getprop init.svc.dji_glasses)"; echo "p_sdrs=$(getprop init.svc.dji_sdrs_agent)"; \#
        echo "marker=$(head -n 1 /data/local/tmp/natartos_tg_paused 2>/dev/null)"; for p in $(pidof sh); \#
        do [ "$p" != "$$" ] && case "$(cat /proc/$p/cmdline 2>/dev/null)" in *sh/data/local/tmp/natartos_watchdo[g].s[h]|*sh?/data/local/tmp/natartos_watchdo[g].s[h]) echo wd=$p;; \#
        esac; done; echo wd_check=done; \#
        echo "wd_sha=$(sha256sum /data/local/tmp/natartos_watchdog.sh 2>/dev/null | cut -d " " -f 1)"; \#
        echo "bootmode=$(cat /sys/devices/platform/soc/soc:bootmode/bootmode 2>/dev/null)"; echo tg_check=done
        """#
}
