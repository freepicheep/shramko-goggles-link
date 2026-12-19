// /data/local/tmp on the goggles: some units close it to the root shell while SELinux is enforcing.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

enum TemporaryFolder {
    private static let path = Remote.temporary
    static let list = "ls -ld \(path) 2>&1"
    /// What this session needs is a write, and a listing can pass where writes do not (live, 04.12): so a probe
    /// file of our own is created, renamed and removed.
    static let probe = "\(list); f=\(path)/.ggl_probe_$$; if touch $f 2>/dev/null && mv -f $f $f.m 2>/dev/null && "
        + "rm -f $f.m 2>/dev/null; then echo tmp_write=ok; else rm -f $f $f.m 2>/dev/null; "
        + "echo tmp_write=refused; fi; \(SELinux.query)"
    static let readMode = "rm -f \(path)/.ggl_probe_* 2>/dev/null; \(list)"

    struct Probe {
        let isClosed: Bool
        let mode: String?

        init(_ answer: String) {
            mode = TemporaryFolder.mode(in: answer)
            // Permissive already: the write passed for that reason alone.
            let isPermissive = answer.lines.contains { ["Permissive", "0"].contains($0.trimmed) }
            let isDenied = answer.contains(/\/data\/local\/tmp'?: Permission denied/)
            isClosed = isPermissive || answer.contains("tmp_write=refused") || (mode == nil && isDenied)
        }
    }

    /// The octal mode from a line of `ls -ld`, like "771".
    static func mode(in answer: String) -> String? {
        for line in answer.lines {
            guard let match = line.trimmed.wholeMatch(of: /d([r\-][w\-][xsS\-][r\-][w\-][xsS\-][r\-][w\-][xtT\-])\S*\s.*\s\/data\/local\/tmp\/?/)
            else { continue }
            var bits = 0, special = 0
            for (i, letter) in match.1.enumerated() {
                if !"-ST".contains(letter) { bits |= [4, 2, 1][i % 3] << (3 * (2 - i / 3)) }
                if "sS".contains(letter) { special |= i == 2 ? 4 : 2 }
                if "tT".contains(letter) { special |= 1 }
            }
            let digits = String(bits, radix: 8)
            return (special > 0 ? "\(special)" : "") + String(repeating: "0", count: 3 - digits.count) + digits
        }
        return nil
    }

    /// The goggles refused a file; a "Permission denied" about the file on this computer is not that.
    static func isRefusal(_ message: String) -> Bool {
        message.contains(/\/data\/local\/tmp\/[^\s'"]*'?: Permission denied|\bremote [\w' ]+: Permission denied/)
    }
}

extension Receiver {
    /// Copies one file unless the goggles have it already: to a temporary name, checked there, then moved
    /// into place (device-safety rule 6).
    func pushVerified(_ file: ReceiverFiles.File, from verified: ReceiverFiles.Verified) throws {
        func remoteHash(_ path: String) throws(Interrupted) -> String {
            try shell.run("sha256sum \(path) 2>/dev/null").words.first?.lowercased() ?? ""
        }
        let wanted = verified.hash(file)
        if try remoteHash(file.remote) == wanted {
            log("      \(file.rawValue): already on the goggles, unchanged")
            return
        }
        let temporary = file.remote + ".tmp"
        do {
            try shell.push(verified.url(file), to: temporary)
        } catch .interrupted {
            throw Interrupted()
        } catch .failed(let why) {
            throw SetupFailure(.failed, why)
        }
        let found = try remoteHash(temporary)
        guard found == wanted else {
            _ = try shell.run("rm -f \(temporary)")
            throw SetupFailure(.failed, "\(file.rawValue) arrived damaged on the goggles (sha256 "
                               + "\(found.isEmpty ? "not readable" : found)); the old file was left in place")
        }
        _ = try shell.run("mv -f \(temporary) \(file.remote)")
    }

    /// Gives /data/local/tmp its own mode back, when the installation changed it.
    func restoreFolderMode() throws(Interrupted) {
        guard let mode = state.folderModeOwed else { return }
        let answer = try shell.run("chmod \(mode) \(Remote.temporary) 2>/dev/null; \(TemporaryFolder.list)", timeout: 10)
        let now = TemporaryFolder.mode(in: answer)
        if now == mode {
            update { $0.folderModeOwed = nil }
            log("      \(Remote.temporary) has its own mode \(mode) again")
        } else {
            log("      \(Remote.temporary): its mode \(mode) could not be confirmed (read: \(now ?? "nothing")); the watchdog sets "
                + "it back at its stop")
        }
    }

    // MARK: - When the goggles refuse the first file

    private static let refusalQuestions = [
        "id", "cat /proc/self/attr/current", "cat /proc/self/status", "ls -ldZ / /data /data/local /data/local/tmp",
        "ls -lZ /data/local", "getenforce", "cat /sys/fs/selinux/enforce", "getprop ro.build.fingerprint",
        "getprop ro.vendor.build.fingerprint", "getprop ro.build.type", "getprop ro.debuggable", "getprop ro.secure",
        "getprop ro.adb.secure", "getprop ro.boot.selinux", "getprop service.adb.root", "getprop init.svc.adbd", "mount",
        "cat /proc/uptime",
        "cat /system/etc/selinux/plat_file_contexts /vendor/etc/selinux/vendor_file_contexts "
            + "/vendor/etc/selinux/nonplat_file_contexts /plat_file_contexts /nonplat_file_contexts /file_contexts",
        "pidof adbd",
    ]

    /// Logs a fixed set of read-only facts that say why (issues #71, #79, #85, #87) and returns their short
    /// form. At most 60 s.
    func reportRefusal() throws(Interrupted) -> String {
        log("goggles read-only facts (H8):")
        let start = clock.now
        var answers: [String: String] = [:]
        var questions = Self.refusalQuestions + ["firmware", "selinux_candidates"]
        while !questions.isEmpty {
            let question = questions.removeFirst()
            let left = 60 - (clock.now - start)
            guard left > 0 else {
                log("      read set stopped after 60 s; skipped: " + ([question] + questions).joined(separator: ", "))
                break
            }
            let timeout = min(10, left)
            if question == "firmware" {
                answers[question] = try readFirmware(timeout: timeout) ?? "unknown"
                log("      firmware: \(answers[question]!)")
                continue
            }
            if question == "selinux_candidates" {
                log("      selinux_candidates: \(try searchSELinuxState(timeout: timeout).addresses.count)")
                continue
            }
            let answer = try shell.run(question + " 2>&1", timeout: timeout).replacingOccurrences(of: "\0", with: "")
            answers[question] = answer
            var lines = answer.lines
            if question.contains("file_contexts") { lines = lines.filter { $0.contains("/data/local/tmp") || $0.hasPrefix("cat:") } }
            lines = lines.prefix(40).map { line in
                String(String(line.reversed().drop(while: \.isWhitespace).reversed()).prefix(300))
            }
            if question == "cat /proc/self/status" {
                lines = lines.filter { line in ["Cap", "NoNewPrivs", "Seccomp"].contains(where: line.hasPrefix) }
            }
            if question == "mount" { lines = lines.filter { $0.contains(" /data") } }
            log("      \(question): " + (lines.isEmpty ? "(no answer)" : lines.count == 1 ? lines[0] : ""))
            if lines.count > 1 { lines.forEach { log("        " + $0) } }
            if question == "pidof adbd" {
                let pid = answer.trimmed
                if pid.wholeMatch(of: /[0-9]+/) != nil {
                    questions.insert("cat /proc/\(pid)/attr/current", at: 0)
                } else {
                    log("      adbd domain: skipped (pidof adbd did not give exactly one pid)")
                }
            }
        }
        func first(_ question: String, _ length: Int) -> String {
            answers[question]?.trimmed.lines.first.map { String($0.prefix(length)) } ?? "unknown"
        }
        let canList = (answers["ls -ldZ / /data /data/local /data/local/tmp"] ?? "").lines.contains {
            $0.words.last == "/data/local/tmp" && !$0.hasPrefix("ls:")
        }
        let readsEnforce = ["0", "1"].contains((answers["cat /sys/fs/selinux/enforce"] ?? "").trimmed)
        let summary = "shell context \(first("cat /proc/self/attr/current", 80)); "
            + "/data/local/tmp statable \(canList ? "yes" : "no"); enforce readable \(readsEnforce ? "yes" : "no"); "
            + "fingerprint \(first("getprop ro.build.fingerprint", 120)); firmware \((answers["firmware"] ?? "unknown").prefix(80))"
        log("      summary: " + summary)
        return summary
    }
}
