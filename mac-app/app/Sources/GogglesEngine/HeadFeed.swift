import CoreMedia
import Foundation
import GogglesProtocol
import GogglesStream
import GogglesView

/// Wants to know where the head is, and what the user asks for meanwhile.
protocol HeadFollower: Sendable {
    func turn(_ pose: Eyepiece.Pose)
    func take(_ command: HeadCommand)
}

/// What stands around the viewer.
protocol HeadScene: AnyObject, Sendable {
    func start(fps: Int, fail: @escaping @Sendable (SourceFailure) -> Void)
    /// Does not wait.
    func stop()
    /// The newest picture and how it stands in space, seen from this head. nil = nothing to show yet.
    /// - Parameter isTracked: false until the goggles have said where the head is.
    func look(from head: HeadAngles, isTracked: Bool, at seconds: Double) -> (picture: CVPixelBuffer, scene: HeadRenderer.Scene)?
    func take(_ command: HeadCommand)
}

/// What the app asks for while the goggles show something that follows the head. One line each on the engine's
/// standard input.
enum HeadCommand: Equatable {
    case recenter, play, pause, skip(Double), angle(Double), size(Double), curve(Double)

    init?(line: String) {
        let words = line.split(separator: " ")
        let value = words.count == 2 ? Double(words[1]).flatMap { $0.isFinite ? $0 : nil } : nil
        switch (words.first, value, words.count) {
        case ("recenter", _, 1): self = .recenter
        case ("play", _, 1): self = .play
        case ("pause", _, 1): self = .pause
        case ("skip", let seconds?, _): self = .skip(seconds)
        case ("angle", let degrees?, _): self = .angle(degrees)
        case ("size", let degrees?, _): self = .size(degrees)
        case ("curve", let curve?, _): self = .curve(curve)
        default: return nil
        }
    }
}

/// Pictures that follow the head. Each is drawn as soon as the goggles have said where the head is, at the latest
/// when its time has come: so the rate is steady and the pose as fresh as can be.
final class HeadFeed: PictureFeed, HeadFollower, @unchecked Sendable {       // everything that changes is behind `gate`
    private let scene: any HeadScene
    private let gate = NSCondition()
    private var view: HeadView
    private var poses = 0, run = 0

    /// - Parameter predictMilliseconds: from drawing a picture to seeing it.
    init(_ scene: any HeadScene, predictMilliseconds: Double) {
        (self.scene, view) = (scene, HeadView(predictMilliseconds: predictMilliseconds))
    }

    private static var now: Double { CMTimeGetSeconds(Picture.now()) }

    func turn(_ pose: Eyepiece.Pose) {
        gate.withLock {
            view.take(pose, at: Self.now)
            poses += 1
            gate.signal()
        }
    }

    func take(_ command: HeadCommand) {
        if command == .recenter { gate.withLock { view.recenter() } }
        scene.take(command)
    }

    func start(fps: Int, show: @escaping @Sendable (CVPixelBuffer) -> Void, fail: @escaping @Sendable (SourceFailure) -> Void) {
        let run = gate.withLock {
            self.run += 1
            return self.run
        }
        scene.start(fps: fps, fail: fail)
        let thread = Thread { [self] in
            do {
                let renderer = try HeadRenderer()
                var due = Self.now
                while let head = nextHead(run, &due, period: 1 / Double(fps)) {
                    autoreleasepool {
                        guard let seen = scene.look(from: head.angles, isTracked: head.isTracked, at: Self.now),
                              let picture = renderer.draw(seen.scene, from: seen.picture) else { return }
                        show(picture)
                    }
                }
            } catch {
                fail(error as? SourceFailure ?? SourceFailure("\(error)"))
            }
        }
        (thread.name, thread.qualityOfService) = ("head view", .userInteractive)
        thread.start()
    }

    func stop() {
        gate.withLock {
            run += 1
            gate.broadcast()
        }
        scene.stop()
    }

    /// Waits until the next picture should be drawn; nil when this run is over.
    private func nextHead(_ run: Int, _ due: inout Double, period: Double) -> (angles: HeadAngles, isTracked: Bool)? {
        gate.withLock {
            let before = poses
            while run == self.run {
                let now = Self.now
                if now >= due || (poses != before && now >= due - 0.9 * period) {
                    due = max(due + period, now)
                    return (view.view(at: now), poses > 0)
                }
                // With a pose in hand too early for this picture: wait for the moment it may be used.
                let until = poses != before ? due - 0.9 * period : due
                gate.wait(until: Date(timeIntervalSinceNow: until - now))
            }
            return nil
        }
    }
}

/// The captured screen, fixed in space. It is put where the head faces at the first pose, and again when asked for
/// or when the goggles were off the head and it was out of sight for a while.
final class SpaceScene: HeadScene {
    private struct State: @unchecked Sendable {     // the pictures are only read
        var screen: SpaceScreen
        var latest: CVPixelBuffer?
        var centre: HeadAngles?
        var lostSince: Double?
    }
    private let feed: any PictureFeed
    private let state: Locked<State>

    init(_ feed: any PictureFeed, _ screen: SpaceScreen) { (self.feed, state) = (feed, Locked(State(screen: screen))) }

    func start(fps: Int, fail: @escaping @Sendable (SourceFailure) -> Void) {
        feed.start(fps: fps, show: { [state] picture in state.with { $0.latest = picture } }, fail: fail)
    }

    func stop() {
        feed.stop()
        state.with { $0.latest = nil }
    }

    func take(_ command: HeadCommand) {
        state.with {
            switch command {
            case .recenter: $0.centre = nil
            case .size(let degrees): $0.screen = SpaceScreen(size: degrees, curve: $0.screen.curve)
            case .curve(let curve): $0.screen = SpaceScreen(size: $0.screen.size, curve: curve)
            case .play, .pause, .skip, .angle: break
            }
        }
    }

    func look(from head: HeadAngles, isTracked: Bool, at seconds: Double) -> (picture: CVPixelBuffer, scene: HeadRenderer.Scene)? {
        state.with { state in
            guard let picture = state.latest else { return nil }
            if state.centre == nil, isTracked { state.centre = head }
            let (width, height) = (Double(Picture.width), Double(Picture.height))
            let frame = state.screen.frame(head: head, centre: state.centre ?? head, outputWidth: width, outputHeight: height,
                                           shape: Double(CVPixelBufferGetWidth(picture)) / Double(CVPixelBufferGetHeight(picture)))
            if frame.isInSight(outputWidth: width, outputHeight: height) {
                state.lostSince = nil
            } else {
                let since = state.lostSince ?? seconds
                state.lostSince = since
                if seconds - since > SpaceScreen.lostAfter { (state.centre, state.lostSince) = (nil, nil) }
            }
            return (picture, .screen(frame))
        }
    }
}
