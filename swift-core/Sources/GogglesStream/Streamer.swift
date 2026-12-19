// Sends the picture to the receiver in the goggles and keeps it going.
// Ported from eyepiece-pc/eyepiece_pc.py (session, _stream_one). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

public struct StreamOptions: Sendable {
    public var fps = 100
    public var megabits = 30.0
    public var keyframeSeconds = 1
    public var tracksHead = true
    /// 0 = never dim a picture that stands still.
    public var idleMinutes = 10.0
    public init() {}
}

/// The numbers of one 3 s window.
public struct StreamNumbers: Equatable, Sendable {
    public let sendFPS, shownFPS, latencyP50, latencyP95: Double
    public let line: String

    public init(sendFPS: Double, shownFPS: Double, latencyP50: Double, latencyP95: Double, line: String) {
        (self.sendFPS, self.shownFPS, self.latencyP50, self.latencyP95) = (sendFPS, shownFPS, latencyP50, latencyP95)
        self.line = line
    }
}

public struct HealthReading: Sendable {
    public let state: String, why: String
    public init(state: String, why: String) { (self.state, self.why) = (state, why) }
}

/// How a stream ended by itself.
public enum StreamEnd: Error, Equatable, Sendable {
    /// Cable, power, or the receiver is gone.
    case lost(String)
    /// The goggles stopped showing the picture, and connecting once more did not help.
    case pictureStopped
    /// No picture can be made here.
    case noPicture(String)
    /// The source ended for good: the chosen window was closed.
    case sourceEnded(String)
}

public final class Streamer: Sendable {
    public struct Hooks: Sendable {
        public var log: @Sendable (String) -> Void
        public var numbers: @Sendable (StreamNumbers) -> Void = { _ in }
        public var goggles: @Sendable (String) -> Void = { _ in }
        /// The goggles show the picture: capture, encoder, fps, pictures shown.
        public var pictureShown: @Sendable (String, String, Int, Int) -> Void = { _, _, _, _ in }
        /// The stream is alive. Without it the goggles' watchdog is no longer told to keep waiting.
        public var progress: @Sendable () -> Void = {}
        public var pose: @Sendable (Eyepiece.Pose) -> Void = { _ in }
        /// Reads the goggles' temperature and battery; runs on its own thread.
        public var health: (@Sendable () throws -> HealthReading)?
        public init(log: @escaping @Sendable (String) -> Void) { self.log = log }
    }

    struct Timing {
        var limits = PictureGuard.Limits()
        var window = 3.0, tick = 0.5, ping = 1.0, dark = 1.0
        var sourceStall = 5.0, sourceRestart = 1.0, quickRestart = 0.2
        /// The one retry has to bring the picture back within this time.
        var back = 10.0
        var healthEvery = 10.0
    }

    private static let shownForGoodStart = 30, quickFailures = 3
    private static let bigPictureShare = 0.9

    private let source: any PictureSource
    private let connect: @Sendable () throws -> any ReceiverLink
    private let options: StreamOptions
    private let signal: StopSignal
    private let hooks: Hooks
    private let timing: Timing

    public convenience init(source: any PictureSource, options: StreamOptions, signal: StopSignal, hooks: Hooks,
                            connect: @escaping @Sendable () throws -> any ReceiverLink) {
        self.init(source: source, options: options, signal: signal, hooks: hooks, timing: Timing(), connect: connect)
    }

    init(source: any PictureSource, options: StreamOptions, signal: StopSignal, hooks: Hooks, timing: Timing,
         connect: @escaping @Sendable () throws -> any ReceiverLink) {
        (self.source, self.options, self.signal) = (source, options, signal)
        (self.hooks, self.timing, self.connect) = (hooks, timing, connect)
    }

    // MARK: - The whole stream

    /// What outlives one connection.
    private struct Run {
        var fps: Int, megabits: Double
        var policy: StepPolicy
        var dim: IdleDim
        var retry = Retry.notYet
        var isRetrying: Bool { if case .running = retry { true } else { false } }
    }

    private enum Retry: Equatable {
        case notYet
        /// Connected again since this time because the picture had stopped.
        case running(since: Double)
        case worked
    }

    private enum SessionEnd {
        case lost(String), pictureStopped, notBack, blind
        case sourceFailed(String, shown: Int)
        case restart(String)
    }

    /// Streams until a Stop (`Interrupted`) or until it cannot go on (`StreamEnd`).
    public func run() throws {
        var run = Run(fps: options.fps, megabits: options.megabits,
                      policy: StepPolicy(fps: options.fps, megabits: options.megabits),
                      dim: IdleDim(minutes: options.idleMinutes))
        let health = HealthWatch(hooks: hooks, signal: signal, every: timing.healthEvery)
        defer { health.end() }
        let stills = Stills(hot: source.stillPicture(saying: Self.hotText),
                            idle: source.stillPicture(saying: Self.idleText))
        if stills.hot == nil { say("Could not make the pause picture; the picture will stop without a message when paused.") }
        say("Streaming with \(source.encoder) (\(source.capture)), \(run.fps) frames per second.")
        var quickFailures = 0
        while true {
            let end = try session(&run, health: health, stills: stills)
            if run.isRetrying { throw pictureDidNotComeBack(end) }
            switch end {
            case .lost(let cause):
                throw StreamEnd.lost(cause)
            case .pictureStopped, .notBack:
                guard run.retry == .notYet else { throw StreamEnd.pictureStopped }
                say("The goggles stopped showing the picture. Connecting once more to send them a fresh picture.")
                run.retry = .running(since: signal.now)
                try signal.sleep(timing.quickRestart)
            case .blind:
                throw StreamEnd.noPicture("the goggles received the pictures but showed none")
            case .restart(let why):
                say("Restarting the screen capture (\(why)).")
                try signal.sleep(timing.quickRestart)
            case .sourceFailed(let why, let shown):
                if shown >= Self.shownForGoodStart {
                    quickFailures = 0
                    say("Screen capture stopped (\(why)). Starting it again...")
                } else {
                    quickFailures += 1
                    say("Capture ended (\(why)).")
                    if quickFailures >= Self.quickFailures { throw StreamEnd.noPicture(why) }
                }
                try signal.sleep(timing.sourceRestart)
            }
        }
    }

    private func pictureDidNotComeBack(_ end: SessionEnd) -> StreamEnd {
        hooks.log("The picture did not come back after the retry (\(end)). Stopping the stream.")
        return .pictureStopped
    }

    private func say(_ line: String) {
        hooks.progress()
        hooks.log(line)
    }

    // MARK: - One connection

    /// What the goggles said, written by the receiving thread.
    private struct Answers {
        var shown = 0, dropped = 0
        var decodeMicroseconds: UInt32 = 0
        var lastShown: Double?
        var latencies: [(at: Double, milliseconds: Double)] = []
        var lost: String?
        var needsKey = false
    }

    private struct Stills { let hot, idle: [UInt8]? }
    static let hotText = "Paused: goggles too hot / battery low"
    static let idleText = "Paused: still picture - back when the screen changes"

    private func session(_ run: inout Run, health: HealthWatch, stills: Stills) throws -> SessionEnd {
        let link: any ReceiverLink
        do { link = try connect() } catch let error as LinkLost { return .lost(error.cause) }
        let answers = Locked(Answers())
        let reader = receive(from: link, into: answers)
        defer {
            link.close()
            reader.wait()
        }
        do {
            return try send(to: link, &run, answers, health, stills)
        } catch let error as LinkLost {
            return .lost(error.cause)
        }
    }

    private func send(to link: any ReceiverLink, _ run: inout Run, _ answers: Locked<Answers>, _ health: HealthWatch,
                      _ stills: Stills) throws -> SessionEnd {
        func announce() throws {
            try link.send(Eyepiece.stream(width: 1920, height: 1080, fps: UInt8(clamping: run.fps)))
        }
        func startSource() throws -> PictureSink {
            let sink = PictureSink(fps: run.fps, keyframeSeconds: options.keyframeSeconds, signal: signal)
            do {
                try source.start(fps: run.fps, megabits: run.megabits, keyframeSeconds: options.keyframeSeconds, sink: sink)
            } catch let failure as SourceFailure {
                sink.fail(failure)
            } catch {
                sink.fail(SourceFailure("\(error)"))
            }
            return sink
        }
        try announce()
        if options.tracksHead { try link.send(Eyepiece.control(.headTracking, 1)) }
        var sink = try startSource()
        defer { source.stop() }

        let start = signal.now
        run.policy.sessionStarted(at: start)
        var picture = PictureGuard(start: start, fps: run.fps, limits: timing.limits)
        var times = PresentationClock(), keys = KeyRequests()
        var count = Count(start: start)
        var isPaused = false, lastPing = -Double.infinity, lastDark = -Double.infinity
        var keyRequestsSeen = 0

        while true {
            var next: (picture: [UInt8], isKey: Bool)?
            _ = signal.wait(until: signal.now + timing.tick, graceAfterStop: 0) {
                if answers.value.lost != nil { return true }
                let now = signal.now
                return sink.arrivals.with { arrivals in
                    next = arrivals.queue.pick(at: now)
                    // A picture behind a request: the encoder must hear of it now, not after the tick.
                    return next != nil || arrivals.failure != nil || arrivals.tooBig != nil
                        || arrivals.queue.keyRequests != keyRequestsSeen
                }
            }
            try signal.check()
            if let cause = answers.value.lost { return .lost(cause) }
            let now = signal.now
            let state = sink.arrivals.with { arrivals in
                defer { (arrivals.thumbnail, arrivals.tooBig) = (nil, nil) }
                return (arrivals.failure, arrivals.tooBig, arrivals.thumbnail, arrivals.queue.keyRequests)
            }
            if let failure = state.0 {
                if failure.isFinal { throw StreamEnd.sourceEnded(failure.text) }
                return .sourceFailed(failure.text, shown: answers.value.shown)
            }
            if state.3 != keyRequestsSeen {
                keyRequestsSeen = state.3
                source.requestKeyPicture()
            }

            // Pauses: no video, one dark picture a second.
            if let thumbnail = state.2 { run.dim.see(thumbnail, at: now) }
            if let line = run.dim.update(at: now) { say(line) }
            let isHot = health.isPaused
            if isHot || run.dim.isPaused {
                isPaused = true
                sink.arrivals.with { $0.queue.hold(at: now) }
                next = nil
                if now - lastDark >= timing.dark, let still = isHot ? stills.hot : stills.idle ?? stills.hot {
                    try link.send(Eyepiece.video(still, pts: times.next(at: Self.microseconds(now)), isKey: true))
                    lastDark = now
                }
            } else if isPaused {
                isPaused = false
                source.requestKeyPicture()      // the picture comes back at once, not at the next key picture
                sink.arrivals.with { $0.queue.askedByCaller(at: now) }
            }

            if now - lastPing >= timing.ping {
                try link.send(Eyepiece.ping(at: Self.microseconds(now)))
                lastPing = now
            }
            if let next {
                try link.send(Eyepiece.video(next.picture, pts: times.next(at: Self.microseconds(now)), isKey: next.isKey))
                count.sent += 1
                count.keys += next.isKey ? 1 : 0
                count.bytes += next.picture.count
            }

            let heard = answers.with { answers in
                defer { answers.needsKey = false }
                return answers
            }
            let silent = next != nil && keys.pictureSent(lastShown: heard.lastShown, at: now)
            if silent || (heard.needsKey && keys.ask(at: now)) { source.requestKeyPicture() }

            // Does the picture arrive?
            switch picture.check(sent: count.sent, shown: heard.shown, isPaused: isPaused, at: now) {
            case .confirmed:
                run.policy.pictureConfirmed(at: now)
                if run.isRetrying {
                    run.retry = .worked
                    say("picture back: the goggles show the picture again")
                }
                hooks.progress()
                hooks.pictureShown(source.capture, source.encoder, run.fps, heard.shown)
            case .stopped:
                hooks.log("picture stopped: the goggles showed no new frame for \(decimal(timing.limits.stall, 0)) s while "
                          + "this computer kept sending")
                return .pictureStopped
            case .blind:
                return .blind
            case nil:
                break
            }
            if case .running(let since) = run.retry, now - since >= timing.back { return .notBack }

            // Does the source keep up?
            let queue = sink.arrivals.value.queue
            if !isPaused, now - queue.lastPut > timing.sourceStall {
                return .restart("no picture from the encoder for \(decimal(timing.sourceStall, 0)) s")
            }
            if queue.needsRestart(at: now) { return .restart("no key picture after dropping late ones") }
            var step: StepPolicy.Step?
            if let size = state.1 {
                step = run.policy.pictureWasTooBig(at: now)
                if step == nil { hooks.log("A picture of \(size) bytes is over the goggles' 1 MiB limit and was not sent.") }
            }
            if let window = count.closeWindow(after: timing.window, at: now, heard, queue, isPaused: isPaused, health: health.state) {
                hooks.numbers(window.numbers)
                if window.isProgress(isPaused: isPaused), !run.isRetrying { hooks.progress() }
                step = step ?? run.policy.judge(.init(sendFPS: window.numbers.sendFPS, lateDropped: queue.dropped,
                                                      isPaused: isPaused, keptUp: source.keptUp()), at: now)
            }
            if let step {
                // Only the encoder starts again; the connection stays and hears the new rate first.
                say("\(step.fps < run.fps || step.megabits < run.megabits ? "step-down" : "step-up"): \(run.fps) fps "
                    + "\(decimal(run.megabits, 1)) Mbit/s -> \(step.fps) fps \(decimal(step.megabits, 1)) Mbit/s (\(step.reason))")
                source.stop()
                (run.fps, run.megabits) = (step.fps, step.megabits)
                try announce()
                (sink, keyRequestsSeen) = (try startSource(), 0)
            }
        }
    }

    static func microseconds(_ seconds: Double) -> UInt64 { UInt64(seconds * 1_000_000) }

    // MARK: - The other direction

    private func receive(from link: any ReceiverLink, into answers: Locked<Answers>) -> DispatchSemaphore {
        let ended = DispatchSemaphore(value: 0)
        let (hooks, signal) = (hooks, signal)
        Thread.detachNewThread {
            var reader = Eyepiece.Reader()
            do {
                while true {
                    for event in try reader.feed(try link.receive()) { Self.take(event, answers, hooks, at: signal.now) }
                }
            } catch {
                let cause = (error as? LinkLost)?.cause ?? "this program could not read what the receiver sent (\(error))"
                answers.with { $0.lost = cause }
            }
            signal.wake()
            ended.signal()
        }
        return ended
    }

    private static func take(_ event: Eyepiece.Event, _ answers: Locked<Answers>, _ hooks: Hooks, at now: Double) {
        switch event {
        case .pose(let pose):
            hooks.pose(pose)
        case .frame(let frame):
            answers.with {
                $0.shown += 1
                // It dropped pictures, so it needs a key picture.
                if Int(frame.dropped) > $0.dropped { $0.needsKey = true }
                $0.dropped = Int(frame.dropped)
                $0.decodeMicroseconds = frame.decodeMicroseconds
                $0.lastShown = now
                $0.latencies.append((now, (Double(frame.shown) - Double(frame.received)) / 1000))
                if $0.latencies.count > 1000 { $0.latencies.removeFirst(500) }
            }
        case .log(let text):
            let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if KeyRequests.isNeeded(after: line) { answers.with { $0.needsKey = true } }
            hooks.goggles(line)
        case .pong, .info, .other:
            break
        }
    }

    // MARK: - Numbers

    private struct Window {
        let numbers: StreamNumbers
        let shownGrew: Bool
        /// A picture that stands still is not progress (#76), unless it is meant to.
        func isProgress(isPaused: Bool) -> Bool { shownGrew || isPaused }
    }

    private struct Count {
        let start: Double
        var sent = 0, keys = 0, bytes = 0
        private var windowStart: Double
        private var sentBefore = 0, shownBefore = 0

        init(start: Double) { (self.start, windowStart) = (start, start) }

        mutating func closeWindow(after seconds: Double, at now: Double, _ heard: Answers, _ queue: FreshQueue<[UInt8]>,
                                  isPaused: Bool, health: String?) -> Window? {
            let length = now - windowStart
            guard length >= seconds else { return nil }
            let latencies = heard.latencies.filter { $0.at >= now - seconds }.map(\.milliseconds).sorted()
            func percentile(_ share: Double) -> Double {
                latencies.isEmpty ? 0 : latencies[min(latencies.count - 1, Int(share * Double(latencies.count)))]
            }
            let sendFPS = Double(sent - sentBefore) / length, shownFPS = Double(latencies.count) / seconds
            let line = "send \(decimal(Double(sent) / max(now - start, 1e-6), 1)) fps avg | "
                + "\(decimal(Double(bytes) * 8 / length / 1_000_000, 1)) Mbit/s | keys \(keys) | late-dropped \(queue.dropped) | "
                + "shown \(heard.shown) dropped \(heard.dropped) decode \(heard.decodeMicroseconds)us | "
                + "send \(decimal(sendFPS, 1)) fps | lat p50 \(decimal(percentile(0.5), 1)) p95 \(decimal(percentile(0.95), 1)) ms | "
                + "shown \(decimal(shownFPS, 1)) fps | paused \(isPaused)" + (health.map { " | health \($0)" } ?? "")
            let window = Window(numbers: StreamNumbers(sendFPS: sendFPS, shownFPS: shownFPS, latencyP50: percentile(0.5),
                                                       latencyP95: percentile(0.95), line: line),
                                shownGrew: heard.shown > shownBefore)
            (windowStart, sentBefore, shownBefore, bytes) = (now, sent, heard.shown, 0)
            return window
        }
    }
}

/// Reads the goggles' temperature and battery every few seconds on a thread of its own.
private final class HealthWatch: Sendable {
    private let pause = Locked(HealthPause())
    private let end_ = StopSignal()
    private let isReading: Bool

    init(hooks: Streamer.Hooks, signal: StopSignal, every seconds: Double) {
        isReading = hooks.health != nil
        guard let read = hooks.health else { return }
        let (pause, end) = (pause, end_)
        Thread.detachNewThread {
            while !end.wasRequested {
                var state = HealthPause.State.unknown, why = ""
                do {
                    let reading = try read()
                    (state, why) = (HealthPause.State(rawValue: reading.state) ?? .unknown, reading.why)
                } catch {
                    why = "health probe failed: \(error)"
                }
                if end.wasRequested { return }
                if let line = pause.with({ $0.take(state, why: why, at: end.now) }) { hooks.log(line) }
                try? end.sleep(seconds)
            }
        }
    }

    var isPaused: Bool { pause.value.isPaused }
    var state: String? { isReading ? pause.value.state.rawValue : nil }
    func end() { end_.request() }
}
