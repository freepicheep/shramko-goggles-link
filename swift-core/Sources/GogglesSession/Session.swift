// One whole run. Ported from mac-app/backend/gl_session.py and orchestrator/deadman.py.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesDeploy
import GogglesProtocol
import GogglesStream
import GogglesUSB

private enum Alive {
    static let every = 5.0
    /// The longest quiet step is about 30 s. After this the goggles' own watchdog takes over.
    static let progressWithin = 45.0
    /// The system gives a program that has to end about 5 s.
    static let request = 2.5, close = 2.7
}

/// A run with the goggles: stream, uninstall or detect. Blocks the thread it is called on; `signal` stops it from
/// any other. However it ends, the goggles are set back and checked before `stream` returns.
public final class Session<Bus: USBBus>: Sendable where Bus: Sendable {
    public struct Options: Sendable {
        /// Part of the USB name, when the user chose a device (SHRAMKO_GOGGLES).
        public var gogglesName: String?
        public var receiver = Receiver.Options()
        /// Lowers the temperature at which the picture pauses (SHRAMKO_HEALTH_STOP_C).
        public var healthLimit: Double?
        public init() {}
    }

    private let bus: Bus
    private let adb: any GogglesADB
    private let signal: StopSignal
    private let options: Options
    private let emit: @Sendable (SessionEvent) -> Void
    private let receiver: Receiver
    private let lastProgress: Locked<Double>
    private let timing: ServiceMode<Bus>.Timing
    private let ended = StopSignal()

    public convenience init(bus: Bus, adb: any GogglesADB, files: ReceiverFiles, signal: StopSignal,
                            options: Options = Options(), emit: @escaping @Sendable (SessionEvent) -> Void) {
        self.init(bus: bus, adb: adb, files: files, signal: signal, options: options, timing: .init(), emit: emit)
    }

    init(bus: Bus, adb: any GogglesADB, files: ReceiverFiles, signal: StopSignal, options: Options,
         timing: ServiceMode<Bus>.Timing, clock: (any SessionClock)? = nil, emit: @escaping @Sendable (SessionEvent) -> Void) {
        (self.bus, self.adb, self.signal, self.options, self.emit) = (bus, adb, signal, options, emit)
        self.timing = timing
        let lastProgress = Locked(signal.now)
        self.lastProgress = lastProgress
        receiver = Receiver(shell: adb, clock: clock ?? signal, files: files, options: options.receiver,
                            shield: { signal.shield() },
                            log: { line in
                                lastProgress.value = signal.now
                                emit(.log(line))
                            },
                            warn: { emit(.warning($0)) })
    }

    private var serviceMode: ServiceMode<Bus> {
        ServiceMode(bus: bus, name: options.gogglesName, adb: adb, clock: signal, timing: timing, emit: emit)
    }

    // MARK: - Runs

    /// Read-only: are these DJI Goggles 3, and with which firmware.
    public func detect() throws {
        do {
            let goggles = try serviceMode.openGoggles()
            guard !goggles.device.runsTinkerglass else {
                throw SessionProblem(.tinkerglass, ServiceMode<Bus>.tinkerglass)
            }
            var device = ConnectedDevice(isInServiceMode: goggles.device.isInServiceMode)
            if !goggles.device.isInServiceMode {
                switch try goggles.identify() {
                case .goggles3(let answer):
                    (device.model, device.firmware, device.deviceID) = (answer.model.name, answer.firmware, answer.deviceID)
                case .refused(let name, let why):
                    throw ServiceMode<Bus>.notGoggles3(name, why)
                case .silent:
                    break
                }
            }
            emit(.device(device))
        } catch SelectionError.notConnected {
            emit(.device(ConnectedDevice(isConnected: false)))
        } catch USBError.busy {
            throw SessionProblem(.usbBusy, ServiceMode<Bus>.staysBusy)
        }
    }

    /// Installs the receiver and streams until a Stop (`Interrupted`) or a problem (`SessionProblem`).
    /// - Parameter connect: opens the connection to the receiver, for tests.
    public func stream(from source: any PictureSource, options stream: StreamOptions,
                       pose: @escaping @Sendable (Eyepiece.Pose) -> Void = { _ in },
                       connect: (@Sendable () throws -> any ReceiverLink)? = nil) throws {
        keepWatchdogQuiet()
        defer {
            signal.shield()         // nothing interrupts the stop below
            stopReceiver()
            ended.request()
            emit(.state(.stopped))
        }
        try serviceMode.reach()
        emit(.state(.deploying))
        do {
            try receiver.install()
        } catch let failure as SetupFailure {
            throw try problem(for: failure)
        }
        emit(.state(.startingStream))
        let signal = signal
        let link = connect ?? { try TCPLink(port: Receiver.port, signal: signal) }
        do {
            try Streamer(source: source, options: stream, signal: signal, hooks: hooks(pose), connect: link).run()
        } catch let end as StreamEnd {
            throw Self.problem(for: end)
        }
    }

    /// Takes the receiver's files off the goggles. Once it has begun nothing interrupts it: half a removal helps nobody.
    public func uninstall() throws {
        keepWatchdogQuiet()
        defer { ended.request() }
        try serviceMode.reach()
        emit(.state(.uninstalling))
        signal.shield()
        do {
            try receiver.uninstall()
        } catch let failure as SetupFailure {
            switch failure.kind {
            case .stoppedForSafety:
                throw SessionProblem(.deploySafetyStop, "Uninstall stopped for safety: \(failure.message)")
            case .firstFileRefused:
                throw SessionProblem(.uninstallFailed, Self.uninstallRefused(failure.message))
            case .tinkerglass:
                throw SessionProblem(.tinkerglass, failure.message)
            case .refused, .failed:
                throw SessionProblem(.uninstallFailed, failure.message)
            }
        }
        emit(.state(.done))
    }

    private func stopReceiver() {
        guard receiver.needsStop else { return }
        emit(.state(.stopping))
        adb.tieAgain()
        receiver.stop()
    }

    // MARK: - While it runs

    private func hooks(_ pose: @escaping @Sendable (Eyepiece.Pose) -> Void) -> Streamer.Hooks {
        let (emit, lastProgress, signal) = (emit, lastProgress, signal)
        let (shell, limit, windows) = (adb.uninterrupted(), options.healthLimit, Locked(0))
        var hooks = Streamer.Hooks { emit(.log($0)) }
        hooks.progress = { lastProgress.value = signal.now }
        hooks.goggles = { emit(.log("[goggles] " + $0)) }
        hooks.pose = pose
        hooks.numbers = { numbers in
            emit(.numbers(numbers))
            // One line in ten also goes to the log.
            if windows.with({ n in defer { n += 1 }; return n % 10 == 0 }) { emit(.log(numbers.line)) }
        }
        hooks.pictureShown = { capture, encoder, fps, shown in
            emit(.picture(capture: capture, encoder: encoder, fps: fps, shown: shown))
            emit(.state(.streaming))
        }
        hooks.health = {
            let health = try shell.readHealth(lowerLimit: limit)
            return HealthReading(state: health.state.rawValue, why: health.why)
        }
        return hooks
    }

    /// Tells the goggles' watchdog every few seconds that this computer is there, as long as the run gets on. It
    /// then does not act while, say, the encoder starts again; it does when this program hangs or is gone.
    private func keepWatchdogQuiet() {
        let (receiver, lastProgress, ended, shell) = (receiver, lastProgress, ended, adb.uninterrupted())
        Thread.detachNewThread {
            while (try? ended.sleep(Alive.every)) != nil {
                if receiver.presence != .nothing, ended.now - lastProgress.value <= Alive.progressWithin {
                    try? shell.keepWatchdogQuiet()
                }
            }
        }
    }

    /// For a program that has to end now (log-off, shutdown): one request to the watchdog on the goggles, which then
    /// does the whole stop by itself. Takes at most 3 s. Call it from a thread that `stream` does not run on.
    public func closeQuickly(because why: String) {
        let presence = receiver.presence
        guard presence != .nothing else { return emit(.log("\(why): nothing of ours runs on the goggles")) }
        let (shell, result, wait) = (adb.uninterrupted(), Locked(false), DispatchSemaphore(value: 0))
        Thread.detachNewThread {
            result.value = (try? shell.requestQuickStop(timeout: Alive.request)) ?? false
            wait.signal()
        }
        _ = wait.wait(timeout: .now() + Alive.close)
        if presence == .unguarded {
            emit(.log("\(why): no watchdog was running on the goggles yet as far as this PC knows; SELinux stays permissive "
                      + "until the goggles are switched off: switch them off and on"))
        } else if result.value {
            emit(.log("\(why): asked the goggles to return to their own state now"))
        } else {
            emit(.log("\(why): the goggles did not take the stop request; they return to their own state by themselves "
                      + "within about 20 s"))
        }
    }

    // MARK: - Problems

    private static func lost(_ cause: String) -> SessionProblem {
        SessionProblem(.gogglesLost, "The connection to the goggles ended (\(cause)). For the picture again: connect the "
                       + "goggles, switch them on and start again.")
    }

    private func problem(for failure: SetupFailure) throws -> SessionProblem {
        switch failure.kind {
        case .stoppedForSafety:
            return SessionProblem(.deploySafetyStop, "Setting up the receiver stopped for safety: \(failure.message)")
        case .firstFileRefused:
            return SessionProblem(.deployRefused, "Setting up the receiver stopped: the goggles refused the first file "
                                  + "this program copies (into /data/local/tmp); this run installed nothing. Read-only facts: "
                                  + failure.message)
        case .tinkerglass:
            return SessionProblem(.tinkerglass, failure.message)
        case .refused, .failed:
            if (try? adb.findGoggles()) == false { return Self.lost("they went away while the receiver was being set up") }
            return SessionProblem(.deployFailed, "Setting up the receiver in the goggles failed: \(failure.message)")
        }
    }

    private static func problem(for end: StreamEnd) -> SessionProblem {
        switch end {
        case .lost(let cause): lost(cause)
        case .pictureStopped:
            SessionProblem(.pictureStopped, "The goggles stopped showing the picture while this PC kept sending it. The "
                           + "program stops the stream so the goggles return to their own screen; if they do not, switch them "
                           + "off and on.")
        case .noPicture(let why): SessionProblem(.encodeFailed, "could not get a picture into the goggles (\(why))")
        case .sourceEnded:
            SessionProblem(.windowClosed, "The window you chose was closed. Choose another one and start again.")
        }
    }

    private static func uninstallRefused(_ summary: String) -> String {
        "Uninstall stopped: the goggles refused the first file this program copies, into /data/local/tmp.\n"
            + "  This run removed nothing from the goggles. Files of an earlier version, if any, are still in /vendor/natartos.\n"
            + "  Service mode stays on until you switch the goggles off.\n"
            + "  What the program read on the goggles: \(summary)"
    }
}
