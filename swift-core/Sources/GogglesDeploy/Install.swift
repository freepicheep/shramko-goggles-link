// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

extension Receiver {
    public static let port: UInt16 = 42420

    /// Installs and starts the receiver. Whatever goes wrong, and on a Stop, the goggles are set back before
    /// this returns.
    public func install() throws {
        let verified = try files.verify()
        try checkModel()
        try checkVendor(needed: verified.kilobytes)
        update { $0.begun = [] }
        try checkNoAnalog(for: .install)
        let order = try takeGuard(verified)
        if order == .guarded { begin(.watchdogStarted) }
        do {
            try prepareAndCopy(verified, order)
        } catch {
            let owes = state.owesEnforcing
            if error is Interrupted, !owes { log("      " + stoppedBeforeSELinux(order)) }
            if order == .guarded || owes { stop() }     // else nothing was written yet
            throw error
        }
        do {
            try startReceiver()
        } catch {
            stop()
            throw error
        }
        log("      bridge listening on \(Self.port), port forwarded")
    }

    /// What a Stop before the SELinux write leaves behind. Says "nothing was changed" only when that is certain.
    private func stoppedBeforeSELinux(_ order: GuardOrder) -> String {
        let s = state, start = "stopped before SELinux was switched"
        if order == .seLinuxFirst, s.begun.isEmpty, !s.cannotRestore { return start + ": nothing was changed on the goggles" }
        var parts = [start]
        if s.cannotRestore {
            parts.append("SELinux was permissive already when this run began (an earlier run did not finish)")
        }
        if !s.begun.isEmpty {
            parts.append("already done: " + s.begun.map(\.rawValue).joined(separator: ", ")
                         + "; the stop (the watchdog's or this PC's) undoes it, or it resets when the goggles are powered off")
        }
        return parts.joined(separator: "; ")
    }

    private func prepareAndCopy(_ verified: ReceiverFiles.Verified, _ order: GuardOrder) throws {
        log("[1/6] SELinux permissive...")
        let outcome = order == .guarded ? try makePermissiveUnderGuard()
            : try makePermissiveThenGuard(verified, for: .install)
        switch outcome {
        case .permissive: break
        case .refused: throw SetupFailure(.failed, Texts.notSupported)
        case .wentSilent: throw SetupFailure(.failed, Texts.goggleSilent)
        }
        try checkWatchdogGroup()
        let screen = try readScreen()
        guard screen.foreign.isEmpty else {
            log("      Analog FPV's dji_glasses runs on the goggles: inject.sh is never started beside it")
            throw SetupFailure(.tinkerglass, "Analog FPV is installed, but this program cannot tell its state. Open the Analog "
                               + "FPV panel (Status, Boot off or Remove), or switch the goggles off and on, then start again.")
        }
        if !screen.loops.isEmpty || !screen.ours.isEmpty {
            log("      an earlier receiver still runs; stopping it first")
            _ = try shell.run(Self.endBridge)
            try restoreScreen()
            // Its mapped files would keep /vendor from going read-only again.
            guard try earlierReceiverIsGone() else { throw SetupFailure(.failed, Texts.staleReceiver) }
            log("      the earlier receiver has ended")
        }
        log("[2/6] remount /vendor rw + dirs...")
        begin(.vendorWritable)
        let remount = try withWritableVendor {
            try makeFolders()
            log("[3/6] push loader + mods + bridge + inject (verified)...")
            for file in ReceiverFiles.File.forVendor { try pushVerified(file, from: verified) }
            _ = try shell.run("chmod 644 \(Remote.root)/natartos_loader.so \(Remote.root)/mods/*.so; "
                              + "chmod 755 \(Remote.bridge) \(Remote.inject)")
            log("[4/6] enable mods...")
            let mods = ReceiverFiles.File.mods.map(\.rawValue).joined(separator: " ")
            _ = try shell.run("for m in \(mods); do touch \(Remote.root)/enabled/$m; done; sync")
        }
        if let lost = AdbLost.line(in: remount) { throw Self.lostDuringSetup("[4/6]", lost) }
    }

    private static func lostDuringSetup(_ step: String, _ words: String) -> SetupFailure {
        SetupFailure(.failed, "adb lost the goggles during setup (\(step)): \(words)")
    }

    private func makeFolders() throws(Interrupted) {
        let ours = Remote.folders.joined(separator: " ")
        let make = "mkdir -p \(ours) \(Remote.temporary); chmod 755 \(ours)"
        guard let mode = state.folderMode else {
            log("      the mode of /data/local/tmp could not be read, so it is left as it is")
            _ = try shell.run(make)
            return
        }
        if mode != "777" {
            update { $0.folderModeOwed = mode }
            begin(.folderMode)
        }
        _ = try shell.run(make + "; chmod 777 \(Remote.temporary)")
    }

    /// Makes /vendor writable for `body` and read-only again after it, whatever happens in between. Returns
    /// the answers to the last step.
    @discardableResult
    func withWritableVendor(_ body: () throws -> Void) throws -> String {
        _ = try shell.run("mount -o remount,rw \(Remote.vendor)")
        do {
            try body()
        } catch {
            // A Stop must not leave it writable either.
            shield()
            _ = try? makeVendorReadOnly()
            throw error
        }
        return try makeVendorReadOnly()
    }

    private func makeVendorReadOnly() throws(Interrupted) -> String {
        let remount = try shell.run("mount -o remount,ro \(Remote.vendor)")
        let table = try shell.run("mount")
        if VendorMount(in: table)?.isReadOnly == true {
            log("      /vendor is read-only again")
        } else {
            tell(Texts.vendorStaysWritable)
        }
        return remount + table
    }

    // MARK: - Start

    private func startReceiver() throws {
        log("[5/6] inject loader into dji_glasses...")
        update { $0.receiverStarted = true }
        let tmp = Remote.temporary
        let started = try shell.run(
            "\(Self.endBridge); rm -f \(tmp)/natartos_inject.log \(tmp)/fb_stop \(tmp)/fb_override; "
            + "setsid sh \(Remote.inject) </dev/null >/dev/null 2>&1 &")
        if let lost = AdbLost.line(in: started) { throw Self.lostDuringSetup("starting the loader", lost) }
        try waitForLoader()
        log("[6/6] start bridge + forward...")
        _ = try shell.run("rm -f \(tmp)/eyepiece.lock \(tmp)/eyepiece.log; "
                          + "setsid sh -c \"exec \(Remote.bridge)\(options.logsMetrics ? " -M" : "") "
                          + "-l \(tmp)/eyepiece.log\" </dev/null >/dev/null 2>&1 &")
        try clock.sleep(3)
        guard Self.isBridgeListening(in: try shell.run("cat /proc/net/tcp")) else {
            throw SetupFailure(.failed, "bridge not listening on \(Self.port); see adb shell cat /data/local/tmp/eyepiece.log")
        }
        do {
            try shell.forward(port: Self.port)
        } catch .interrupted {
            throw Interrupted()
        } catch .failed(let why) {
            throw SetupFailure(.failed, why)
        }
    }

    /// 127.0.0.1:<port> in state LISTEN. The address alone is not enough: a closed connection keeps it in
    /// the table while nothing listens (#154).
    static func isBridgeListening(in table: String) -> Bool {
        let port = String(Self.port, radix: 16, uppercase: true)
        return table.lines.contains { line in
            let w = line.words
            return w.count > 3 && w[1].uppercased() == "0100007F:\(port)" && w[3].uppercased() == "0A"
        }
    }

    /// 12 polls a second apart; then only while inject.sh is still starting it, up to 24 s in all.
    private func waitForLoader() throws {
        let isUp = "for P in $(pidof dji_glasses); do case \"$(cat /proc/$P/environ 2>/dev/null)\" in "
            + "*LD_PRELOAD=*natartos_loader.so*) echo loader=$P;; esac; done"
        let limit = 24.0, deadline = clock.now + limit
        var polls = 0
        var endsBefore: Set<String>?
        while true {
            polls += 1
            try clock.sleep(1)
            let answer = try shell.run(isUp)
            if let lost = AdbLost.line(in: answer) { throw Self.lostDuringSetup("waiting for the loader", lost) }
            if answer.contains("loader=") {
                log("      dji_glasses up with loader")
                return
            }
            if polls < 12 { continue }
            let report = LoaderReport(try shell.run(LoaderReport.command, timeout: 6))
            if let endsBefore {
                if clock.now < deadline, report.ends.isSubset(of: endsBefore) { continue }
            } else if report.isStillStarting, clock.now < deadline {
                endsBefore = report.ends
                log("      inject.sh is still starting dji_glasses; waiting up to \(Int(limit)) s from its start")
                continue
            }
            let lines = report.answer.lines.prefix(30)
            for line in lines.isEmpty ? ["(no answer)"] : lines { log("      loader check: " + line.prefix(200)) }
            throw SetupFailure(.failed, "\(Texts.loaderFailed) (\(report.summary))")
        }
    }
}

/// Why dji_glasses may not come up with our loader: the end of inject.sh's log and the state of its service.
struct LoaderReport {
    static let command = "tail -n 20 /data/local/tmp/natartos_inject.log 2>&1; getprop 2>/dev/null | grep init.svc.dji; "
        + "getprop 2>/dev/null | grep 'init.svc.*glass'; echo pid=$(pidof dji_glasses); "
        + "echo bin=$(ls /system/bin/dji_glasses 2>/dev/null)"

    let answer: String
    private let injectLog: [String]

    init(_ answer: String) {
        self.answer = answer
        injectLog = answer.lines.map(\.trimmed).filter { $0.prefixMatch(of: /\d\d:\d\d:\d\d \S/) != nil }
    }

    /// Lines that say one attempt is over.
    var ends: Set<String> { Set(injectLog.filter { $0.contains("GIVE UP") || $0.contains("exited code=") }) }

    /// The last line says a dji_glasses with the loader is still to come, and it never gave up.
    var isStillStarting: Bool {
        guard let last = injectLog.last, !injectLog.contains(where: { $0.contains("GIVE UP") }) else { return false }
        let text = last.drop { $0 != " " }.dropFirst()
        return ["start dji_glasses", "respawn #", "intentional restart", "stopped init service", "killed leftover",
                "killing old inject"].contains(where: text.hasPrefix)
    }

    var summary: String {
        let rows = answer.lines.map(\.trimmed)
        var services: [String: String] = [:]
        for row in rows {
            if let match = row.prefixMatch(of: /\[init\.svc\.([^\]]+)\]: \[([^\]]*)\]/) { services[String(match.1)] = String(match.2) }
        }
        func first(_ key: String) -> String? { rows.lazy.compactMap { $0.value(of: key) }.first }
        let glasses = services.keys.filter { $0.contains("glass") }.sorted().joined(separator: ", ")
        let service = services["dji_glasses"] ?? ""
        return [
            "inject.log: " + (injectLog.last.map { String($0.prefix(160)) } ?? "no line"),
            "service dji_glasses: " + (service.isEmpty ? "unknown" : service),
            "pid: " + (first("pid").map { $0.isEmpty ? "none" : $0 } ?? "unknown"),
            "services with 'glass': " + (glasses.isEmpty ? "none" : glasses),
            "/system/bin/dji_glasses: " + (first("bin").map { $0.isEmpty ? "missing" : "present" } ?? "unknown"),
        ].joined(separator: "; ")
    }
}
