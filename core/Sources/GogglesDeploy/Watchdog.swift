// The watchdog on the goggles (goggles-mods/dist/natartos_watchdog.sh). It sets the goggles back by itself
// when this computer goes away, and it is the one that does the clean stop: so a cable pulled in the middle
// of a stop still ends in the goggles' own state.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

enum Watchdog {
    private static let base = Remote.temporary + "/natartos_watchdog."
    static let script = base + "sh"
    static let state = base + "state"
    static let restore = base + "restore"
    static let pid = base + "pid"
    static let log = base + "log"
    private static let stop = base + "stop"
    private static let alive = base + "alive"

    static let requestStop = "touch \(stop)"
    /// Only while a watchdog runs, so no file stays behind after the stop.
    static let keepAlive = "[ -f \(pid) ] && touch \(alive)"
    static let readState = "cat \(state) 2>/dev/null"

    /// How long the clean stop waits for it, and how soon a living one reacts to the request.
    static let finishSeconds = 30, reactSeconds = 5

    /// Matches a shell that runs the watchdog. The brackets keep this command from matching itself. Never
    /// `tr` on /proc: toybox tr 0.7.6 spins forever when the process ends in between (live, 2026-12-02).
    private static let isWatchdog = "case \"$(cat /proc/$p/cmdline 2>/dev/null)\" in "
        + "*sh\(Remote.temporary)/natartos_watchdo[g].s[h]|*sh?\(Remote.temporary)/natartos_watchdo[g].s[h])"

    /// Ends every watchdog. One that is in the middle of its own stop gets up to 30 s to finish it. The state
    /// file stays: a "blocked" in it must outlive the session.
    static let end = "W=; for p in $(pidof sh); do [ \"$p\" != \"$$\" ] && \(isWatchdog) W=\"$W $p\";; esac; done; "
        + "if [ -n \"$W\" ]; then i=0; while [ $i -lt 30 ] && [ \"$(cat \(state) 2>/dev/null)\" = acting ]; "
        + "do a=; for w in $W; do kill -0 $w 2>/dev/null && a=1; done; [ -n \"$a\" ] || break; "
        + "sleep 1; i=$((i+1)); done; kill -9 $W 2>/dev/null; fi; "
        + "rm -f \(pid) \(stop) \(restore) \(alive); echo watchdog_stopped"

    static let find = "for p in $(pidof sh); do [ \"$p\" != \"$$\" ] && \(isWatchdog) echo wd=$p;; esac; done; "
        + "echo wd_check=done"

    static func start(environment: String) -> String {
        "rm -f \(stop) \(state) \(alive); \(environment)setsid sh \(script) </dev/null >/dev/null 2>&1 &"
    }

    static let readGroup = "p=$(cat \(pid) 2>/dev/null); case \"$p\" in \"\"|*[!0-9]*) echo cg_nopid;; "
        + "*) cat /proc/$p/cgroup 2>/dev/null || echo cg_noread;; esac"
}

extension Receiver {
    /// The two orders an installation can take.
    enum GuardOrder {
        /// This session's watchdog watches already.
        case guarded
        /// /data/local/tmp is closed while SELinux is enforcing: SELinux first, the watchdog right after it.
        case seLinuxFirst
    }

    func readWatchdogState() throws(Interrupted) -> String {
        try shell.run(Watchdog.readState, timeout: 10).trimmed
    }

    func endWatchdog() throws(Interrupted) { _ = try shell.run(Watchdog.end, timeout: 60) }

    /// Nil on doubt: only an answer with its end marker counts.
    private func watchdogRuns() throws(Interrupted) -> Bool? {
        let lines = try shell.run(Watchdog.find, timeout: 10).lines.map(\.trimmed)
        guard lines.contains("wd_check=done") else { return nil }
        return lines.contains { $0.hasPrefix("wd=") }
    }

    /// What the watchdog has to read before its one write, or no file when nothing is owed.
    func writeRestoreFile() throws(Interrupted) {
        let s = state
        if s.owesEnforcing, !s.isBlocked, let address = s.selinuxAddress {
            let wanted = hex(SELinux.permissive, digits: 8)
            _ = try shell.run("echo '\(hex(address)) \(hex(address + 1)) \(wanted)' > \(Watchdog.restore)")
        } else {
            _ = try shell.run("rm -f \(Watchdog.restore)")
        }
    }

    /// True when it reports that it is watching.
    private func startWatchdog(for purpose: Purpose) throws(Interrupted) -> Bool {
        try writeRestoreFile()
        let s = state
        var environment = ""
        if s.folderIsClosed { environment += "WD_CLOSED=\(purpose == .install ? "deploy" : "uninstall") " }
        if let mode = s.folderMode, mode != "777" { environment += "WD_TMPMODE=\(mode) " }
        _ = try shell.run(Watchdog.start(environment: environment))
        for _ in 0..<5 {
            try clock.sleep(1)
            if try shell.run(Watchdog.readState).trimmed == "watching" {
                log("      watchdog on the goggles is watching (they return to their own state by themselves "
                    + "if this PC goes away)")
                return true
            }
        }
        return false
    }

    // MARK: - Before the SELinux step

    /// Puts the goggles under guard before anything changes. An earlier run's watchdog finishes its own stop
    /// first, because it owes that run's restore.
    func takeGuard(_ verified: ReceiverFiles.Verified) throws -> GuardOrder {
        try stopThroughWatchdog()
        try endWatchdog()
        let probe = TemporaryFolder.Probe(try shell.run(TemporaryFolder.probe, timeout: 10))
        update { ($0.folderIsClosed, $0.folderMode, $0.awaitsWatchdog) = (probe.isClosed, probe.mode, false) }
        if try readWatchdogState() == "blocked" {
            if SELinux.saysPermissive(try shell.run(SELinux.query)) {
                update { $0.isBlocked = true }
                throw SetupFailure(.stoppedForSafety, "an earlier SELinux write on these goggles did not read back and they "
                                   + "have not been restarted since; nothing was written")
            }
            log("      an earlier SELinux write did not read back, but the goggles were restarted since")
        }
        if probe.isClosed {
            log("      /data/local/tmp is closed to this PC while SELinux is enforcing (or SELinux is permissive "
                + "already, so a write there proves nothing): SELinux is switched first, then the watchdog is started")
            return .seLinuxFirst
        }
        begin(.watchdogCopied)
        do {
            try pushVerified(.watchdog, from: verified)
        } catch let failure as SetupFailure where TemporaryFolder.isRefusal(failure.message) {
            throw SetupFailure(.firstFileRefused, try reportRefusal())
        }
        // Not for a deploy: a watchdog that does not watch is never worked without.
        if try startWatchdog(for: .install) { return .guarded }
        try endWatchdog()
        update { $0.folderIsClosed = true }
        log("      the watchdog on the goggles could not be started while SELinux is enforcing: SELinux is switched "
            + "first, then the watchdog is started again")
        return .seLinuxFirst
    }

    /// The SELinux step with the watchdog already watching.
    func makePermissiveUnderGuard() throws -> PermissiveOutcome {
        let outcome = try makePermissive(restoreGoesToWatchdog: true)
        if state.owesEnforcing { try writeRestoreFile() }
        return outcome
    }

    /// The SELinux step first, then the watchdog at once. Until it watches, only this computer could set
    /// SELinux back.
    func makePermissiveThenGuard(_ verified: ReceiverFiles.Verified, for purpose: Purpose) throws -> PermissiveOutcome {
        update { $0.awaitsWatchdog = true }
        let outcome = try makePermissive(restoreGoesToWatchdog: false)
        guard outcome == .permissive else { return outcome }
        if try readWatchdogState() == "blocked" {
            log("      an earlier SELinux write did not read back, but the goggles were restarted since")
        }
        let mode = TemporaryFolder.mode(in: try shell.run(TemporaryFolder.readMode, timeout: 10))
        update { $0.folderMode = mode }
        begin(.watchdogCopied)
        do {
            try pushVerified(.watchdog, from: verified)
        } catch let failure as SetupFailure where TemporaryFolder.isRefusal(failure.message) {
            _ = try reportRefusal()
            throw SetupFailure(.failed, Texts.refusedWhilePermissive)
        }
        begin(.watchdogStarted)
        guard try startWatchdog(for: purpose) else { throw SetupFailure(.failed, Texts.watchdogNotStarted) }
        update { $0.awaitsWatchdog = false }
        return .permissive
    }

    /// Did the watchdog leave the USB service's process group, so that it outlives a dropped connection?
    /// Only looks, up to 10 s; the answer never stops anything.
    func checkWatchdogGroup() throws(Interrupted) {
        let warned = state.warnedAboutGroup
        let step = 0.5, wait = 10.0
        let rounds = warned ? 0 : Int(wait / step)
        let deadline = clock.now + wait
        func unknown(_ why: String) {
            log("      could not read the watchdog's group on the goggles (\(why)); the stream goes on")
        }
        for round in 0...rounds {
            let answer = try shell.run(Watchdog.readGroup, timeout: 10)
            let path = answer.lines.lazy.map { $0.trimmed.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false) }
                .first { $0.count == 3 && $0[1].split(separator: ",").contains("cpuacct") }?[2]
            guard let path else {
                let last = answer.trimmed.lines.last ?? "no answer"
                return unknown(answer.contains("cg_nopid") ? "no pid file" : String(last.prefix(80)))
            }
            if !path.hasPrefix("/uid_") {
                log("      the watchdog on the goggles runs outside the USB service (it outlives a dropped connection)")
                return
            }
            if round == rounds || clock.now >= deadline { break }
            if try shell.run(SELinux.cacheNudge, timeout: 10).contains("adb timed out") {
                return unknown("the goggles did not answer in time")
            }
            try clock.sleep(step)
        }
        if !warned {
            update { $0.warnedAboutGroup = true }
            tell(Texts.watchdogInGroup)
        }
    }

    // MARK: - The clean stop

    /// Asks the watchdog for the stop and waits for it. It stays alive all the while.
    func stopThroughWatchdog() throws(Interrupted) {
        let first = try readWatchdogState()
        if first == "acting", try watchdogRuns() == false {
            log("      the watchdog state on the goggles reads 'acting' but no watchdog runs any more; nothing to wait for")
            return
        }
        if first == "done" {
            log("      the watchdog on the goggles had already set their own state back")
            return
        }
        guard ["watching", "acting"].contains(first) else { return }
        _ = try shell.run(Watchdog.requestStop, timeout: 10)
        for second in 0..<Watchdog.finishSeconds {
            try clock.sleep(1)
            let now = try readWatchdogState()
            if now == "done" {
                log("      the watchdog on the goggles stopped the receiver and set their own state back")
                return
            }
            if now == "blocked" {
                log("      the watchdog on the goggles stopped the receiver; its SELinux write did not read back")
                return
            }
            // A living one is acting within 1-2 s; a "watching" left by a power-off is old.
            if now != "acting", now != "watching" || second >= Watchdog.reactSeconds { break }
        }
        log("      the watchdog on the goggles did not finish the stop; the PC goes on")
    }

    /// The same on goggles whose folder closes with SELinux: their state file cannot be read afterwards, so
    /// the SELinux state itself is what is waited for. False when a watchdog that may still owe its write was
    /// left running: ending it would leave nobody to set the goggles back.
    func stopThroughClosedWatchdog() throws(Interrupted) -> Bool {
        let address = state.selinuxAddress
        if ["watching", "acting"].contains(try readWatchdogState()) {
            _ = try shell.run(Watchdog.requestStop, timeout: 10)
        }
        for second in 0..<Watchdog.finishSeconds {
            if let address, try readMemory(address, bits: 32).value == SELinux.enforcing {
                log("      the watchdog on the goggles stopped the receiver and set their own state back "
                    + "(SELinux reads enforcing)")
                return true
            }
            let now = try readWatchdogState()
            if now == "blocked" {
                log("      the watchdog on the goggles stopped the receiver; its SELinux write did not read back")
                return true
            }
            if now == "watching", second >= Watchdog.reactSeconds {
                log("      the watchdog on the goggles did not answer the stop request; the PC goes on")
                return true
            }
            try clock.sleep(1)
        }
        log("      the watchdog on the goggles did not set SELinux back within \(Watchdog.finishSeconds) s; it is left running "
            + "(only it sets SELinux back, the PC never writes it)")
        return false
    }
}

// MARK: - For the rest of the program

extension GogglesShell {
    /// One short command for a program that is about to end: the watchdog does the whole stop at once.
    /// False when the goggles did not take it; they then act by themselves within about 20 s.
    public func requestQuickStop(timeout: Double) throws(Interrupted) -> Bool {
        AdbLost.line(in: try run(Watchdog.requestStop, timeout: timeout)) == nil
    }

    /// Tells the watchdog that this computer is still there.
    public func keepWatchdogQuiet() throws(Interrupted) { _ = try run(Watchdog.keepAlive, timeout: 3) }
}
