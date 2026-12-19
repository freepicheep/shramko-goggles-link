// The program `goggles-link`: one run with the goggles, told in plain lines.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesDeploy
import GogglesProtocol
import GogglesSession
import GogglesStream
import GogglesUSB

/// Ctrl+C is the checked stop: the goggles are back on their own screen when the program ends. When the window is closed or
/// Windows shuts down there is no time for that: the watchdog on the goggles then does the stop.
public enum Program {
    private enum Exit { static let ok: Int32 = 0, problem: Int32 = 1, badOptions: Int32 = 2, secondCopy: Int32 = 3 }

    public static func main() -> Never {
        #if os(Windows)
        Console.prepare()
        let program = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        let places = Places(environment: ProcessInfo.processInfo.environment, program: program)
        let code = run(Array(CommandLine.arguments.dropFirst()), places, on: WindowsUSB())
        Console.restore()
        exit(code)
        #else
        say("goggles-link is the Windows program. On a Mac, use the app in mac-app.")
        exit(Exit.problem)
        #endif
    }

    private static let output = Locked(FileHandle.standardOutput)

    static func say(_ text: String) {
        output.with { try? $0.write(contentsOf: Data((text + "\n").utf8)) }
    }

    static func run<Bus: USBBus & Sendable>(_ arguments: [String], _ places: Places, on bus: Bus) -> Int32 {
        do {
            let request = try Request(arguments)
            if request.command == .help {
                say(Request.usage)
            } else {
                try dispatch(request, places, bus)
            }
            return Exit.ok
        } catch let problem as Request.Problem {
            say("\(problem.text)\n\n\(Request.usage)")
            return Exit.badOptions
        } catch is Interrupted {
            say("Stopped.")
            return Exit.ok
        } catch let problem as SessionProblem {
            say("\nProblem: \(problem.text)")
            return problem.code == .secondCopy ? Exit.secondCopy : Exit.problem
        } catch USBError.noDriver(let text) {
            say("\nProblem: \(text)\nThis version does not install the driver: start the Shramko Goggles Link app for Windows "
                + "with these goggles once, it does.")
            return Exit.problem
        } catch {
            say("\nProblem: \(error)")
            return Exit.problem
        }
    }

    private static func dispatch<Bus: USBBus & Sendable>(_ request: Request, _ places: Places, _ bus: Bus) throws {
        let signal = StopSignal()
        let options = Session<Bus>.Options(environment: places.environment, home: FileManager.default.homeDirectoryForCurrentUser)
        if request.command == .detect {
            let none = ReceiverFiles(folder: URL(fileURLWithPath: "."))
            return try Session(bus: bus, adb: NoADB(), files: none, signal: signal, options: options, emit: show).detect()
        }
        #if os(Windows)
        guard let lock = InstanceLock() else { throw SessionProblem(.secondCopy, "Goggles Link is already running on this PC.") }
        defer { withExtendedLifetime(lock) {} }
        #endif
        guard let folder = places.receiver else {
            throw SessionProblem(.deployFailed, "The receiver's files (goggles-mods\\dist) were not found next to this program.")
        }
        let adb: Adb
        do { adb = try Adb.locate(places.adb, signal: signal) } catch let missing as Adb.NotFound {
            throw SessionProblem(.adbMissing, "adb " + (missing.tried.isEmpty ? "was not found" : "does not run "
                + "(\(missing.tried.joined(separator: ", ")))") + ". Put adb.exe from Android's platform-tools on PATH, or its full "
                + "path in SHRAMKO_ADB.")
        }
        let session = Session(bus: bus, adb: adb, files: ReceiverFiles(folder: folder), signal: signal, options: options, emit: show)
        #if os(Windows)
        Console.listen(stop: {
            if !signal.wasRequested { say("Stopping. The goggles go back to their own screen; this takes a few seconds...") }
            signal.request()
        }, close: { session.closeQuickly(because: "the window was closed") })
        #endif
        if request.command == .uninstall { return try session.uninstall() }

        guard let helper = places.helper else {
            throw SessionProblem(.encodeFailed, "\(Places.helperName) was not found next to this program. Build it with "
                                 + "windows-native\\build.ps1.")
        }
        let source = CaptureHelper(program: helper, screen: request.screen, log: say)
        if let why = source.probe() {
            throw SessionProblem(.encodeFailed, "This PC's screen cannot be captured (\(why)). Nothing was done to the goggles.")
        }
        #if os(Windows)
        KeepAwake.begin()
        defer { KeepAwake.end() }
        #endif
        let opentrack = OpentrackSender(port: request.posePort)
        var stream = StreamOptions()
        (stream.fps, stream.megabits) = (request.fps, request.megabits)
        say("Press Ctrl+C to stop.")
        try session.stream(from: source, options: stream, pose: { opentrack?.send($0) })
    }

    @Sendable static func show(_ event: SessionEvent) {
        if let line = line(for: event) { say(line) }
    }

    static func line(for event: SessionEvent) -> String? {
        switch event {
        case .log(let text): return text
        case .warning(let text): return "WARNING: \(text)"
        case .device(let device):
            guard device.isConnected else { return "No goggles are connected." }
            if device.isInServiceMode == true { return "Goggles in service mode are connected." }
            guard let model = device.model else { return "Goggles are connected, but they do not answer. Are they switched on?" }
            return "\(model), firmware \(device.firmware ?? "unknown")"
        case .picture(_, _, let fps, _): return "The goggles show the picture (up to \(fps) a second)."
        case .state(.waitingForUSB): return "Waiting for the goggles. Connect them by USB and switch them on."
        case .state(.done): return "Done. Switch the goggles off and on again."
        case .state, .numbers: return nil       // what matters of these is in the log too
        }
    }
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
