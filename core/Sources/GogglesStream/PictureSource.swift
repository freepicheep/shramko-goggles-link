// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import GogglesProtocol

/// What each platform brings: grabs the screen (or something else) and encodes it as H.264, 1920x1080, High
/// profile, no B-frames, one reference picture, a key picture on a fixed period.
public protocol PictureSource: AnyObject, Sendable {
    /// For the log and the app, like "screen" and "h264_videotoolbox".
    var capture: String { get }
    var encoder: String { get }

    /// Starts handing pictures to `sink`. Returns soon; what goes wrong later goes to the sink too.
    func start(fps: Int, megabits: Double, keyframeSeconds: Int, sink: PictureSink) throws
    /// The next picture should be a key picture.
    func requestKeyPicture()
    /// No picture reaches the sink after this returns.
    func stop()
    /// One dark key picture with this text on it.
    func stillPicture(saying text: String) -> [UInt8]?
    /// For a source that makes a picture only when the screen changes, where a low rate says nothing: whether it
    /// kept up since the last call. nil = pictures come at a steady rate, which is what counts.
    func keptUp() -> Bool?
}

extension PictureSource {
    public func keptUp() -> Bool? { nil }
}

/// Why a source gives no more pictures.
public struct SourceFailure: Error, Equatable, Sendable {
    public let text: String
    /// Starting it again cannot help: the chosen window was closed.
    public let isFinal: Bool

    public init(_ text: String, isFinal: Bool = false) { (self.text, self.isFinal) = (text, isFinal) }
}

/// Where a source delivers. Any thread may call it.
public final class PictureSink: Sendable {
    struct Arrivals {
        var queue: FreshQueue<[UInt8]>
        var failure: SourceFailure?
        /// Size of a picture over the limit, until the sender has dealt with it.
        var tooBig: Int?
        /// Nothing goes out before a key picture: at the start, and after one that was too big.
        var needsKey = true
        var thumbnail: [UInt8]?
    }

    let arrivals: Locked<Arrivals>
    private let signal: StopSignal

    public init(fps: Int, keyframeSeconds: Int, signal: StopSignal) {
        arrivals = Locked(Arrivals(queue: FreshQueue(fps: fps, keyframeSeconds: Double(keyframeSeconds), now: signal.now)))
        self.signal = signal
    }

    public func takeNext() -> (picture: [UInt8], isKey: Bool)? {
        let now = signal.now
        return arrivals.with { $0.queue.pick(at: now) }
    }

    public var failure: SourceFailure? {
        arrivals.with { $0.failure }
    }

    public var hasPending: Bool {
        arrivals.with { !$0.queue.isEmpty || $0.failure != nil }
    }

    public func deliver(_ picture: [UInt8], isKey: Bool) {
        let now = signal.now
        arrivals.with {
            if picture.count > H264.largestPicture {
                ($0.tooBig, $0.needsKey) = (picture.count, true)
            } else if isKey || !$0.needsKey {
                $0.needsKey = false
                $0.queue.put(picture, isKey: isKey, at: now)
            }
        }
        signal.wake()
    }

    /// 64 x 36 grey values of the picture, about once a second.
    public func deliver(thumbnail: [UInt8]) { arrivals.with { $0.thumbnail = thumbnail } }

    /// Pictures cannot come faster than this: the screen's own rate is below the stream's.
    public func expect(fps: Int) { arrivals.with { $0.queue.expect(fps: fps) } }

    public func fail(_ failure: SourceFailure) {
        arrivals.with { $0.failure = $0.failure ?? failure }
        signal.wake()
    }
}
