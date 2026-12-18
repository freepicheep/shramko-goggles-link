import CoreMedia
import Foundation
import GogglesLinkCore
import GogglesStream

/// Where pictures come from before they are encoded.
protocol PictureFeed: AnyObject, Sendable {
    /// Returns at once. `show` then gets `fps` pictures a second until `stop`; `fail` the reason when there are no more.
    func start(fps: Int, show: @escaping @Sendable (CVPixelBuffer) -> Void, fail: @escaping @Sendable (SourceFailure) -> Void)
    /// Does not wait.
    func stop()
}

/// A moving test picture: a grey ramp, a bar that crosses it every four seconds, and the number of the picture.
final class TestFeed: PictureFeed, @unchecked Sendable {     // everything is touched on `queue` only
    private let queue = DispatchQueue(label: "org.shramko.goggleslink.engine.test-picture", qos: .userInteractive)
    private var timer: DispatchSourceTimer?

    func start(fps: Int, show: @escaping @Sendable (CVPixelBuffer) -> Void,
               fail: @escaping @Sendable (SourceFailure) -> Void) {
        queue.async { [self] in
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            let barWidth = 80
            var number = 0
            timer.schedule(deadline: .now(), repeating: 1 / Double(fps), leeway: .milliseconds(1))
            timer.setEventHandler {
                guard let picture = Picture.blank() else { return fail(SourceFailure("no memory for a picture")) }
                Picture.write(to: picture) { luma, chroma in
                    let left = number % (4 * fps) * (Picture.width - barWidth) / (4 * fps)
                    for x in 0..<Picture.width { luma.bytes[x] = UInt8(16 + x * 160 / Picture.width) }
                    (luma.bytes + left).update(repeating: 235, count: barWidth)
                    for y in 1..<luma.rows {
                        (luma.bytes + y * luma.bytesPerRow).update(from: luma.bytes, count: Picture.width)
                    }
                    FrameStamp.draw(String(number), luma: luma, chroma: chroma)
                }
                number += 1
                show(picture)
            }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
        }
    }
}
