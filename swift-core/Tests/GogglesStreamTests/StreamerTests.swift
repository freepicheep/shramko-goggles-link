import Foundation
import GogglesProtocol
import Testing
@testable import GogglesStream

/// Goggles that answer every picture as the receiver does, as long as `shows`.
final class FakeGoggles: ReceiverLink {
    struct State {
        var sent: [(type: UInt8, flags: UInt8, body: [UInt8])] = []
        var answers: [UInt8] = []
        var shows = true
        var dropped: UInt32 = 0
        var isClosed = false
        var fails: String?
    }

    let state = Locked(State())

    func send(_ bytes: [UInt8]) throws {
        try state.with { state in
            if let why = state.fails { throw LinkLost(why) }
            var at = 0
            while at < bytes.count {
                let length = (0..<4).reduce(0) { $0 | Int(bytes[at + 4 + $1]) << (8 * $1) }
                let body = Array(bytes[(at + 8)..<(at + 8 + length)])
                state.sent.append((bytes[at + 2], bytes[at + 3], body))
                if bytes[at + 2] == 0x01, state.shows { state.answers += Self.frame(dropped: state.dropped) }
                at += 8 + length
            }
        }
    }

    func receive() throws(LinkLost) -> [UInt8] {
        usleep(1000)
        let (data, isOver) = state.with { state in
            defer { state.answers = [] }
            return (state.answers, state.isClosed || state.fails != nil)
        }
        if isOver { throw LinkLost("connection closed") }
        return data
    }

    func close() { state.with { $0.isClosed = true } }

    func say(_ type: UInt8, _ body: [UInt8]) { state.with { $0.answers += Self.message(type, body) } }

    static func message(_ type: UInt8, _ body: [UInt8]) -> [UInt8] {
        [0x45, 0x50, type, 0] + (0..<4).map { UInt8(truncatingIfNeeded: body.count >> (8 * $0)) } + body
    }

    /// Received at 1000 us, shown at 13000 us: 12 ms.
    private static func frame(dropped: UInt32) -> [UInt8] {
        func bytes(_ value: UInt64, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        return message(0x84, bytes(1, 8) + bytes(1000, 8) + bytes(13000, 8) + bytes(2000, 4) + bytes(0, 4) + bytes(0, 4)
                       + bytes(UInt64(dropped), 4))
    }

    var types: [UInt8] { state.value.sent.map(\.type) }
    var pictures: [(isKey: Bool, data: [UInt8])] {
        state.value.sent.filter { $0.type == 1 }.map { ($0.flags == 1, Array($0.body.dropFirst(12))) }
    }
}

/// A source with a steady rate. Every picture is [key ? 5 : 1, number].
final class FakeSource: PictureSource {
    struct State {
        var starts: [(fps: Int, megabits: Double)] = []
        var keyRequests = 0
        var wantsKey = false
        var run = 0
        var failure: SourceFailure?
        var isSilent = false
        var size = 2
        var thumbnail: [UInt8]?
    }

    let state = Locked(State())
    let capture = "test", encoder = "fake"

    func start(fps: Int, megabits: Double, keyframeSeconds: Int, sink: PictureSink) throws {
        let run = state.with { state in
            state.starts.append((fps, megabits))
            state.run += 1
            return state.run
        }
        let state = state
        Thread.detachNewThread {
            var n = 0
            while true {
                let (now, isKey) = state.with { state in
                    defer { state.wantsKey = false }
                    return (state, n == 0 || state.wantsKey)
                }
                guard now.run == run else { return }
                if let failure = now.failure { return sink.fail(failure) }
                if let thumbnail = now.thumbnail { sink.deliver(thumbnail: thumbnail) }
                if !now.isSilent {
                    sink.deliver([isKey ? 5 : 1, UInt8(truncatingIfNeeded: n)] + [UInt8](repeating: 0, count: now.size - 2),
                                 isKey: isKey)
                }
                n += 1
                usleep(2000)
            }
        }
    }

    func requestKeyPicture() { state.with { ($0.keyRequests, $0.wantsKey) = ($0.keyRequests + 1, true) } }
    func stop() { state.with { $0.run += 1 } }
    func stillPicture(saying text: String) -> [UInt8]? { Array(text.utf8) }
}

@Suite("Streamer")
final class StreamerTests {
    let signal = StopSignal(), source = FakeSource()
    let goggles = Locked<[FakeGoggles]>([]), lines = Locked<[String]>([]), progress = Locked(0)
    let numbers = Locked<[StreamNumbers]>([]), poses = Locked<[Eyepiece.Pose]>([]), health = Locked("ok")
    var options = StreamOptions()

    private static var fast: Streamer.Timing {
        var timing = Streamer.Timing()
        timing.limits = .init(confirmedAfter: 10, stall: 0.3, answer: 0.05, blind: 0.4)
        (timing.window, timing.tick, timing.ping, timing.dark) = (0.1, 0.05, 0.05, 0.05)
        (timing.sourceStall, timing.sourceRestart, timing.quickRestart) = (0.3, 0.02, 0.02)
        (timing.back, timing.healthEvery) = (0.6, 0.02)
        return timing
    }

    /// Runs the stream; `script` acts from the side once the picture is confirmed.
    private func run(timing: Streamer.Timing = fast, prepare: @escaping @Sendable (Int, FakeGoggles) -> Void = { _, _ in },
                     _ script: @escaping @Sendable (StreamerTests) -> Void) -> (any Error)? {
        let (goggles, lines, numbers, poses, progress, health) = (goggles, lines, numbers, poses, progress, health)
        var hooks = Streamer.Hooks { line in lines.with { $0.append(line) } }
        hooks.numbers = { one in numbers.with { $0.append(one) } }
        hooks.pose = { pose in poses.with { $0.append(pose) } }
        hooks.progress = { progress.with { $0 += 1 } }
        hooks.health = { HealthReading(state: health.value, why: "71.0 C") }
        let started = Locked(false)
        nonisolated(unsafe) let me = self
        hooks.pictureShown = { _, _, _, _ in
            if started.with({ was in defer { was = true }; return was }) { return }
            Thread.detachNewThread { script(me) }
        }
        let streamer = Streamer(source: source, options: options, signal: signal, hooks: hooks, timing: timing) {
            let next = FakeGoggles()
            let n = goggles.with { all in all.append(next); return all.count }
            prepare(n, next)
            return next
        }
        // Nothing here may hang: a Stop after 20 s ends a test that went wrong.
        let signal = signal
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { signal.request() }
        do {
            try streamer.run()
            return nil
        } catch {
            return error
        }
    }

    private func wait(_ what: () -> Bool) {
        for _ in 0..<5000 where !what() { usleep(1000) }
    }

    @Test func aStreamFromStartToStop() {
        let end = run { me in
            me.goggles.value[0].say(0x81, [UInt8](repeating: 0, count: 24))
            me.wait { me.numbers.value.count > 2 && !me.poses.value.isEmpty }
            me.signal.request()
        }
        #expect(end is Interrupted)
        let goggles = goggles.value[0]
        // The stream is announced and head tracking asked for before anything else; then a key picture comes first.
        #expect(goggles.types.prefix(2) == [0x04, 0x03])
        #expect(goggles.state.value.sent[0].body == [0x80, 0x07, 0x38, 0x04, 0, 100, 0, 0])
        #expect(goggles.pictures.first?.isKey == true)
        #expect(goggles.types.contains(0x02))
        #expect(goggles.state.value.isClosed)
        #expect(numbers.value.last?.latencyP50 == 12 && numbers.value.last!.shownFPS > 0)
        #expect(poses.value.count == 1)
        // Nothing built on a missing picture ever went out: numbers grow by one, or a key picture follows.
        var last: UInt8?
        for picture in goggles.pictures {
            #expect(picture.isKey || last.map { $0 &+ 1 == picture.data[1] } == true)
            last = picture.data[1]
        }
    }

    @Test func heatShowsADarkPictureAndCoolingDoesNotBringItBackAtOnce() {
        let end = run { me in
            me.health.value = "stop"
            me.wait { me.goggles.value[0].pictures.filter { $0.data.starts(with: Array("Paused: goggles".utf8)) }.count > 2 }
            me.health.value = "ok"
            usleep(100_000)
            me.signal.request()
        }
        #expect(end is Interrupted)
        let last = goggles.value[0].pictures.suffix(3)
        #expect(last.allSatisfy { $0.isKey && $0.data.starts(with: Array("Paused: goggles".utf8)) })
        #expect(lines.value.contains("Pausing the picture: goggles report 71.0 C"))
    }

    @Test func aStillPictureIsDimmedAndComesBackWithAKeyPicture() {
        options.idleMinutes = 0.1 / 60
        source.state.with { $0.thumbnail = [10, 10] }
        let end = run { me in
            me.wait { me.lines.value.contains { $0.contains("dimming") } }
            me.source.state.with { ($0.keyRequests, $0.thumbnail) = (0, [10, 90]) }
            me.wait { me.lines.value.contains("The picture changed, resuming it.") }
            me.wait { me.source.state.value.keyRequests > 0 }
            usleep(20_000)
            me.signal.request()
        }
        #expect(end is Interrupted)
        let pictures = goggles.value[0].pictures
        let dark = pictures.lastIndex { $0.data.starts(with: Array("Paused: still".utf8)) }
        #expect(dark != nil && dark! + 1 < pictures.count && pictures[dark! + 1].isKey)
    }

    @Test func gogglesThatStopShowingGetOneMoreChance() {
        let end = run(prepare: { _, _ in }) { me in
            me.goggles.value[0].state.with { $0.shows = false }
            me.wait { me.lines.value.contains { $0.hasPrefix("picture back") } }
            me.goggles.value[1].state.with { $0.shows = false }
        }
        #expect(end as? StreamEnd == .pictureStopped)
        #expect(goggles.value.count == 2)
    }

    @Test func aRetryThatShowsNothingEndsTheStream() {
        let end = run(prepare: { n, goggles in goggles.state.with { $0.shows = n == 1 } }) { me in
            me.goggles.value[0].state.with { $0.shows = false }
        }
        #expect(end as? StreamEnd == .pictureStopped)
        #expect(goggles.value.count == 2)
    }

    @Test func aLostConnectionEndsTheStream() {
        let end = run { $0.goggles.value[0].state.with { $0.fails = "Broken pipe" } }
        // The sending or the receiving side notices first.
        #expect([.lost("Broken pipe"), .lost("connection closed")].contains(end as? StreamEnd))
        #expect(goggles.value.count == 1)
    }

    @Test func noPictureInTheGoggles() {
        options.fps = 50
        let end = run(prepare: { _, goggles in goggles.state.with { $0.shows = false } }) { _ in }
        #expect(end as? StreamEnd == .noPicture("the goggles received the pictures but showed none"))
    }

    @Test func aClosedWindowIsNotTriedAgain() {
        let end = run { $0.source.state.with { $0.failure = SourceFailure("closed", isFinal: true) } }
        #expect(end as? StreamEnd == .sourceEnded("closed"))
        #expect(source.state.value.starts.count == 1)
    }

    @Test func aSourceThatNeverStartsIsTriedThreeTimes() {
        source.state.with { $0.failure = SourceFailure("no permission") }
        #expect(run { _ in } as? StreamEnd == .noPicture("no permission"))
        #expect(source.state.value.starts.count == 3)
    }

    @Test func aSilentEncoderIsRestarted() {
        let end = run { me in
            me.source.state.with { $0.isSilent = true }
            me.wait { me.source.state.value.starts.count > 1 }
            me.source.state.with { $0.isSilent = false }
            me.signal.request()
        }
        #expect(end is Interrupted)
        #expect(lines.value.contains { $0.contains("no picture from the encoder") })
    }

    @Test func aPictureOverTheLimitIsNotSentAndLowersTheBitrate() {
        let end = run { me in
            me.source.state.with { $0.size = H264.largestPicture + 1 }
            me.wait { me.source.state.value.starts.count > 1 }
            me.source.state.with { $0.size = 2 }
            me.signal.request()
        }
        #expect(end is Interrupted)
        #expect(goggles.value.count == 1 && goggles.value[0].pictures.allSatisfy { $0.data.count <= H264.largestPicture })
        #expect(abs(source.state.value.starts[1].megabits - 27) < 1e-9)
        #expect(goggles.value[0].types.filter { $0 == 0x04 }.count >= 2)    // the goggles hear of the new encoder
    }

    @Test func aDropInTheGogglesAsksForAKeyPicture() {
        let end = run { me in
            me.source.state.with { $0.keyRequests = 0 }
            me.goggles.value[0].state.with { $0.dropped = 3 }
            me.wait { me.source.state.value.keyRequests > 0 }
            me.signal.request()
        }
        #expect(end is Interrupted)
        #expect(source.state.value.keyRequests >= 1)
    }
}

@Suite("Pieces of the stream")
struct PieceTests {
    @Test func accessUnits() {
        func unit(_ bytes: [UInt8], _ sets: [[UInt8]] = []) -> [UInt8]? {
            bytes.withUnsafeBytes { H264.accessUnit(lengthPrefixed: $0, lengthSize: 4, parameterSets: sets) }
        }
        let start: [UInt8] = [0, 0, 0, 1], delimiter: [UInt8] = [0, 0, 0, 1, 9, 0xF0]
        // The encoder's own delimiter (9) and filler (12) go; the rest stays as it is.
        #expect(unit([0, 0, 0, 2, 9, 0x10, 0, 0, 0, 3, 0x65, 1, 2, 0, 0, 0, 2, 12, 0xFF], [[0x67, 7], [0x68, 8]])
                == delimiter + start + [0x67, 7] + start + [0x68, 8] + start + [0x65, 1, 2])
        #expect(unit([0, 0, 0, 9, 1]) == nil)
        #expect(unit([0, 0, 0]) == nil)
        #expect(unit([0, 0, 0, 0]) == nil)
    }

    @Test func theGuardWantsFreshEvidence() {
        var guardian = PictureGuard(start: 0, fps: 100, limits: .init())
        #expect(guardian.check(sent: 40, shown: 30, isPaused: false, at: 1) == .confirmed)
        // A long gap in sending, then one picture: it had no time to be confirmed, so nothing is said yet.
        #expect(guardian.check(sent: 41, shown: 30, isPaused: false, at: 2) == nil)
        #expect(guardian.check(sent: 42, shown: 30, isPaused: false, at: 9) == nil)
        #expect(guardian.check(sent: 43, shown: 30, isPaused: false, at: 10.1) == .stopped)
        // Never while paused.
        #expect(guardian.check(sent: 99, shown: 30, isPaused: true, at: 60) == nil)
    }

    @Test func opentrackPacket() throws {
        // time, then yaw 1.5, pitch -2, roll 0 as floats
        let body: [UInt8] = [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xC0, 0x3F, 0, 0, 0, 0xC0, 0, 0, 0, 0, 1, 0, 0, 0]
        var reader = Eyepiece.Reader()
        guard case .pose(let pose) = try reader.feed(FakeGoggles.message(0x81, body)).first else {
            Issue.record("no pose")
            return
        }
        let packet = OpentrackSender.packet(pose)
        #expect(packet.count == 48)
        #expect(packet[24..<32] == [0, 0, 0, 0, 0, 0, 0xF8, 0x3F])
        #expect(packet[32..<40] == [0, 0, 0, 0, 0, 0, 0, 0xC0])
    }

    @Test func tcpLink() throws {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(server) }
        var address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = bind(server, $0, length)
                getsockname(server, $0, &length)
            }
        }
        listen(server, 1)
        let signal = StopSignal()
        let link = try TCPLink(port: UInt16(bigEndian: address.sin_port), signal: signal)
        let client = accept(server, nil, nil)
        try link.send([1, 2, 3])
        var buffer = [UInt8](repeating: 0, count: 8)
        #expect(read(client, &buffer, 8) == 3 && buffer.prefix(3) == [1, 2, 3])
        #expect(write(client, [7, 8] as [UInt8], 2) == 2)
        #expect(try link.receive() == [7, 8])
        #expect(try link.receive() == [])
        // The other side takes nothing: a Stop still gets through.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { signal.request() }
        #expect(throws: Interrupted.self) { try link.send([UInt8](repeating: 0, count: 64 << 20)) }
        close(client)
        #expect(throws: LinkLost.self) { while true { _ = try link.receive() } }
    }

    @Test func nobodyListens() {
        #expect(throws: LinkLost.self) { try TCPLink(port: 1, signal: StopSignal()) }
    }
}
