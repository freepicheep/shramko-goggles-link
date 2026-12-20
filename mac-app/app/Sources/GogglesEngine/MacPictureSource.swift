import CoreMedia
import Foundation
import GogglesProtocol
import GogglesStream

/// Pictures of this Mac for the stream: a feed and Apple's encoder.
final class MacPictureSource: PictureSource {
    private struct Running {
        var encoder: Encoder
        /// What the encoder still has after `stop` goes nowhere.
        var isOpen: Locked<Bool>
    }

    let capture: String
    var encoder: String { Encoder.name }
    private let feed: any PictureFeed
    private let running = Locked<Running?>(nil)

    init(_ feed: any PictureFeed, named capture: String) { (self.feed, self.capture) = (feed, capture) }

    func start(fps: Int, megabits: Double, keyframeSeconds: Int, sink: PictureSink) throws {
        stop()
        let isOpen = Locked(true)
        let encoder = try Encoder(.init(fps: fps, megabits: megabits, keyframeSeconds: keyframeSeconds)) { unit, isKey in
            isOpen.with { if $0 { sink.deliver(unit, isKey: isKey) } }
        }
        running.value = Running(encoder: encoder, isOpen: isOpen)
        let fail: @Sendable (SourceFailure) -> Void = { failure in isOpen.with { if $0 { sink.fail(failure) } } }
        let shown = Locked(0)
        feed.start(fps: fps, show: { picture in
            guard isOpen.value else { return }
            // About once a second, to notice a picture that stands still.
            if shown.with({ n in defer { n += 1 }; return n % fps == 0 }), let small = Picture.thumbnail(of: picture) {
                sink.deliver(thumbnail: small)
            }
            do {
                try encoder.encode(picture, at: Picture.now())
            } catch {
                fail(error as? SourceFailure ?? SourceFailure("\(error)"))
            }
        }, fail: fail)
    }

    func requestKeyPicture() { running.value?.encoder.requestKeyPicture() }

    /// Waits for neither the capture nor the encoder: the goggles' own stop must not depend on them.
    func stop() {
        feed.stop()
        running.with {
            $0?.isOpen.value = false
            $0 = nil
        }
    }

    func stillPicture(saying text: String) -> [UInt8]? {
        let (made, isDone) = (Locked<[UInt8]?>(nil), DispatchSemaphore(value: 0))
        Thread.detachNewThread {
            defer { isDone.signal() }
            guard let picture = Picture.dark(saying: text),
                  let encoder = try? Encoder(.init(fps: 50, megabits: 10, keyframeSeconds: 1), deliver: { unit, isKey in
                      if isKey { made.value = unit }
                  }) else { return }
            try? encoder.encode(picture, at: Picture.now())
            encoder.finish()
        }
        return isDone.wait(timeout: .now() + 3) == .success ? made.value : nil
    }
}
