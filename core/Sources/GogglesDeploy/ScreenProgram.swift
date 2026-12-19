// The goggles' own screen program, dji_glasses. The receiver runs a second copy of it with our loader in a
// respawn loop (inject.sh); this brings the goggles' own one back without a restart.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import GogglesProtocol

/// Which processes run, by what they have loaded.
struct ScreenState: Equatable {
    var service = ""
    /// Our respawn loops.
    var loops: [String] = []
    /// dji_glasses with our files in it.
    var ours: [String] = []
    /// The goggles' own.
    var stock: [String] = []
    /// tinkerglass' one.
    var foreign: [String] = []

    /// Read-only. The brackets keep the command from matching itself.
    static let command = "echo svc=$(getprop init.svc.dji_glasses); for p in $(pidof sh); do [ \"$p\" != \"$$\" ] && "
        + "case \"$(cat /proc/$p/cmdline 2>/dev/null)\" in *natartos/injec[t].sh*) echo loop=$p;; esac; done; "
        + "for p in $(pidof dji_glasses); do if grep -q natartos /proc/$p/maps 2>/dev/null; then echo ours=$p; "
        + "elif grep -q /vendor/tinkerglass /proc/$p/maps 2>/dev/null; then echo foreign=$p; "
        + "else echo stock=$p; fi; done"

    init(_ answer: String) {
        for word in answer.words {
            func pid(_ key: String) -> String? {
                word.value(of: key).flatMap { !$0.isEmpty && $0.allSatisfy(\.isNumber) ? $0 : nil }
            }
            if let value = word.value(of: "svc") { service = value }
            if let pid = pid("loop") { loops.append(pid) }
            if let pid = pid("ours") { ours.append(pid) }
            if let pid = pid("stock") { stock.append(pid) }
            if let pid = pid("foreign") { foreign.append(pid) }
        }
    }

    var isStock: Bool { service == "running" && !stock.isEmpty && ours.isEmpty && loops.isEmpty && foreign.isEmpty }
    /// The service runs and not one process shows: the root shell may not be allowed to see them.
    var showsNothing: Bool { service == "running" && stock.isEmpty && ours.isEmpty && loops.isEmpty && foreign.isEmpty }
}

extension Receiver {
    func readScreen() throws(Interrupted) -> ScreenState { ScreenState(try shell.run(ScreenState.command)) }

    /// Under enforcing the root shell cannot see processes of other domains.
    private func isShellBlind() throws(Interrupted) -> Bool {
        let answer = try shell.run("getenforce 2>&1", timeout: 10).lowercased()
        return answer.contains("enforcing") || answer.contains("denied")
    }

    /// Ends our loop and our dji_glasses and starts the goggles' own one again. Says what to do when that is
    /// not seen to work.
    func restoreScreen() throws(Interrupted) {
        let dropPID = "rm -f \(Remote.injectPID)"
        var screen = try readScreen()
        if screen.isStock {
            _ = try shell.run(dropPID)
            return
        }
        if screen.showsNothing, try isShellBlind() { return try reportBlindly() }
        // The loop first, so it cannot start another one.
        let endLoops = screen.loops.isEmpty ? "" : "kill -9 \(screen.loops.joined(separator: " ")) 2>/dev/null; "
        _ = try shell.run(endLoops + dropPID)
        if !screen.ours.isEmpty {
            _ = try shell.run("kill " + screen.ours.joined(separator: " "))
            for _ in 0..<5 where !screen.ours.isEmpty {
                try clock.sleep(1)
                screen = try readScreen()
            }
            if !screen.ours.isEmpty {
                _ = try shell.run("kill -9 " + screen.ours.joined(separator: " "))
                try clock.sleep(1)
            }
        }
        screen = try readScreen()
        guard screen.foreign.isEmpty else {
            log("      Analog FPV's dji_glasses runs on the goggles (nothing of ours loaded); no start")
            return
        }
        if screen.service != "running" { _ = try shell.run("start dji_glasses") }
        for _ in 0..<10 {
            try clock.sleep(1)
            screen = try readScreen()
            if screen.isStock {
                log("      the goggles run their own dji_glasses again (nothing of ours loaded)")
                return
            }
            // The watchdog may have acted meanwhile and closed this computer's view.
            if state.folderIsClosed, screen.showsNothing, try isShellBlind() { return try reportBlindly() }
        }
        tellRecovery("The goggles did not bring their own screen program back (service "
                     + "\(screen.service.isEmpty ? "unknown" : screen.service), ours \(screen.ours.count), "
                     + "theirs \(screen.stock.count)).")
    }

    /// This computer cannot see the processes; the watchdog made the same check while it still could.
    private func reportBlindly() throws(Interrupted) {
        _ = try shell.run("rm -f \(Remote.injectPID)")
        let log = try shell.run("tail -n 200 \(Watchdog.log) 2>/dev/null", timeout: 10)
        switch Self.watchdogSawStockScreen(in: log) {
        case true: self.log(Texts.blindOK)
        case false: tellRecovery(Texts.blindBad)
        default: tell(Texts.blindUnknown)
        }
    }

    /// The result of the watchdog's last stop in its own log; nil when it has none that counts.
    static func watchdogSawStockScreen(in log: String) -> Bool? {
        let lines = log.lines
        guard let act = lines.lastIndex(where: { $0.contains("acting: ") }) else { return nil }
        if let start = lines.lastIndex(where: { $0.contains("watching (pid ") }), start > act { return nil }
        let after = lines[(act + 1)...]
        // Without an SELinux restore it looked under enforcing, as blind as this computer.
        let wasBlind = after.contains {
            $0.contains("SELinux: no restore file") || $0.contains("SELinux report (nothing written)")
        }
        for line in after {
            if line.contains("WARNING: the goggles' own dji_glasses did not come back") { return wasBlind ? nil : false }
            if line.contains("the goggles run their own dji_glasses again") { return true }
        }
        return nil
    }

    // MARK: - The bridge, our program on the goggles that takes the picture

    static let endBridge = "busybox pkill -9 eyepiece_bridge 2>/dev/null"

    /// Its process ids, or nil when the goggles gave no answer of their own.
    private func bridgePIDs() throws(Interrupted) -> String? {
        try shell.run("echo pid=$(pidof eyepiece_bridge)", timeout: 10).lines.lazy
            .compactMap { $0.value(of: "pid")?.trimmed }.first
    }

    /// Ends the bridge and says so when it outlives that: then it runs until the goggles are switched off.
    func stopBridge() throws(Interrupted) {
        _ = try shell.run(Self.endBridge)
        if try bridgeOutlivesItsEnd() { return }
        log("      bridge stopped")
    }

    func bridgeOutlivesItsEnd() throws(Interrupted) -> Bool {
        guard !(try bridgePIDs() ?? "").isEmpty else { return false }
        try clock.sleep(1)
        guard !(try bridgePIDs() ?? "").isEmpty else { return false }
        tell(Texts.receiverLeft)
        return true
    }

    /// After the end of an earlier receiver: true once nothing of it is seen in two complete answers. An
    /// answer that is cut short is doubt and never ends the wait early.
    func earlierReceiverIsGone() throws(Interrupted) -> Bool {
        let end = clock.now + 3
        while true {
            let pids = try bridgePIDs()
            let answer = try shell.run(ScreenState.command)
            let screen = ScreenState(answer)
            let isComplete = answer.lines.contains { $0.trimmed.hasPrefix("svc=") }
            if pids == "", isComplete, screen.loops.isEmpty, screen.ours.isEmpty { return true }
            if clock.now >= end { return false }
            try clock.sleep(0.5)
        }
    }
}
