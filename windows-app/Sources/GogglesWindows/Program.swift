// The program `goggles-link`: one run with the goggles, told in plain lines.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesAnalog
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
        // This program with administrator rights, started by itself for one step.
        if let step = DriverStep(Array(CommandLine.arguments.dropFirst())) { exit(Int32(bitPattern: WindowsUSB.perform(step))) }
        let places = Places(environment: ProcessInfo.processInfo.environment, program: program)
        let path = program.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } }
        let code = run(Array(CommandLine.arguments.dropFirst()), places, on: WindowsUSB(program: path ?? ""))
        Console.restore()
        exit(code)
        #else
        print("goggles-link is the Windows program. On a Mac, use the app in mac-app.")
        exit(Exit.problem)
        #endif
    }

    static func run<Bus: USBBus & Sendable>(_ arguments: [String], _ places: Places, on bus: Bus) -> Int32 {
        let isRun = arguments.contains { ["run", "uninstall", "restore-usb", "analog"].contains($0) }
        let reporter = Reporter(sendsEvents: arguments.contains(Request.events),
                                journal: isRun ? Reporter.journal(places.environment) : nil)
        let code = run(arguments, places, bus, reporter)
        reporter.exit(code)
        return code
    }

    private static func run<Bus: USBBus & Sendable>(_ arguments: [String], _ places: Places, _ bus: Bus,
                                                    _ reporter: Reporter) -> Int32 {
        do {
            let request = try Request(arguments)
            switch request.command {
            case .help: reporter.say(Request.usage)
            case .screens: listScreens(reporter)
            case .analog:
                try AnalogCommand.run(
                    action: request.analogAction ?? .status,
                    acceptRisk: request.acceptRisk,
                    places: places,
                    bus: bus,
                    reporter: reporter
                )
            case .run, .uninstall, .detect, .restoreUSB: try dispatch(request, places, bus, reporter)
            }
            return Exit.ok
        } catch let problem as Request.Problem {
            reporter.problem(SessionProblem(.badOptions, problem.text))
            reporter.say("\n\(Request.usage)")
            return Exit.badOptions
        } catch is Interrupted {
            reporter.log("Stopped.")
            return Exit.ok
        } catch let problem as SessionProblem {
            reporter.problem(problem)
            return problem.code == .secondCopy ? Exit.secondCopy : Exit.problem
        } catch USBError.noDriver(let text) {
            reporter.problem(SessionProblem(.noDriver, text))
            return Exit.problem
        } catch {
            reporter.problem(SessionProblem(.internal, "\(error)"))
            return Exit.problem
        }
    }

    private static func listScreens(_ reporter: Reporter) {
        let screens = ScreenInfo.all()
        if screens.isEmpty { reporter.say("Windows names no screens.") }
        for screen in screens { reporter.say("--adapter \(screen.id.adapter) --output \(screen.id.output)   \(screen.name)") }
    }

    private static func dispatch<Bus: USBBus & Sendable>(_ request: Request, _ places: Places, _ bus: Bus,
                                                         _ reporter: Reporter) throws {
        let signal = StopSignal()
        let options = Session<Bus>.Options(environment: places.environment, home: FileManager.default.homeDirectoryForCurrentUser)
        if request.command == .detect {
            let none = ReceiverFiles(folder: URL(fileURLWithPath: "."))
            do {
                return try Session(bus: bus, adb: NoADB(), files: none, signal: signal, options: options, emit: reporter.report).detect()
            } catch USBError.noDriver(let text) {
                throw USBError.noDriver("\(text) \"goggles-link run\" sets the driver up.")
            }
        }
        #if os(Windows)
        guard let lock = InstanceLock() else { throw SessionProblem(.secondCopy, "Goggles Link is already running on this PC.") }
        defer { withExtendedLifetime(lock) {} }
        #endif
        if request.command == .restoreUSB {
            do {
                try bus.checkForAssistant()
            } catch USBError.assistantRuns(let text) {
                throw SessionProblem(.assistantOpen, text)
            }
            return try bus.restoreDriver(log: reporter.log)
        }
        if request.command == .run,
           let gate = PanelFacts.standalonePCScreenGate(environment: places.environment, bus: options.gogglesName) {
            throw SessionProblem(.tinkerglass, AnalogCommand.gateMessage(for: gate))
        }
        guard let folder = places.receiver else {
            throw SessionProblem(.deployFailed, "The receiver's files (goggles-mods\\dist) were not found next to this program.")
        }
        let adb: Adb
        do { adb = try Adb.locate(places.adb, signal: signal) } catch let missing as Adb.NotFound {
            throw SessionProblem(.adbMissing, "adb " + (missing.tried.isEmpty ? "was not found" : "does not run "
                + "(\(missing.tried.joined(separator: ", ")))") + ". Put adb.exe from Android's platform-tools on PATH, or its full "
                + "path in SHRAMKO_ADB.")
        }
        let session = Session(bus: bus, adb: adb, files: ReceiverFiles(folder: folder), signal: signal, options: options,
                              emit: reporter.report)
        listen(to: request, stop: {
            if !signal.wasRequested { reporter.say("Stopping. The goggles go back to their own screen; this takes a few seconds...") }
            signal.request()
        }, close: { session.closeQuickly(because: "the window was closed") })
        if request.command == .uninstall { return try session.uninstall() }

        guard let helper = places.helper else {
            throw SessionProblem(.encodeFailed, "\(Places.helperName) was not found next to this program. Build it with "
                                 + "windows-native\\build.ps1.")
        }
        let source = CaptureHelper(program: helper, screen: request.screen, log: reporter.log)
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
        reporter.say("Press Ctrl+C to stop.")
        try session.stream(from: source, options: stream, pose: { opentrack?.send($0) })
    }

    private static func listen(to request: Request, stop: @escaping @Sendable () -> Void, close: @escaping @Sendable () -> Void) {
        if request.sendsEvents {
            // Nothing is ever written to it. When it ends the window wants the stop, or is gone.
            Thread.detachNewThread {
                while case let data = FileHandle.standardInput.availableData, !data.isEmpty {}
                stop()
            }
        }
        #if os(Windows)
        Console.listen(stop: request.sendsEvents ? nil : stop, close: close)
        #endif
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
