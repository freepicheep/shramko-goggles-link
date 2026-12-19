import Foundation
import GogglesProtocol
import GogglesStream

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
        Thread.sleep(forTimeInterval: 0.001)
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
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
    }

    func requestKeyPicture() { state.with { ($0.keyRequests, $0.wantsKey) = ($0.keyRequests + 1, true) } }
    func stop() { state.with { $0.run += 1 } }
    func stillPicture(saying text: String) -> [UInt8]? { Array(text.utf8) }
}
