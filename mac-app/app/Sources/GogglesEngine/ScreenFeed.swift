import CoreGraphics
import CoreMedia
import Foundation
import GogglesLinkCore
import GogglesStream
@preconcurrency import ScreenCaptureKit

/// Grabs a screen or a window with ScreenCaptureKit, already cut and scaled to the goggles' 1920x1080. The same
/// capture as gl-capture's, as part of this program: what goes wrong is reported, the process goes on.
///
/// ScreenCaptureKit only delivers a picture when the screen changed. The goggles need a steady rate, so a timer
/// shows the last picture again whenever a frame period passed without a new one. A window that is minimised or
/// hidden gives no pictures at all: then the goggles get black, because a pilot would take the last picture for a
/// live one (`PictureHold`).
final class ScreenFeed: NSObject, PictureFeed, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private static let queueDepth = 5
    /// How often the captured window is looked up in the system's window list.
    private static let windowPoll = 0.5
    /// That many looks in a row without the window, and it counts as closed.
    private static let missesUntilClosed = 2
    private static let windowClosed = SourceFailure(CaptureOptions.windowClosed, isFinal: true)

    private struct Running {
        var fps: Int
        var show: @Sendable (CVPixelBuffer) -> Void
        var fail: @Sendable (SourceFailure) -> Void
        var stream: SCStream?
        var paceTimer: DispatchSourceTimer?
        var timers: [DispatchSourceTimer] = []
        var pacer: FramePacer
        var latest: CVPixelBuffer?
        var sentThisSecond = 0, sentLastSecond = 0
        var secondBegan = CMTime.zero, lastNewAt = Picture.now()
        var isWindowAway = false, windowMisses = 0
    }

    private let target: CaptureOptions.Target
    private let framing: StreamSettings
    private let showsFrameRate: Bool
    private let isForSpace: Bool
    private let cutTop: Double
    private let queue = DispatchQueue(label: "org.shramko.goggleslink.engine.frames", qos: .userInteractive)
    // Touched on `queue` only:
    private var running: Running?
    private var run = 0
    private lazy var black = Picture.blank()

    /// - Parameter isForSpace: the picture hangs in space: in its own shape, without bars, and with more pixels than
    ///   the goggles have, because only a part of it is in sight.
    /// - Parameter cutTop: points at the top that are not shown: a window's title bar.
    init(target: CaptureOptions.Target, framing: StreamSettings, showsFrameRate: Bool, isForSpace: Bool = false,
         cutTop: Double = 0) {
        (self.target, self.framing, self.showsFrameRate) = (target, framing, showsFrameRate)
        (self.isForSpace, self.cutTop) = (isForSpace, cutTop)
    }

    func start(fps: Int, show: @escaping @Sendable (CVPixelBuffer) -> Void,
               fail: @escaping @Sendable (SourceFailure) -> Void) {
        queue.async { [self] in
            end()
            running = Running(fps: fps, show: show, fail: fail, pacer: FramePacer(fps: fps))
            let run = run
            Task {
                do {
                    let stream = try await open(fps: fps)
                    queue.async { self.began(stream, run) }
                } catch {
                    let failure = error as? SourceFailure ?? SourceFailure(error.localizedDescription)
                    queue.async { self.ended(run, failure) }
                }
            }
        }
    }

    func stop() { queue.async { self.end() } }

    // MARK: - On the queue

    private func end() {
        run += 1
        running?.paceTimer?.cancel()
        running?.timers.forEach { $0.cancel() }
        running?.stream?.stopCapture { _ in }
        running = nil
    }

    private func ended(_ which: Int, _ failure: SourceFailure) {
        guard which == run, let fail = running?.fail else { return }
        end()
        fail(failure)
    }

    private func began(_ stream: SCStream, _ which: Int) {
        guard which == run, let fps = running?.fps else { return stream.stopCapture { _ in } }
        running?.stream = stream
        if running?.paceTimer == nil {
            armPaceTimer(after: 1 / Double(fps))
        }
        guard case .window(let id) = target else { return }
        repeating(every: Self.windowPoll, after: 0, on: DispatchQueue(label: "org.shramko.goggleslink.engine.window", qos: .utility)) {
            [weak self] in
            let presence = WindowPresence.now(id)
            guard let self else { return }
            self.queue.async { self.note(presence, which) }
        }
    }

    private func repeating(every period: Double, after delay: Double, on queue: DispatchQueue,
                           _ body: @escaping @Sendable () -> Void) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + delay, repeating: period, leeway: .milliseconds(1))
        timer.setEventHandler(handler: body)
        timer.resume()
        running?.timers.append(timer)
    }

    private func armPaceTimer(after delay: Double) {
        guard running != nil else { return }
        let timer: DispatchSourceTimer
        if let existing = running?.paceTimer {
            timer = existing
        } else {
            let created = DispatchSource.makeTimerSource(queue: queue)
            created.setEventHandler { [weak self] in self?.paceTick() }
            created.resume()
            running?.paceTimer = created
            timer = created
        }
        timer.schedule(deadline: .now() + max(delay, 0.0001), repeating: .never, leeway: .microseconds(200))
    }

    private func paceTick() {
        guard var now = running else { return }
        let time = Picture.now()
        let action = now.pacer.tick(at: CMTimeGetSeconds(time), isWindowAway: now.isWindowAway,
                                    secondsWithoutNew: CMTimeGetSeconds(time - now.lastNewAt),
                                    hasPicture: now.latest != nil)
        running = now
        apply(action)
    }

    private func apply(_ action: FramePacer.Action) {
        switch action {
        case .sendLatest(let delay):
            armPaceTimer(after: delay)
            if let latest = running?.latest { send(latest, stamped: showsFrameRate) }
        case .sendBlack(let delay):
            armPaceTimer(after: delay)
            if let black { send(black, stamped: false) }
        case .wait(let delay):
            armPaceTimer(after: delay)
        }
    }

    private func note(_ presence: WindowPresence, _ which: Int) {
        guard which == run, let now = running else { return }
        let misses = presence == .closed ? now.windowMisses + 1 : 0
        running?.isWindowAway = presence != .onScreen
        running?.windowMisses = misses
        if misses >= Self.missesUntilClosed { ended(which, Self.windowClosed) }
    }

    private func send(_ picture: CVPixelBuffer, stamped: Bool) {
        guard var now = running else { return }
        let time = Picture.now()
        if CMTimeGetSeconds(time - now.secondBegan) >= 1 {
            (now.sentLastSecond, now.sentThisSecond, now.secondBegan) = (now.sentThisSecond, 0, time)
        }
        now.sentThisSecond += 1
        running = now
        if stamped {
            // A picture that cannot be opened for writing goes out without the text.
            Picture.write(to: picture) { FrameStamp.draw("\(now.sentLastSecond) FPS", luma: $0, chroma: $1) }
        }
        now.show(picture)
    }

    // MARK: - ScreenCaptureKit

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        // Called on `queue`. One of an earlier start may still come.
        guard type == .screen, sample.isValid, let picture = sample.imageBuffer, var now = running,
              now.stream == nil || now.stream === stream else { return }
        let time = Picture.now()
        now.latest = picture
        now.lastNewAt = time
        let action = now.pacer.arrived(at: CMTimeGetSeconds(time))
        running = now
        apply(action)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        let isClosed = if case .window(let id) = target { WindowPresence.now(id) == .closed } else { false }
        let failure = isClosed ? Self.windowClosed : SourceFailure("the capture stopped: \(error.localizedDescription)")
        queue.async { [self] in
            guard running?.stream === stream else { return }
            ended(run, failure)
        }
    }

    private func open(fps: Int) async throws -> SCStream {
        let (filter, size) = try await content()
        let stream = SCStream(filter: filter, configuration: configuration(PictureFrame(screen: .init(width: size.width, height: size.height - cutTop),
                                                                                  settings: framing), fps),
                              delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        do { try await stream.startCapture() } catch { throw Self.noAccess(error) }
        return stream
    }

    private static func noAccess(_ error: any Error) -> SourceFailure {
        SourceFailure("no access to the screen (Screen Recording permission?): \(error.localizedDescription)")
    }

    private func configuration(_ frame: PictureFrame, _ fps: Int) -> SCStreamConfiguration {
        func rect(_ r: PictureFrame.Rect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }
        let configuration = SCStreamConfiguration()
        let space = isForSpace ? Self.sizeInSpace(frame.visible) : nil
        (configuration.width, configuration.height) = space ?? (Picture.width, Picture.height)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        configuration.pixelFormat = Picture.format
        configuration.showsCursor = true
        configuration.queueDepth = Self.queueDepth
        configuration.scalesToFit = true
        configuration.backgroundColor = CGColor.black
        configuration.sourceRect = rect(frame.visible).offsetBy(dx: 0, dy: cutTop)
        configuration.destinationRect = space.map { CGRect(x: 0, y: 0, width: $0.0, height: $0.1) } ?? rect(frame.placement)
        return configuration
    }

    /// The shape of the shown part, at most 2560 x 1600, in even numbers.
    static func sizeInSpace(_ shown: PictureFrame.Rect) -> (Int, Int) {
        let scale = min(2560 / shown.width, 1600 / shown.height)
        return (max(2, Int(shown.width * scale / 2) * 2), max(2, Int(shown.height * scale / 2) * 2))
    }

    /// The thing to capture and its size in points (the unit of `sourceRect`).
    private func content() async throws -> (SCContentFilter, PictureFrame.Size) {
        let shareable: SCShareableContent
        do {
            shareable = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        } catch {
            throw Self.noAccess(error)
        }
        switch target {
        case .display(let index):
            guard let id = Self.activeDisplays().dropFirst(index).first,
                  let display = shareable.displays.first(where: { $0.displayID == id }) else {
                throw SourceFailure("screen \(index) is not connected")
            }
            return (SCContentFilter(display: display, excludingWindows: []),
                    .init(width: Double(display.width), height: Double(display.height)))
        case .window(let id):
            guard let window = shareable.windows.first(where: { $0.windowID == id }) else { throw Self.windowClosed }
            return (SCContentFilter(desktopIndependentWindow: window),
                    .init(width: window.frame.width, height: window.frame.height))
        }
    }

    /// Displays in the order the app numbers them.
    private static func activeDisplays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }
}
