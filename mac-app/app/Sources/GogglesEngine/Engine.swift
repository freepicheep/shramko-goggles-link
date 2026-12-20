import AppKit
import Foundation
import GogglesBridge
import GogglesDeploy
import struct GogglesLinkCore.StreamSettings
import GogglesPhone
import GogglesProtocol
import GogglesReceive
import GogglesSession
import GogglesStream
import GogglesUSB
import GogglesView
import IOKit.pwr_mgt

/// The program `gl-engine`: one run with the goggles, reported as JSON lines. Same arguments, events and exit codes
/// as backend/gl_backend.py, without Python, ffmpeg and libusb.
///
/// Stop: SIGINT, or the end of stdin with --watch-parent, is the checked stop (5-11 s, the goggles are back on
/// their own screen). SIGTERM and SIGHUP leave within 3 s: the watchdog on the goggles does the stop.
///
/// With a film or a screen fixed in space, lines on stdin are requests (`HeadCommand`).
///
/// GL_UPSTREAM names the folder with goggles-mods/dist, SHRAMKO_ADB the adb to use. The SHRAMKO_ options of the
/// Python for one device, the SELinux search, the receiver's timing log and the temperature limit work here too.
public enum Engine {
    private enum Exit { static let ok: Int32 = 0, problem: Int32 = 1, secondCopy: Int32 = 3, closed: Int32 = 130 }
    private static let opentrackPort: UInt16 = 4242
    /// From drawing a picture to seeing it, until it has been measured on the goggles: the Python's numbers.
    private static let filmDelay = 50.0, spaceDelay = 25.0
    /// An estimate: the film's, and one picture each for the page and the capture of its window.
    private static let webDelay = 70.0

    public static func main() -> Never {
        let environment = ProcessInfo.processInfo.environment
        let output = Output(journal: Output.journal(environment))
        // Apple's film player does nothing while the main thread is busy.
        let arguments = Array(CommandLine.arguments.dropFirst())
        let thread = Thread { exit(run(arguments, environment, output)) }
        (thread.name, thread.qualityOfService, thread.stackSize) = ("engine", .userInteractive, 8 << 20)
        // A window needs the whole event loop.
        let hasWindow = zip(arguments, arguments.dropFirst()).contains { $0 == ("--source", "web") }
        let needsCapture = (arguments.contains("run") && !zip(arguments, arguments.dropFirst()).contains {
            $0 == ("--source", "test") || $0 == ("--source", "phone")
        }) || arguments.contains("bridge")
        if hasWindow || needsCapture {
            MainActor.assumeIsolated {
                // gl-engine lives inside Contents/MacOS/ of the .app bundle: set the activation
                // policy *before* touching CoreGraphics/WindowServer, otherwise macOS bounces a
                // second "Shramko Goggles Link" icon in the Dock.
                _ = NSApplication.shared.setActivationPolicy(hasWindow ? .regular : .prohibited)
            }
            // A command-line tool has no connection to the window server until it asks for one.
            // Capturing a single window needs it and aborts without (CGS_REQUIRE_INIT).
            _ = CGMainDisplayID()
        }
        thread.start()
        if hasWindow { MainActor.assumeIsolated { NSApplication.shared.run() } }
        dispatchMain()
    }

    private static func run(_ arguments: [String], _ environment: [String: String], _ output: Output) -> Int32 {
        if let parsed = try? Request(arguments), case .receive(let recv) = parsed.command {
            return runReceive(recv, watchesParent: parsed.watchesParent, environment: environment)
        }
        let signal = StopSignal(), session = Locked<Session<MacUSB>?>(nil), head = Locked<(any HeadFollower)?>(nil)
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
            if request.watchesParent { watchParent(line: { HeadCommand(line: $0).map { head.value?.take($0) } }) { signal.request() } }
            try dispatch(request, environment, output, signal, session, head)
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
                                 _ current: Locked<Session<MacUSB>?>, _ head: Locked<(any HeadFollower)?>) throws {
        let files = ReceiverFiles(folder: receiverFolder(environment))
        func session(_ adb: any GogglesADB) -> Session<MacUSB> {
            Session(bus: MacUSB(), adb: adb, files: files, signal: signal, options: options(environment)) { output.report($0) }
        }
        if request.command == .detect { return try session(NoADB()).detect() }

        guard let lock = InstanceLock(environment) else {
            throw SessionProblem(.secondCopy, "Goggles Link is already running on this Mac.")
        }
        defer { withExtendedLifetime(lock) {} }
        if case .bridge(let bridge) = request.command {
            let awake = KeepAwake()
            defer { awake.end() }
            let capture = ScreenFeed(target: .display(bridge.display), framing: StreamSettings(), showsFrameRate: false)
            let source = MacPictureSource(capture, named: "screen")
            let opts = BridgeOptions(fps: bridge.fps, megabits: bridge.megabits, goggles2Consent: bridge.goggles2Consent)
            output.report(.state(.startingStream))
            let stats = try BridgeSession(bus: MacUSB(), signal: signal, options: opts, log: { output.log($0) }).stream(from: source)
            output.log("Bridge finished (\(stats.model.displayName), \(stats.framesSent) frames sent, \(stats.framesDropped) dropped).")
            output.report(.state(.stopped))
            return
        }
        let one = session(try adb(environment, signal))
        current.value = one
        switch request.command {
        case .detect, .bridge, .receive: break
        case .uninstall: try one.uninstall()
        case .run(let stream):
            stream.notes.forEach { output.log($0) }
            let source: any PictureSource
            let follower: (any HeadFollower)?
            if let phone = stream.phone {
                source = PhonePictureSource(
                    options: PhoneSourceOptions(
                        bindAddress: phone.bindAddress,
                        port: phone.port,
                        pairingCode: phone.pairingCode,
                        expectedFPS: phone.expectedFPS
                    ),
                    log: { output.log($0) }
                )
                follower = nil
            } else {
                // A file that cannot be shown is refused before anything happens on the goggles.
                let built = try Self.source(stream, log: { output.log($0) }, onClose: { signal.request() })
                source = built.0
                follower = built.1
            }
            head.value = follower
            let awake = KeepAwake()
            defer { awake.end() }
            let opentrack = OpentrackSender(port: opentrackPort)
            var streamOptions = StreamOptions()
            (streamOptions.fps, streamOptions.megabits) = (stream.fps, stream.megabits)
            try one.stream(from: source, options: streamOptions, pose: {
                opentrack?.send($0)
                follower?.turn($0)
            })
        }
    }

    /// And what wants to know where the head is.
    static func source(_ stream: Request.Stream, log: @escaping @Sendable (String) -> Void = { _ in },
                       onClose: @escaping @Sendable () -> Void = {}) throws(SessionProblem) -> (MacPictureSource, (any HeadFollower)?) {
        if let website = stream.website {
            let head = WebHead(website, predictMilliseconds: webDelay, log: log, onClose: onClose)
            return (MacPictureSource(head.feed, named: "web window"), head)
        }
        if let film = stream.film {
            do {
                let scene = try FilmScene(URL(fileURLWithPath: film.path), degreesAcross: film.degreesAcross)
                let feed = HeadFeed(scene, predictMilliseconds: filmDelay)
                return (MacPictureSource(feed, named: "film"), feed)
            } catch {
                throw SessionProblem(.filmRefused, error.text)
            }
        }
        guard let target = stream.target else { return (MacPictureSource(TestFeed(), named: "test"), nil) }
        let screen = ScreenFeed(target: target, framing: stream.framing, showsFrameRate: stream.showsFrameRate,
                                isForSpace: stream.space != nil)
        guard let space = stream.space else { return (MacPictureSource(screen, named: "screencapturekit"), nil) }
        let feed = HeadFeed(SpaceScene(screen, space), predictMilliseconds: spaceDelay)
        return (MacPictureSource(feed, named: "screencapturekit, fixed in space"), feed)
    }

    // MARK: - From the environment

    private static func receiverFolder(_ environment: [String: String]) -> URL {
        URL(fileURLWithPath: environment["GL_UPSTREAM"] ?? FileManager.default.currentDirectoryPath)
            .appendingPathComponent("goggles-mods/dist")
    }

    private static func options(_ environment: [String: String]) -> Session<MacUSB>.Options {
        .init(environment: environment, home: URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory()))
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

    /// The app keeps stdin open. When it ends the app is gone, and the goggles must not be left with a frozen picture.
    private static func watchParent(line: @escaping @Sendable (String) -> Void, _ isGone: @escaping @Sendable () -> Void) {
        Thread.detachNewThread {
            var byte: UInt8 = 0, text: [UInt8] = []
            while true {
                let count = read(STDIN_FILENO, &byte, 1)
                if count == 0 || count < 0 && errno != EINTR { return isGone() }
                guard count == 1 else { continue }
                if byte != UInt8(ascii: "\n") {
                    if text.count < 100 { text.append(byte) }
                } else {
                    line(String(decoding: text, as: UTF8.self))
                    text = []
                }
            }
        }
    }

    /// Native Swift Goggles -> Mac live receiver (`gl-engine receive`):
    /// writes 4-byte length-prefixed Annex-B H.264 units to stdout and JSON status lines to stderr.
    private static func runReceive(_ recv: Request.Receive, watchesParent: Bool, environment: [String: String]) -> Int32 {
        ignoreSignals()
        Foundation.signal(SIGUSR1, SIG_IGN)
        Foundation.signal(SIGUSR2, SIG_IGN)
        let stderrLock = NSLock()
        let emitStderr: @Sendable (String) -> Void = { line in
            stderrLock.withLock {
                try? FileHandle.standardError.write(contentsOf: Data((line + "\n").utf8))
            }
        }
        let emitLog: @Sendable (String) -> Void = { text in
            if let data = try? JSONSerialization.data(withJSONObject: ["v": 1, "event": "log", "level": "info", "text": text]),
               let json = String(data: data, encoding: .utf8) {
                emitStderr(json)
            }
        }
        guard let lock = InstanceLock(environment) else {
            var busy = ReceiveStatusSnapshot()
            busy.phase = .error
            busy.message = "busy"
            busy.detail = "Another Goggles Link session is using the goggles."
            emitStderr(busy.jsonLine())
            return Exit.secondCopy
        }
        defer { withExtendedLifetime(lock) {} }

        let folder = recv.folder.isEmpty ? ReceiveRecorder.defaultFolder() : URL(fileURLWithPath: recv.folder, isDirectory: true)
        let ffmpeg: String? = recv.ffmpeg.nonEmpty ?? environment["SHRAMKO_FFMPEG"]?.nonEmpty
        let relayURL: URL? = {
            if !recv.relay.isEmpty { return URL(fileURLWithPath: recv.relay) }
            if let env = environment["SHRAMKO_LVRELAY"]?.nonEmpty { return URL(fileURLWithPath: env) }
            let upstream = receiverFolder(environment).deletingLastPathComponent().deletingLastPathComponent()
            let bundled = upstream.appendingPathComponent("tools/goggles-recv/lvrelay/dist/ggl_lvrelay")
            return FileManager.default.isReadableFile(atPath: bundled.path) ? bundled : nil
        }()

        let signal = StopSignal()
        let source: any ReceiveSource
        if let relayURL, let adbInstance = try? adb(environment, signal), (try? adbInstance.findGoggles()) == true {
            emitLog("Using Goggles 3 ADB relay (ggl_lvrelay).")
            source = ADBLiveSource(adb: adbInstance, relayBinary: relayURL, log: emitLog)
        } else {
            emitLog("Using OTG/RNDIS UDP LiveView source (192.168.60.2:9003).")
            source = UDPLiveSource(log: emitLog)
        }

        let stdoutLock = NSLock()
        let session = ReceiveSession(
            source: source,
            ffmpeg: ffmpeg,
            folder: folder,
            record: recv.record,
            onUnit: { unit in
                stdoutLock.withLock {
                    try? FileHandle.standardOutput.write(contentsOf: ReceiveH264.frameUnit(unit))
                }
            },
            onStatus: { status in emitStderr(status.jsonLine()) },
            log: emitLog
        )

        let watchers = [
            onSignal(SIGINT) { session.stop() },
            onSignal(SIGTERM) { session.stop() },
            onSignal(SIGHUP) { session.stop() },
            onSignal(SIGUSR1) { session.setRecording(true) },
            onSignal(SIGUSR2) { session.setRecording(false) },
        ]
        defer { withExtendedLifetime(watchers) {} }
        if watchesParent {
            watchParent(line: { _ in }) { session.stop() }
        }

        let awake = KeepAwake()
        defer { awake.end() }
        session.start()
        _ = session.waitUntilFinished(timeoutSeconds: 86_400)
        return session.currentStatus().phase == .error ? Exit.problem : Exit.ok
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
