// The checked stop and the removal.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

extension Receiver {
    enum StopResult {
        /// Every step ran and nothing is owed any more.
        case finished
        /// The watchdog was ended but SELinux is still owed: only a power cycle helps.
        case ended
        /// The watchdog was left running and finishes by itself.
        case left
    }

    /// Sets the goggles back to their own state and checks each part. Cannot be interrupted, never fails: what
    /// could not be put right is said with what to do about it. Safe to call more than once.
    @discardableResult
    public func stop() -> Bool { stop(saysWhatStays: true) == .finished }

    @discardableResult
    func stop(saysWhatStays: Bool) -> StopResult {
        shield()
        var result = StopResult.left
        if let reason = state.refusedUntouched, !state.receiverStarted {
            log(reason == .chargerBoot
                ? "      the PC screen did not start: the goggles were switched on by charging, and this run "
                    + "changed nothing on them, so the stop sends nothing to them"
                : "      the PC screen did not start because of Analog FPV, and this run changed nothing on the "
                    + "goggles, so the stop sends nothing to them")
            return result
        }
        do {
            try checkModel()
            if state.folderIsClosed {
                result = try stopWithClosedFolder() ? .ended : .left
            } else {
                try stopThroughWatchdog()
                try endWatchdog()           // from here no watchdog acts beside this computer's checks
                result = .ended
                try stopBridge()
                try restoreScreen()
                try restoreFolderMode()
            }
            try checkEnforcing()
            update { $0.receiverStarted = false }
            if !state.owesEnforcing { result = .finished }
        } catch let failure as SetupFailure {
            update { $0.receiverStarted = false }       // not Goggles 3: nothing of ours to stop there
            log("      receiver not stopped: \(failure.message)")
        } catch {
            tellRecovery("Stopping the receiver failed (\(error)).")
        }
        if saysWhatStays { log(Texts.staysOn) }
        return result
    }

    /// The folder closes together with SELinux, so this computer's own steps come first, while it still sees
    /// everything. False when the watchdog was left running.
    private func stopWithClosedFolder() throws(Interrupted) -> Bool {
        let s = state
        var sees = false
        if s.owesEnforcing, let address = s.selinuxAddress {
            sees = try readMemory(address, bits: 32).value == SELinux.permissive
        }
        if sees {
            try stopBridge()
            try restoreScreen()
            try restoreFolderMode()
        }
        if !s.awaitsWatchdog, !(try stopThroughClosedWatchdog()) { return false }
        try endWatchdog()
        if !sees {
            try stopBridge()
            try restoreScreen()
        }
        return true
    }

    // MARK: - Removal

    /// Removes the receiver's files from the goggles and checks that they are gone.
    public func uninstall() throws {
        let verified = try files.verify([.watchdog])
        try checkModel()
        try checkVendor(needed: 0)
        try checkNoAnalog(for: .uninstall)
        let order = try takeGuard(verified)
        let tmp = Remote.temporary
        var left: [String] = []
        do {
            let outcome = order == .guarded ? try makePermissiveUnderGuard()
                : try makePermissiveThenGuard(verified, for: .uninstall)
            guard outcome == .permissive else {
                throw SetupFailure(.refused, "the goggles protection could not be switched to permissive; nothing was removed")
            }
            try checkWatchdogGroup()
            _ = try shell.run(Self.endBridge)
            _ = try bridgeOutlivesItsEnd()
            try restoreScreen()
            try withWritableVendor {
                _ = try shell.run("rm -rf \(Remote.root)")
                _ = try shell.run("cd \(tmp) && rm -f \(Remote.receiverFiles.joined(separator: " "))")
                _ = try shell.run("sync")
            }
            // On a closed folder this is the last moment this computer can look into it.
            if order == .seLinuxFirst { left = try filesLeft(Remote.receiverFiles) }
        } catch {
            if order == .guarded || state.owesEnforcing { stop(saysWhatStays: false) }
            throw error
        }
        switch stop(saysWhatStays: false) {
        case .finished:
            break
        case .left:     // its files stay: without them the watchdog would end without acting
            tellRecovery("The receiver stop did not finish; the watchdog on the goggles was left to finish it.")
            throw SetupFailure(.failed, "the receiver stop did not finish; the watchdog files were left on the goggles")
        case .ended:
            tellRecovery("The receiver stop did not finish and no watchdog runs on the goggles any more.")
            throw SetupFailure(.failed, "the receiver stop did not finish; the goggles need a power cycle")
        }
        if order == .guarded {
            _ = try shell.run("cd \(tmp) && rm -f \(Remote.watchdogFiles.joined(separator: " "))")
            left = try filesLeft(Remote.receiverFiles + Remote.watchdogFiles)
        }
        guard left.isEmpty else {
            throw SetupFailure(.failed, "some receiver files are still on the goggles: " + left.joined(separator: " "))
        }
        if order == .seLinuxFirst {
            log("      checked while SELinux was still permissive, right after the removal: /vendor/natartos and our "
                + "receiver files in /data/local/tmp are gone. Not checked: the watchdog's own files there (its log, "
                + "state and script); it removes them itself just before it sets SELinux back, and this PC cannot list "
                + "that folder once SELinux is enforcing")
        }
        log(Texts.uninstallDone)
        log(Texts.staysOn)
    }

    private func filesLeft(_ names: [String]) throws(Interrupted) -> [String] {
        let paths = (names + ["natartos_inject.pid"]).map { "\(Remote.temporary)/\($0)" }
        return try shell.run("ls -d \(Remote.root) \(paths.joined(separator: " ")) 2>/dev/null").words
            .filter { $0.hasPrefix(Remote.root) || $0.hasPrefix(Remote.temporary) }
    }
}
