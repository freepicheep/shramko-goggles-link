// The program `goggles-link`: one run with the goggles, told in plain lines.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesAnalog
import GogglesBridge
import GogglesDeploy
import GogglesPhone
import GogglesProtocol
import GogglesReceive
import GogglesSession
import GogglesStream
import GogglesSupport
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
        let isRun = arguments.contains { ["run", "bridge", "phone", "receive", "uninstall", "restore-usb", "analog"].contains($0) }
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
            case .windows: listWindows(reporter)
            case .updateCheck:
                if request.noUpdateCheck || UpdateChecker.isSwitchedOff(arguments: arguments, environment: places.environment) {
                    reporter.say("Update check is disabled.")
                } else {
                    let status = UpdateChecker.checkOnce(force: true, log: reporter.log)
                    var state = UpdateChecker.loadState(from: UpdateChecker.defaultStateURL(environment: places.environment))
                    let decision = UpdateChecker.decide(feed: state.feed, state: &state, version: places.version)
                    if decision.lines.isEmpty {
                        reporter.say("Up to date (\(places.version), feed status: \(status)).")
                    } else {
                        for line in decision.lines { reporter.say(line) }
                    }
                }
            case .report:
                let preview = ProblemReportBuilder.buildPreview(
                    input: ProblemReportInput(
                        appVersion: places.version,
                        trigger: "user",
                        includedGroups: ReportGroup.defaultTicked,
                        pcSummary: "Screens: \(ScreenInfo.all().map(\.name).joined(separator: "; "))"
                    )
                )
                let destination = URL(fileURLWithPath: request.outputFile ?? "shramko-goggles-report.zip")
                try ProblemReportBuilder.writeZipArchive(preview, to: destination)
                reporter.say("Saved sanitized problem report ZIP to \(destination.path) (SHA-256: \(preview.sha256))")
            case .n3Report:
                reporter.say(N3Diagnostics.consentText)
                reporter.say(N3Diagnostics.manualInstructions)
                if let fw = request.n3Firmware {
                    if let ref = N3Diagnostics.pictureGateRefusal(firmware: fw) {
                        reporter.say("N3 picture gate: \(ref)")
                    } else {
                        reporter.say("N3 picture gate: firmware \(fw) is allowed.")
                    }
                    if let ref = N3Diagnostics.analogOneButtonRefusal(firmware: fw) {
                        reporter.say("N3 analog one-button: \(ref)")
                    } else {
                        reporter.say("N3 analog one-button: firmware \(fw) is allowed.")
                    }
                }
            case .receive:
                guard request.consentServiceMode else {
                    reporter.say(ReceiveConsent.summary)
                    throw Request.Problem(text: "receive requires --consent-service-mode to confirm Goggles 3 service-mode relay consent.")
                }
                let folder = request.receiveFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? ReceiveRecorder.defaultFolder()
                let source = UDPLiveSource(log: reporter.log)
                let session = ReceiveSession(
                    source: source,
                    ffmpeg: places.environment["SHRAMKO_FFMPEG"],
                    folder: folder,
                    record: request.receiveRecord,
                    onStatus: { status in
                        if request.sendsEvents {
                            reporter.say(status.jsonLine())
                        }
                    },
                    log: reporter.log
                )
                listen(to: request, stop: { session.stop() }, close: { session.stop() })
                session.start()
                _ = session.waitUntilFinished(timeoutSeconds: 86_400)
            case .analog:
                try AnalogCommand.run(
                    action: request.analogAction ?? .status,
                    acceptRisk: request.acceptRisk,
                    places: places,
                    bus: bus,
                    reporter: reporter
                )
            case .bridge:
                try dispatchBridge(request, places, bus, reporter)
            case .run, .phone, .uninstall, .detect, .restoreUSB:
                try dispatch(request, places, bus, reporter)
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
        } catch let bridgeErr as BridgeError {
            reporter.problem(SessionProblem(.internal, bridgeErr.text))
            return Exit.problem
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

    private static func listWindows(_ reporter: Reporter) {
        let windows = WindowInfo.all()
        if windows.isEmpty { reporter.say("Windows names no visible windows.") }
        for win in windows { reporter.say("\(win.id)   \(win.label)") }
    }

    private static func dispatchBridge<Bus: USBBus & Sendable>(
        _ request: Request,
        _ places: Places,
        _ bus: Bus,
        _ reporter: Reporter
    ) throws {
        #if os(Windows)
        guard let lock = InstanceLock() else { throw SessionProblem(.secondCopy, "Goggles Link is already running on this PC.") }
        defer { withExtendedLifetime(lock) {} }
        #endif
        guard let helper = places.helper else {
            throw SessionProblem(.encodeFailed, "\(Places.helperName) was not found next to this program. Build it with windows-native\\build.ps1.")
        }
        let source = CaptureHelper(program: helper, screen: request.screen, log: reporter.log)
        if let why = source.probe() {
            throw SessionProblem(.encodeFailed, "This PC's screen cannot be captured (\(why)). Nothing was done to the goggles.")
        }
        let signal = StopSignal()
        listen(to: request, stop: {
            if !signal.wasRequested { reporter.say("Stopping Virtual Flight bridge...") }
            signal.request()
        }, close: { signal.request() })
        #if os(Windows)
        KeepAwake.begin()
        defer { KeepAwake.end() }
        #endif
        let opts = BridgeOptions(
            fps: request.fps,
            megabits: request.megabits,
            goggles2Consent: request.goggles2Consent
        )
        reporter.report(.state(.startingStream))
        let stats = try BridgeSession(bus: bus, signal: signal, options: opts, log: reporter.log).stream(from: source)
        reporter.log("Bridge finished (\(stats.model.displayName), \(stats.framesSent) frames sent, \(stats.framesDropped) dropped).")
        reporter.report(.state(.stopped))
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
        if (request.command == .run || request.command == .phone),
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

        let source: any PictureSource
        if request.command == .phone {
            source = PhonePictureSource(
                options: PhoneSourceOptions(
                    bindAddress: request.phoneBind,
                    port: request.phonePort,
                    pairingCode: request.phoneCode,
                    expectedFPS: request.phoneFPS
                ),
                log: reporter.log
            )
        } else {
            guard let helper = places.helper else {
                throw SessionProblem(.encodeFailed, "\(Places.helperName) was not found next to this program. Build it with "
                                     + "windows-native\\build.ps1.")
            }
            let cap = CaptureHelper(program: helper, screen: request.screen, log: reporter.log)
            if let why = cap.probe() {
                throw SessionProblem(.encodeFailed, "This PC's screen cannot be captured (\(why)). Nothing was done to the goggles.")
            }
            source = cap
        }
        #if os(Windows)
        KeepAwake.begin()
        defer { KeepAwake.end() }
        #endif
        let opentrack = OpentrackSender(port: request.posePort)
        var stream = StreamOptions()
        (stream.fps, stream.megabits, stream.idleMinutes) = (request.fps, request.megabits, request.dimStillMinutes)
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
