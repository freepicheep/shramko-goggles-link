// The way to the goggles' service mode. Ported from orchestrator/service_mode.py.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import GogglesDeploy
import GogglesProtocol
import GogglesUSB

/// Waits until the goggles answer on USB, switches service mode on and waits for adb.
///
/// Goggles that were just switched on are on USB several seconds before they answer, and goggles that are off but
/// charging never do, so silent ones are asked again for a while (#62). Read-only until they have said that they are
/// Goggles 3. tinkerglass is looked for before any adb query and any packet.
struct ServiceMode<Bus: USBBus> {
    struct Timing {
        var poll = 2.0, usbPoll = 1.0
        /// Silent this long: most likely switched off and only charging.
        var hint = 25.0
        var giveUp = 180.0
        var busyRounds = 150, adbRounds = 60, adbPoll = 1.0
        /// Windows lists new goggles piece by piece and installs its own drivers meanwhile. After so many looks it is done.
        var settle = 1.5, driverRounds = 4, interfaceRounds = 20, adbDriverRound = 20
        var afterDriver = 2.0, driverTries = 2
    }

    static var tinkerglass: String {
        "These goggles run tinkerglass (its USB mode is on), so this program stopped here:\n"
            + "  its own receiver and tinkerglass must not act on the same goggles.\n"
            + "  To use this program: in tinkerglass' web app, turn off \"Start automatically at power-on\", then\n"
            + "  switch the goggles off and on again. To show the PC screen through tinkerglass instead, use its own\n"
            + "  PC Display."
    }
    static var busy: String {
        "Another program is using the goggles over USB. Quit DJI Assistant 2 and any other DJI program - this "
            + "continues by itself."
    }
    static var staysBusy: String {
        "Another program keeps the goggles busy. Quit DJI Assistant 2, or restart the computer, and try again."
    }

    let bus: Bus
    let name: String?
    let adb: any GogglesADB
    let clock: any SessionClock
    var timing = Timing()
    let emit: @Sendable (SessionEvent) -> Void

    private func say(_ line: String) { emit(.log(line)) }

    private final class Progress {
        var busyRounds = 0
        var isWaiting = false
        var unsettledRounds = 0, driverTries = 0
    }

    func reach() throws {
        let progress = Progress()
        var silentSince: Double?, hinted = false, isFound = false
        while true {
            let goggles = try waitForGoggles(progress)
            guard !goggles.device.runsTinkerglass else { throw SessionProblem(.tinkerglass, Self.tinkerglass) }
            if !isFound {
                isFound = true
                say("Goggles found on USB.")
            }
            // First, also when USB shows service mode: it ties adb to these goggles.
            if try findOverADB() { return say("Already in service mode.") }
            if goggles.device.isInServiceMode { break }     // adb does not list them yet
            guard goggles.hasLink else {
                try waitForInterface(progress)
                continue
            }
            do {
                switch try goggles.identify() {
                case .goggles3(let answer):
                    emit(.device(ConnectedDevice(model: answer.model.name, firmware: answer.firmware, deviceID: answer.deviceID)))
                    say("Model: \(answer.model.name), firmware: \(answer.firmware ?? "unknown")")
                    say("Enabling temporary service mode (undone by rebooting the goggles)...")
                    emit(.state(.enablingService))
                    guard try goggles.enableServiceMode(log: say) else {
                        throw SessionProblem(.serviceModeFailed, "The goggles did not switch to service mode.")
                    }
                    return try waitForADB()
                case .refused(let name, let why):
                    throw Self.notGoggles3(name, why)
                case .silent:
                    break
                }
            } catch USBError.busy {
                try waitWhileBusy(progress)
                continue
            } catch USBError.noDriver(let why) {
                try setUpDriver(on: goggles.device, because: why, progress)
                continue
            }
            progress.unsettledRounds = 0
            let now = clock.now
            if silentSince == nil {
                emit(.state(.gogglesSilent))
                say("The goggles are connected but not answering yet (they may still be starting up). Waiting...")
            }
            let since = silentSince ?? now
            silentSince = since
            if now - since >= timing.hint, !hinted {
                hinted = true
                say("The goggles are on USB but have been silent for \(Int(now - since)) seconds. Most likely they are "
                    + "switched off and only charging: switch them on. If they are on, switch them off and on again.")
            }
            guard now - since < timing.giveUp else {
                throw SessionProblem(.gogglesSilent, "The goggles are on USB but never answered. Switch them on (or off and on "
                                     + "again) and try again.")
            }
            try clock.sleep(timing.poll)
        }
        try waitForADB()
    }

    static func notGoggles3(_ name: String, _ why: String) -> SessionProblem {
        SessionProblem(.notGoggles3, "This is not a DJI Goggles 3 (\(name)): \(why)")
    }

    static func twoGoggles(_ names: [String]) -> SessionProblem {
        SessionProblem(.twoGoggles, "two or more DJI Goggles 3 on USB: \(names.joined(separator: ", ")). Connect only one.")
    }

    /// Opens the chosen device; sends nothing. Another model ends the run here, and so does DJI Assistant 2: it is looked for
    /// every time, because it may have been started meanwhile to update the goggles.
    func openGoggles() throws -> GogglesConnection {
        do { try bus.checkForAssistant() } catch USBError.assistantRuns(let text) { throw SessionProblem(.assistantOpen, text) }
        do {
            let goggles = try GogglesConnection(on: bus, named: name, clock: clock)
            // Known by its name: this sends nothing either.
            if case .other = goggles.device.verdict, case .refused(let name, let why) = try goggles.identify() {
                throw Self.notGoggles3(name, why)
            }
            return goggles
        } catch SelectionError.twoGoggles(let names) {
            throw Self.twoGoggles(names)
        }
    }

    private func waitForGoggles(_ progress: Progress) throws -> GogglesConnection {
        while true {
            do {
                let goggles = try openGoggles()
                progress.isWaiting = false
                return goggles
            } catch SelectionError.notConnected {
                if !progress.isWaiting { emit(.state(.waitingForUSB)) }
                progress.isWaiting = true
                progress.unsettledRounds = 0
                try clock.sleep(timing.usbPoll)
            } catch USBError.busy {
                try waitWhileBusy(progress)
            } catch is USBError {           // it went away while it was looked at
                try clock.sleep(timing.usbPoll)
            }
        }
    }

    private func waitWhileBusy(_ progress: Progress) throws {
        progress.isWaiting = false
        progress.busyRounds += 1
        if progress.busyRounds == 1 || progress.busyRounds % 10 == 0 {
            emit(.state(.usbBusy))
            say(Self.busy)
        }
        guard progress.busyRounds <= timing.busyRounds else { throw SessionProblem(.usbBusy, Self.staysBusy) }
        try clock.sleep(timing.poll)
    }

    // MARK: - Windows' drivers

    private func waitForInterface(_ progress: Progress) throws {
        progress.unsettledRounds += 1
        if progress.unsettledRounds == timing.interfaceRounds + 1 {
            emit(.warning("The goggles are on USB, but without the interface this program talks to. Pull the USB-C cable out, wait "
                          + "5 seconds and plug it in again. This continues by itself."))
        }
        try clock.sleep(timing.settle)
    }

    private func setUpDriver(on device: USBDeviceDescription, because why: String, _ progress: Progress) throws {
        progress.unsettledRounds += 1
        guard progress.unsettledRounds > timing.driverRounds else {
            if progress.unsettledRounds == 1 { say("Windows is still setting up the goggles' USB connection. Waiting...") }
            return try clock.sleep(timing.settle)
        }
        say(why)
        progress.driverTries += 1
        guard progress.driverTries <= timing.driverTries else {
            throw SessionProblem(.noDriver, "Windows has no working USB driver for the goggles and it could not be set up. Start again "
                                 + "and click Yes when Windows asks, or install DJI Assistant 2 (Consumer Drones Series), close it, and "
                                 + "start again.")
        }
        _ = try installDriver(on: device, for: .control)        // false: Windows got ready meanwhile
        progress.unsettledRounds = 0
    }

    private func installDriver(on device: USBDeviceDescription, for use: DriverUse) throws -> Bool {
        do {
            guard try bus.installDriver(on: device, for: use, notice: { emit(.warning($0)) }) else { return false }
        } catch USBError.noDriver(let why) {
            throw SessionProblem(.noDriver, why)
        }
        say("The USB driver is set up.")
        try clock.sleep(timing.afterDriver)
        return true
    }

    // MARK: - adb

    private func findOverADB() throws -> Bool {
        do { return try adb.findGoggles() } catch let two as Adb.TwoGoggles {
            throw Self.twoGoggles(two.serials.map { "Goggles3-\($0)" })
        }
    }

    private func waitForADB() throws {
        emit(.state(.waitingForADB))
        say("Waiting for adb...")
        var round = 0, hasAskedForDriver = false
        while round < timing.adbRounds {
            try clock.sleep(timing.adbPoll)
            if try findOverADB() { return say("adb sees the goggles.") }
            round += 1
            // Older versions of Windows have no driver of their own for the Android interface.
            if round == timing.adbDriverRound, !hasAskedForDriver {
                hasAskedForDriver = true
                if try giveADBItsDriver() { round = 0 }
            }
        }
        let listed = adb.listed.isEmpty ? "" : " (it lists: \(adb.listed.joined(separator: ", ")))"
        throw SessionProblem(.adbNeverOnline, "adb never saw the goggles\(listed). Try: adb devices")
    }

    private func giveADBItsDriver() throws -> Bool {
        guard let device = try? bus.devices().chooseGoggles(named: name), device.isInServiceMode else { return false }
        return try installDriver(on: device, for: .adb)
    }
}
