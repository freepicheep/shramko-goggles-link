// Where the head looks. Ported from eyepiece-pc/vr360/view_math.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// Degrees. Yaw > 0: the head turns right; pitch > 0: it looks up; roll > 0: it tilts to the right shoulder.
public struct HeadAngles: Equatable, Sendable {
    public var yaw, pitch, roll: Double
    public init(yaw: Double = 0, pitch: Double = 0, roll: Double = 0) { (self.yaw, self.pitch, self.roll) = (yaw, pitch, roll) }
    var isNumber: Bool { yaw.isFinite && pitch.isFinite && roll.isFinite }
}

/// To [-180, 180).
func wrapped(_ degrees: Double) -> Double {
    let rest = (degrees + 180).truncatingRemainder(dividingBy: 360)
    return (rest < 0 ? rest + 360 : rest) - 180
}

func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
func degrees(_ radians: Double) -> Double { radians * 180 / .pi }

func smoothstep(_ x: Double) -> Double {
    let x = min(max(x, 0), 1)
    return x * x * (3 - 2 * x)
}

public struct Direction: Equatable, Sendable {
    public var x, y, z: Double
    public init(_ x: Double, _ y: Double, _ z: Double) { (self.x, self.y, self.z) = (x, y, z) }
    func dot(_ other: Direction) -> Double { x * other.x + y * other.y + z * other.z }
    var length: Double { dot(self).squareRoot() }
}

/// A rotation from the head to the world, by rows. x points right, y up, z forward.
public struct Rotation: Equatable, Sendable {
    public var rows: (Direction, Direction, Direction)
    public init(_ a: Direction, _ b: Direction, _ c: Direction) { rows = (a, b, c) }
    public static let none = Rotation(.init(1, 0, 0), .init(0, 1, 0), .init(0, 0, 1))

    /// Roll, then pitch, then yaw.
    public init(_ angles: HeadAngles) {
        let r = radians(angles.roll)
        self = Self.facing(yaw: radians(angles.yaw), pitch: radians(angles.pitch))
            * Rotation(.init(cos(r), sin(r), 0), .init(-sin(r), cos(r), 0), .init(0, 0, 1))
    }

    private static func facing(yaw: Double, pitch: Double) -> Rotation {
        let (cy, sy, cp, sp) = (cos(yaw), sin(yaw), cos(pitch), sin(pitch))
        return Rotation(.init(cy, -sy * sp, sy * cp), .init(0, cp, sp), .init(-sy, -cy * sp, cy * cp))
    }

    public static func == (a: Rotation, b: Rotation) -> Bool { a.rows == b.rows }

    var columns: (Direction, Direction, Direction) {
        (.init(rows.0.x, rows.1.x, rows.2.x), .init(rows.0.y, rows.1.y, rows.2.y), .init(rows.0.z, rows.1.z, rows.2.z))
    }
    /// Also the way back.
    var transposed: Rotation { Rotation(columns.0, columns.1, columns.2) }
    var forward: Direction { columns.2 }

    static func * (a: Rotation, b: Rotation) -> Rotation {
        let c = b.columns
        func row(_ r: Direction) -> Direction { .init(r.dot(c.0), r.dot(c.1), r.dot(c.2)) }
        return Rotation(row(a.rows.0), row(a.rows.1), row(a.rows.2))
    }
    static func * (a: Rotation, d: Direction) -> Direction { .init(a.rows.0.dot(d), a.rows.1.dot(d), a.rows.2.dot(d)) }

    /// The way back from `init(_: HeadAngles)`, with the pitch in -90...90. At straight up and down any yaw serves.
    var angles: HeadAngles { split(yaw: atan2(forward.x, forward.z)).angles }

    /// This rotation as angles with the given yaw (radians), and what they leave out.
    fileprivate func split(yaw: Double) -> (angles: HeadAngles, rest: Rotation) {
        let pitch = atan2(forward.y, hypot(forward.x, forward.z))
        let left = Self.facing(yaw: yaw, pitch: pitch).transposed * self
        let roll = atan2(left.rows.0.y - left.rows.1.x, left.rows.0.x + left.rows.1.y)
        let angles = HeadAngles(yaw: degrees(yaw), pitch: degrees(pitch), roll: degrees(roll))
        return (angles, Rotation(.init(roll: degrees(roll))).transposed * left)
    }
}

/// The goggles' angles read as one rotation.
///
/// Close to straight down or up their yaw and roll swing by about 150 degrees from one sample to the next while the
/// head barely moves. There the heading is taken from the top of the head instead, blended in from 60 degrees on, so
/// that it has no jump. `rest` is what these angles leave out of the true rotation; nil where nothing was changed.
struct SteadyHead: Equatable {
    var angles: HeadAngles
    var rest: Rotation?

    private static let blendFrom = 60.0, blendTo = 90.0
    /// For a head bent past straight down, where the two headings point opposite ways.
    private static let blendFromPast = 30.0, blendToPast = 64.0, upright = -0.5

    init(_ raw: HeadAngles) {
        (angles, rest) = (raw, nil)
        guard raw.isNumber, abs(raw.pitch) > Self.blendFromPast else { return }
        let head = Rotation(raw), forward = head.forward, sign = -forward.y
        let top = (x: sign * head.rows.0.y, z: sign * head.rows.2.y)
        let lengths = hypot(forward.x, forward.z) * hypot(top.x, top.z)
        let agreement = lengths > 1e-12 ? (forward.x * top.x + forward.z * top.z) / lengths : 1
        let weight = Self.weight(pitch: raw.pitch, agreement)
        guard weight > 0 else { return }
        let steady = head.split(yaw: atan2((1 - weight) * forward.x + weight * top.x, (1 - weight) * forward.z + weight * top.z))
        (angles, rest) = (steady.angles, steady.rest)
    }

    private static func weight(pitch: Double, _ agreement: Double) -> Double {
        let start = blendFrom - (blendFrom - blendFromPast) * smoothstep((upright - agreement) / (1 + upright))
        let end = blendTo - (blendTo - blendToPast) * pow((1 - agreement) / 2, 2)
        return smoothstep((abs(pitch) - start) / (end - start))
    }

    /// How much of the prediction to use: near straight down and up the steady yaw turns by the blend, not by the head.
    static func trustInPrediction(_ raw: HeadAngles) -> Double {
        guard raw.isNumber else { return 0 }
        let elevation = abs(degrees(asin(min(max(Rotation(raw).forward.y, -1), 1))))
        return 1 - smoothstep((elevation - 60) / 10)
    }
}
