// Runs windows-native/sgl-capture-win.exe. Ported from eyepiece-pc/native_sender.py.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import GogglesStream

/// This PC's screen: the helper grabs it and encodes it on the graphics card, in a process of its own.
final class CaptureHelper: PictureSource {
    private static let statsEvery = 1000, quitTime = 1.0, probeTime = 15.0

    /// One helper process. It ends by itself when its stdin closes, so it never outlives this program.
    private final class Running: Sendable {
        let process: Process, input: FileHandle
        /// What it still has after `stop` goes nowhere.
        let isOpen = Locked(true)
        let lines = Locked(HelperLines())
        /// Commands go out here, so that a helper which no longer reads holds nobody up.
        let commands = DispatchQueue(label: "capture helper commands")

        init(_ process: Process, _ input: FileHandle) { (self.process, self.input) = (process, input) }

        func say(_ command: String) {
            commands.async { [input] in try? input.write(contentsOf: Data((command + "\n").utf8)) }
        }
    }

    let capture = "screen"
    let encoder = "sgl-capture-win"
    private let program: URL
    private let screen: Request.Screen
    private let log: @Sendable (String) -> Void
    private let running = Locked<Running?>(nil)

    init(program: URL, screen: Request.Screen, log: @escaping @Sendable (String) -> Void) {
        (self.program, self.screen, self.log) = (program, screen, log)
    }

    static func arguments(screen: Request.Screen, fps: Int, megabits: Double) -> [String] {
        ["--adapter", "\(screen.adapter)", "--output", "\(screen.output)", "--fps", "\(fps)",
         "--bitrate", "\(Int((megabits * 1_000_000).rounded()))",
         // Key pictures on request, and one a minute: each one is a twitch in the goggles.
         "--keyint", "0", "--width", "1920", "--height", "1080", "--vbv-frames", "2", "--ref-every", "1", "--encoder", "auto",
         // Goggles 3 draw the colour this far left of and above the brightness (windows-native/README.md, Colours).
         "--chroma-shift", "2.25,0.5", "--key-ms", "60000", "--control", "--stats-ms", "\(statsEvery)"]
    }

    /// Ten pictures of the screen, before anything is done to the goggles. nil when they came, else why not.
    func probe() -> String? {
        let process = Process(), errors = Pipe(), isDone = DispatchSemaphore(value: 0), text = Locked("")
        process.executableURL = program
        process.arguments = ["--adapter", "\(screen.adapter)", "--output", "\(screen.output)", "--fps", "100", "--probe"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        do { try process.run() } catch { return error.localizedDescription }
        let end = errors.fileHandleForReading
        Thread.detachNewThread {
            text.value = String(decoding: end.readDataToEndOfFile(), as: UTF8.self)
            isDone.signal()
        }
        guard isDone.wait(timeout: .now() + Self.probeTime) == .success else {
            process.terminate()
            return "no answer within \(Int(Self.probeTime)) s"
        }
        process.waitUntilExit()
        let lines = text.value.split(whereSeparator: \.isNewline).map(String.init)
        if process.terminationStatus == 0, lines.contains(where: { $0.contains("RESULT") }) { return nil }
        return lines.last { !$0.hasPrefix("RESULT") } ?? "exit code \(process.terminationStatus)"
    }

    func start(fps: Int, megabits: Double, keyframeSeconds: Int, sink: PictureSink) throws {
        stop()
        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = program
        process.arguments = Self.arguments(screen: screen, fps: fps, megabits: megabits)
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, errors)
        do { try process.run() } catch { throw SourceFailure("the capture helper did not start: \(error.localizedDescription)") }
        let new = Running(process, input.fileHandleForWriting)
        running.value = new

        let (log, linesEnded) = (log, DispatchSemaphore(value: 0))
        let errorsEnd = errors.fileHandleForReading, outputEnd = output.fileHandleForReading
        Thread.detachNewThread {
            var rest = Data()
            while case let data = errorsEnd.availableData, !data.isEmpty {
                rest += data
                while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                    let text = String(decoding: rest[..<end], as: UTF8.self)
                    rest = Data(rest[(end + 1)...])
                    switch new.lines.with({ $0.take(text) }) {
                    case .screen(let line, let hertz)?:
                        log(line)
                        if let hertz { new.isOpen.with { if $0 { sink.expect(fps: HelperLines.rate(fps: fps, hertz: hertz)) } } }
                    case .result(let line)?: log(line)
                    case .other?, nil: break
                    }
                }
            }
            linesEnded.signal()
        }
        Thread.detachNewThread {
            var records = HelperRecords(), why: String?
            while why == nil, case let data = outputEnd.availableData, !data.isEmpty {
                do {
                    for picture in try records.feed(data) {
                        new.isOpen.with { if $0 { sink.deliver(picture.data, isKey: picture.isKey) } }
                    }
                } catch {
                    why = "the capture helper sent something that is no picture"
                }
            }
            _ = linesEnded.wait(timeout: .now() + 1)
            let reason = why ?? new.lines.value.last ?? "the capture helper ended"
            new.isOpen.with { if $0 { sink.fail(SourceFailure(reason)) } }
        }
    }

    func requestKeyPicture() { running.value?.say("idr") }
    func keptUp() -> Bool? { running.value?.lines.with { $0.keptUp() } ?? true }

    /// Waits for nothing: the goggles' own stop must not depend on the helper.
    func stop() {
        guard let old = running.with({ now in defer { now = nil }; return now }) else { return }
        old.isOpen.value = false
        old.say("quit")
        old.commands.async { try? old.input.close() }
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.quitTime) {
            if old.process.isRunning { old.process.terminate() }
        }
    }

    /// The helper cannot draw one. The stream says so and pauses without a message.
    func stillPicture(saying text: String) -> [UInt8]? { nil }
}
