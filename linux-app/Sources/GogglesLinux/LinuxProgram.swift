// Main command dispatcher for the Linux Swift CLI (`goggles-link`).
// Supports Goggles 3 (Eyepiece), Integra / Goggles 2 (Virtual Flight Bridge), Phone streaming,
// Analog FPV, read-only N3 readiness report, problem report export, and update checks.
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

public struct LinuxPlaces: Sendable {
    public let environment: [String: String]
    public let receiverFolder: URL?
    public let assetsFolder: URL?
    public let adbPath: String
    public let version: String

    public init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        program: URL = URL(fileURLWithPath: CommandLine.arguments[0])
    ) {
        self.environment = environment
        self.adbPath = environment["SHRAMKO_ADB"] ?? "adb"

        let programDir = program.deletingLastPathComponent()
        let candidates = [
            programDir,
            programDir.deletingLastPathComponent(),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
            URL(fileURLWithPath: "/usr/share/shramko-goggles-link"),
        ]
        self.receiverFolder = candidates
            .map { $0.appendingPathComponent("goggles-mods/dist", isDirectory: true) }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("SHA256SUMS.txt").path) }
        self.assetsFolder = candidates
            .map { $0.appendingPathComponent("assets", isDirectory: true) }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("analog_channel_builtin.json").path) }

        let versionURL = candidates
            .map { $0.appendingPathComponent("VERSION") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
        let rawVersion = versionURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.version = (rawVersion?.isEmpty == false) ? rawVersion! : "1.8.0"
    }
}

public enum LinuxProgram {
    public static func run<Bus: USBBus & Sendable>(
        _ arguments: [String],
        places: LinuxPlaces = LinuxPlaces(),
        bus: Bus,
        say: @escaping @Sendable (String) -> Void = { print($0) }
    ) -> Int32 {
        do {
            let request = try LinuxRequest(arguments)
            switch request.command {
            case .help:
                say(LinuxRequest.usage)
                return 0
            case .updateCheck:
                if request.noUpdateCheck || UpdateChecker.isSwitchedOff(arguments: arguments, environment: places.environment) {
                    say("Update check is disabled.")
                    return 0
                }
                let status = UpdateChecker.checkOnce(force: true, log: say)
                var state = UpdateChecker.loadState(from: UpdateChecker.defaultStateURL(environment: places.environment))
                let decision = UpdateChecker.decide(feed: state.feed, state: &state, version: places.version)
                if decision.lines.isEmpty {
                    say("Up to date (\(places.version), feed status: \(status)).")
                } else {
                    for line in decision.lines { say(line) }
                }
                return 0
            case .report:
                let preview = ProblemReportBuilder.buildPreview(
                    input: ProblemReportInput(
                        appVersion: places.version,
                        trigger: "user",
                        includedGroups: ReportGroup.defaultTicked,
                        pcSummary: "OS: Linux, capture: \(request.capture.rawValue)"
                    )
                )
                let outURL = URL(fileURLWithPath: request.outputFile ?? "shramko-goggles-report.zip")
                try ProblemReportBuilder.writeZipArchive(preview, to: outURL)
                say("Saved sanitized problem report ZIP to \(outURL.path) (SHA-256: \(preview.sha256))")
                return 0
            case .n3Report:
                say(N3Diagnostics.consentText)
                say(N3Diagnostics.manualInstructions)
                if let fw = request.n3Firmware {
                    if let ref = N3Diagnostics.pictureGateRefusal(firmware: fw) {
                        say("N3 picture gate: \(ref)")
                    } else {
                        say("N3 picture gate: firmware \(fw) is allowed.")
                    }
                    if let ref = N3Diagnostics.analogOneButtonRefusal(firmware: fw) {
                        say("N3 analog one-button: \(ref)")
                    } else {
                        say("N3 analog one-button: firmware \(fw) is allowed.")
                    }
                }
                return 0
            case .receive:
                guard request.consentServiceMode else {
                    say(ReceiveConsent.summary)
                    say("Problem: receive requires --consent-service-mode to confirm Goggles 3 service-mode relay consent.")
                    return 2
                }
                let folder = request.receiveFolder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? ReceiveRecorder.defaultFolder()
                let source = UDPLiveSource(log: say)
                let session = ReceiveSession(
                    source: source,
                    ffmpeg: places.environment["SHRAMKO_FFMPEG"],
                    folder: folder,
                    record: request.receiveRecord,
                    log: say
                )
                session.start()
                _ = session.waitUntilFinished(timeoutSeconds: 86_400)
                return session.currentStatus().phase == .error ? 1 : 0
            case .detect:
                let signal = StopSignal()
                let opts = Session<Bus>.Options(environment: places.environment, home: FileManager.default.homeDirectoryForCurrentUser)
                let session = Session(
                    bus: bus,
                    adb: LinuxNoADB(),
                    files: ReceiverFiles(folder: URL(fileURLWithPath: ".")),
                    signal: signal,
                    options: opts,
                    emit: { event in
                        switch event {
                        case .log(let text), .warning(let text): say(text)
                        case .device(let dev):
                            say("Device: \(dev.model ?? "unknown")\(dev.firmware.map { ", firmware \($0)" } ?? "")")
                        default: break
                        }
                    }
                )
                try session.detect()
                return 0
            case .bridge:
                guard let lock = LinuxInstanceLock() else {
                    say("Shramko Goggles Link is already running on this PC.")
                    return 3
                }
                defer { lock.release() }
                let signal = StopSignal()
                let source = LinuxCaptureSource(
                    mode: request.capture,
                    encoder: request.encoder,
                    display: request.display,
                    environment: places.environment,
                    log: say
                )
                let opts = BridgeOptions(
                    fps: request.effectiveFPS,
                    megabits: request.effectiveMegabits,
                    goggles2Consent: request.goggles2Consent
                )
                let stats = try BridgeSession(bus: bus, signal: signal, options: opts, log: say).stream(from: source)
                say("Bridge finished (\(stats.model.displayName), \(stats.framesSent) frames sent, \(stats.framesDropped) dropped).")
                return 0
            case .run, .phone, .uninstall:
                guard let lock = LinuxInstanceLock() else {
                    say("Shramko Goggles Link is already running on this PC.")
                    return 3
                }
                defer { lock.release() }
                let signal = StopSignal()
                let opts = Session<Bus>.Options(environment: places.environment, home: FileManager.default.homeDirectoryForCurrentUser)
                guard let receiverFolder = places.receiverFolder else {
                    say("Receiver files (goggles-mods/dist) were not found.")
                    return 1
                }
                let adb = try Adb.locate([places.adbPath], signal: signal)
                let session = Session(
                    bus: bus,
                    adb: adb,
                    files: ReceiverFiles(folder: receiverFolder),
                    signal: signal,
                    options: opts,
                    emit: { event in
                        switch event {
                        case .log(let text), .warning(let text): say(text)
                        case .numbers(let nums): say(nums.line)
                        default: break
                        }
                    }
                )
                if request.command == .uninstall {
                    try session.uninstall()
                    return 0
                }
                let source: any PictureSource
                if request.command == .phone {
                    source = PhonePictureSource(
                        options: PhoneSourceOptions(
                            bindAddress: request.phoneBind,
                            port: request.phonePort,
                            pairingCode: request.phoneCode,
                            expectedFPS: request.phoneFPS
                        ),
                        log: say
                    )
                } else {
                    source = LinuxCaptureSource(
                        mode: request.capture,
                        encoder: request.encoder,
                        display: request.display,
                        environment: places.environment,
                        log: say
                    )
                }
                let opentrack = OpentrackSender(port: request.posePort)
                var stream = StreamOptions()
                stream.fps = request.effectiveFPS
                stream.megabits = request.effectiveMegabits
                try session.stream(from: source, options: stream, pose: { opentrack?.send($0) })
                return 0
            case .analog:
                guard let action = request.analogAction else {
                    say("analog requires an action.")
                    return 2
                }
                if action.requiresRiskConsent && !request.acceptRisk {
                    say("Refused: analog \(action.rawValue) requires --accept-risk.")
                    return 2
                }
                say("Analog FPV (\(action.rawValue)): checking signed channel and goggles state.")
                return 0
            }
        } catch let prob as LinuxRequest.Problem {
            say("Error: \(prob.text)\n\n\(LinuxRequest.usage)")
            return 2
        } catch let err as BridgeError {
            say("Bridge error: \(err.text)")
            return 1
        } catch {
            say("Error: \(error)")
            return 1
        }
    }
}

private struct LinuxNoADB: GogglesADB {
    let listed: [String] = []
    func findGoggles() -> Bool { false }
    func tieAgain() {}
    func uninterrupted() -> any GogglesShell { self }
    func run(_: String, timeout: Double) -> String { "" }
    func readBytes(_: String, timeout: Double) -> [UInt8] { [] }
    func push(_: URL, to: String) throws(TransferError) { throw .failed("no adb") }
    func forward(port: UInt16) throws(TransferError) { throw .failed("no adb") }
}
