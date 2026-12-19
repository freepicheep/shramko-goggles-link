// From the goggles' poses to the direction a picture is drawn for. Ported from eyepiece-pc/vr360/pose_predict.py,
// view_math.py (Recenter) and player.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

/// Where the head will be in a moment: its turning speed over the last poses, smoothed.
struct PosePredictor {
    private static let history = 5
    private static let smoothing = 0.2, longest = 0.120, fastest = 300.0, longestGap = 0.1
    /// Degrees a second. Slower is the sensor's noise: the head is still.
    private static let still = 10.0

    private var past: [(time: Double, angles: [Double])] = []      // yaw and roll without their jumps at 180
    private var speed: [Double]?
    private var last: HeadAngles?

    mutating func push(_ angles: HeadAngles, at microseconds: UInt64) {
        let time = Double(microseconds) / 1_000_000
        if let before = past.last {
            guard time > before.time else { return }
            if time - before.time > Self.longestGap { self = PosePredictor() }
        }
        var values = [angles.yaw, angles.pitch, angles.roll]
        if let before = past.last {
            for axis in [0, 2] { values[axis] = before.angles[axis] + wrapped(values[axis] - before.angles[axis]) }
        }
        past.append((time, values))
        if past.count > Self.history { past.removeFirst() }
        last = HeadAngles(yaw: wrapped(angles.yaw), pitch: angles.pitch, roll: angles.roll)
        guard past.count == Self.history else { return }
        let now = (0..<3).map(slope)
        speed = speed.map { zip(now, $0).map { Self.smoothing * $0 + (1 - Self.smoothing) * $1 } }
            ?? now.map { abs($0) >= Self.still ? $0 : 0 }
    }

    /// Least squares.
    private func slope(_ axis: Int) -> Double {
        let count = Double(past.count)
        let time = past.reduce(0) { $0 + $1.time } / count, mean = past.reduce(0) { $0 + $1.angles[axis] } / count
        let spread = past.reduce(0) { $0 + pow($1.time - time, 2) }
        return spread > 0 ? past.reduce(0) { $0 + ($1.time - time) * ($1.angles[axis] - mean) } / spread : 0
    }

    func predict(_ milliseconds: Double) -> HeadAngles? {
        guard let last else { return nil }
        let ahead = min(max(milliseconds / 1000, 0), Self.longest)
        let turned = (speed ?? [0, 0, 0]).map { abs($0) < Self.still ? 0 : min(max($0, -Self.fastest), Self.fastest) * ahead }
        return HeadAngles(yaw: wrapped(last.yaw + turned[0]), pitch: min(max(last.pitch + turned[1], -90), 90),
                          roll: last.roll + turned[2])
    }
}

/// Where the front is: the way the head faces at the start, or when the user asks. Only the turn; up and down and the
/// tilt always follow gravity.
struct Front {
    /// Not taken from a head that looks further up or down than this, unless the user asks.
    private static let levelPitch = 60.0
    private var yaw: Double?
    private var isProvisional = false, isAsked = false

    mutating func reset() { (yaw, isAsked) = (nil, true) }

    mutating func view(of angles: HeadAngles, rest: Rotation?) -> HeadAngles {
        let isLevel = angles.pitch.isFinite && abs(angles.pitch) < Self.levelPitch
        if yaw == nil || (isProvisional && isLevel) {
            (yaw, isProvisional, isAsked) = (angles.yaw, !(isLevel || isAsked), false)
        }
        var view = angles
        view.yaw = wrapped(angles.yaw - (yaw ?? 0))
        guard angles.pitch.isFinite else { return view }
        view.pitch = min(max(angles.pitch, -90), 90)
        guard let rest else { return view }
        return (Rotation(view) * rest).angles
    }
}

/// The view for the next picture: the newest pose, moved ahead by the time the picture takes to the eye.
public struct HeadView: Sendable {
    /// An older pose is not moved ahead: the view stays where the head was last seen.
    private static let staleAfter = 0.1

    /// The time from drawing to the eye, in milliseconds.
    public var predictMilliseconds: Double
    /// Two: away from straight up and down the goggles' own numbers are the better ones to predict from.
    private var steady = PosePredictor(), raw = PosePredictor()
    private var front = Front()
    private var head: SteadyHead?
    private var lastRaw: HeadAngles?
    private var trust = 1.0, seenAt = 0.0

    public init(predictMilliseconds: Double) { self.predictMilliseconds = predictMilliseconds }

    /// What the head faces now becomes the front.
    public mutating func recenter() { front.reset() }

    /// The next film: its front is where the head faces then, as at the start.
    public mutating func startAgain() { front = Front() }

    /// - Parameter now: seconds, on the clock `view` uses.
    public mutating func take(_ pose: Eyepiece.Pose, at now: Double) {
        let angles = HeadAngles(yaw: Double(pose.yaw), pitch: Double(pose.pitch), roll: Double(pose.roll))
        guard angles.isNumber else { return }
        let head = SteadyHead(angles)
        trust = SteadyHead.trustInPrediction(angles)
        steady.push(head.angles, at: pose.time)
        if let lastRaw, abs(wrapped(angles.yaw - lastRaw.yaw)) > 90, abs(wrapped(angles.roll - lastRaw.roll)) > 90 {
            raw = PosePredictor()       // the numbers flipped, the head did not turn
        }
        raw.push(angles, at: pose.time)
        (self.head, lastRaw, seenAt) = (head, angles, now)
    }

    /// Straight ahead until the first pose.
    public mutating func view(at now: Double) -> HeadAngles {
        guard let head else { return HeadAngles() }
        var angles = head.angles
        let age = now - seenAt
        if predictMilliseconds > 0, age <= Self.staleAfter {
            let predictor = head.rest == nil ? raw : steady
            angles = predictor.predict((predictMilliseconds + age * 1000) * trust) ?? angles
        }
        return front.view(of: angles, rest: head.rest)
    }
}
