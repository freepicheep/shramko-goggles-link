import Foundation
import GogglesDeploy
import GogglesProtocol
import GogglesSession
import GogglesStream
import GogglesUSB
import IOKit.pwr_mgt

/// The program `gl-engine`: one run with the goggles, reported as JSON lines. Same arguments, events and exit codes
/// as backend/gl_backend.py, without Python, ffmpeg and libusb.
///
/// Stop: SIGINT, or the end of stdin with --watch-parent, is the checked stop (5-11 s, the goggles are back on
/// their own screen). SIGTERM and SIGHUP leave within 3 s: the watchdog on the goggles does the stop.
///
/// GL_UPSTREAM names the folder with goggles-mods/dist, SHRAMKO_ADB the adb to use. The SHRAMKO_ options of the
/// Python for one device, the SELinux search, the receiver's timing log and the temperature limit work here too.
public enum Engine {
    private enum Exit { static let ok: Int32 = 0, problem: Int32 = 1, secondCopy: Int32 = 3, closed: Int32 = 130 }
    private static let opentrackPort: UInt16 = 4242

    public static func main() -> Never {
        let environment = ProcessInfo.processInfo.environment
        let output = Output(journal: Output.journal(environment))
        exit(run(Array(CommandLine.arguments.dropFirst()), environment, output))
    }

    private static func run(_ arguments: [String], _ environment: [String: String], _ output: Output) -> Int32 {
        let signal = StopSignal(), session = Locked<Session<MacUSB>?>(nil)
        ignoreSignals()
        let watch = [onSignal(SIGINT) { signal.request() },
                     onSignal(SIGTERM) { close(session.value, because: "signal SIGTERM") },
                     onSignal(SIGHUP) { close(session.value, because: "signal SIGHUP") }]
        defer { withExtendedLifetime(watch) {} }

        var code = Exit.ok
        do {
            let request = try Request(arguments)
            output.log("Engine started: \(request.command.name) (pid \(getpid())).")
            output.report(.state(.starting))
            if request.watchesParent { watchParent { signal.request() } }
            try dispatch(request, environment, output, signal, session)
        } catch is Interrupted {
            output.log("Stopped.")
        } catch let problem as SessionProblem {
            output.problem(problem)
            code = problem.code == .secondCopy ? Exit.secondCopy : Exit.problem
        } catch let problem as Request.Problem {
            output.problem(SessionProblem(.badOptions, problem.text))
            code = Exit.problem
        } catch {       // the app must always hear why, never see a silent end
            output.problem(SessionProblem(.internal, "\(error)"))
            code = Exit.problem
        }
        output.exit(code)
        return code
    }

    private static func dispatch(_ request: Request, _ environment: [String: String], _ output: Output, _ signal: StopSignal,
                                 _ current: Locked<Session<MacUSB>?>) throws {
        let files = ReceiverFiles(folder: receiverFolder(environment))
        func session(_ adb: any GogglesADB) -> Session<MacUSB> {
            Session(bus: MacUSB(), adb: adb, files: files, signal: signal, options: options(environment)) { output.report($0) }
        }
        if request.command == .detect { return try session(NoADB()).detect() }

        guard let lock = InstanceLock(environment) else {
            throw SessionProblem(.secondCopy, "Goggles Link is already running on this Mac.")
        }
        defer { withExtendedLifetime(lock) {} }
        let one = session(try adb(environment, signal))
        current.value = one
        switch request.command {
        case .detect: break
        case .uninstall: try one.uninstall()
        case .run(let stream):
            stream.notes.forEach { output.log($0) }
            let awake = KeepAwake()
            defer { awake.end() }
            let opentrack = OpentrackSender(port: opentrackPort)
            var streamOptions = StreamOptions()
            (streamOptions.fps, streamOptions.megabits) = (stream.fps, stream.megabits)
            try one.stream(from: source(stream), options: streamOptions, pose: { opentrack?.send($0) })
        }
    }

    static func source(_ stream: Request.Stream) -> MacPictureSource {
        guard let target = stream.target else { return MacPictureSource(TestFeed(), named: "test") }
        let feed = ScreenFeed(target: target, framing: stream.framing, showsFrameRate: stream.showsFrameRate)
        return MacPictureSource(feed, named: "screencapturekit")
    }

    // MARK: - From the environment

    private static func receiverFolder(_ environment: [String: String]) -> URL {
        URL(fileURLWithPath: environment["GL_UPSTREAM"] ?? FileManager.default.currentDirectoryPath)
            .appendingPathComponent("goggles-mods/dist")
    }

    private static func options(_ environment: [String: String]) -> Session<MacUSB>.Options {
        func text(_ name: String) -> String? {
            environment[name]?.trimmingCharacters(in: .whitespaces).nonEmpty
        }
        var options = Session<MacUSB>.Options()
        options.gogglesName = text("SHRAMKO_GOGGLES")
        options.healthLimit = text("SHRAMKO_HEALTH_STOP_C").flatMap(Double.init)
        options.receiver.alwaysSearches = environment["SHRAMKO_SELINUX_SCAN"]?.nonEmpty != nil
        options.receiver.logsMetrics = environment["SHRAMKO_RX_METRICS"] == "1"
        let home = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory())
        options.receiver.analogWasSeen = { analogWasSeen(home: home) }
        return options
    }

    /// Whether the Analog FPV panel of this computer ever saw the analog on goggles. A file that cannot be read
    /// counts as yes.
    static func analogWasSeen(home: URL) -> Bool {
        let state = home.appendingPathComponent("ShramkoGogglesLink/analog/panel-state.json")
        let data: Data
        do {
            data = try Data(contentsOf: state)
        } catch CocoaError.fileReadNoSuchFile {
            return false
        } catch {
            return true
        }
        guard let facts = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return true }
        return ["analog_seen", "keep", "try_up", "power_cycle_unknown", "keep_goggles", "power_cycle_goggles"].contains { name in
            switch facts[name] {
            case nil, is NSNull: false
            case let number as NSNumber: number != 0
            case let text as String: !text.isEmpty
            case let list as [Any]: !list.isEmpty
            case let map as [String: Any]: !map.isEmpty
            default: true
            }
        }
    }

    private static func adb(_ environment: [String: String], _ signal: StopSignal) throws -> Adb {
        let folders = ["/opt/homebrew/bin", "/usr/local/bin"] + (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let found = folders.map { $0 + "/adb" }.filter(FileManager.default.isExecutableFile)
        do {
            return try Adb.locate([environment["SHRAMKO_ADB"]].compactMap { $0?.nonEmpty } + found, signal: signal)
        } catch let missing as Adb.NotFound {
            let why = missing.tried.isEmpty ? "was not found" : "does not run (\(missing.tried.joined(separator: ", ")))"
            throw SessionProblem(.adbMissing, "adb \(why). Install it: brew install --cask android-platform-tools")
        }
    }

    // MARK: - Being stopped

    private static func ignoreSignals() {
        // A reader that went away shows up as a failed write. The others are answered by the sources below, also
        // when the parent ignored them. Programs started from here get the usual behaviour back.
        for number in [SIGPIPE, SIGINT, SIGTERM, SIGHUP] { Darwin.signal(number, SIG_IGN) }
    }

    private static func onSignal(_ number: Int32, _ body: @escaping @Sendable () -> Void) -> any DispatchSourceSignal {
        let source = DispatchSource.makeSignalSource(signal: number, queue: DispatchQueue(label: "signal \(number)"))
        source.setEventHandler(handler: body)
        source.resume()
        return source
    }

    private static func close(_ session: Session<MacUSB>?, because why: String) -> Never {
        session?.closeQuickly(because: why)
        exit(Exit.closed)
    }

    /// The app keeps stdin open and never writes to it. When it ends the app is gone, and the goggles must not be
    /// left with a frozen picture.
    private static func watchParent(_ isGone: @escaping @Sendable () -> Void) {
        Thread.detachNewThread {
            var byte: UInt8 = 0
            while true {
                let count = read(STDIN_FILENO, &byte, 1)
                if count == 0 || count < 0 && errno != EINTR { return isGone() }
            }
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// One copy per Mac, whichever program: the lock of orchestrator/instance_guard.py. The system frees it when the
/// process ends.
final class InstanceLock {
    private let file: Int32

    init?(_ environment: [String: String]) {
        let folder = ["TMPDIR", "TEMP", "TMP"].lazy.compactMap { environment[$0]?.nonEmpty }.first ?? "/tmp"
        // O_CLOEXEC: adb's server outlives this process and must not keep the lock.
        file = open(folder + "/shramko-goggles-link.lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o666)
        guard file >= 0 else { return nil }
        fchmod(file, 0o666)     // another user's later start must be able to open it too
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            close(file)
            return nil
        }
    }

    deinit { close(file) }
}

/// Neither the display nor the Mac goes to sleep while the goggles show it.
struct KeepAwake {
    private var assertions: [IOPMAssertionID] = []

    init() {
        for type in [kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertPreventUserIdleSystemSleep] {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "The screen is shown in the goggles" as CFString, &id) == kIOReturnSuccess {
                assertions.append(id)
            }
        }
    }

    func end() { assertions.forEach { IOPMAssertionRelease($0) } }
}

/// For `detect`, which only looks at USB.
private struct NoADB: GogglesADB {
    let listed: [String] = []
    func findGoggles() -> Bool { false }
    func tieAgain() {}
    func uninterrupted() -> any GogglesShell { self }
    func run(_: String, timeout: Double) -> String { "" }
    func readBytes(_: String, timeout: Double) -> [UInt8] { [] }
    func push(_: URL, to: String) throws(TransferError) { throw .failed("no adb") }
    func forward(port: UInt16) throws(TransferError) { throw .failed("no adb") }
}
