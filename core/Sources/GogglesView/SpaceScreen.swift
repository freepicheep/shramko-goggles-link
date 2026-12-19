// A screen that stays where it is while the head turns. Ported from eyepiece-pc/world_screen.py, written for the Mac
// by Zeyphers (github.com/Zeyphers/shramko-goggles-link-macos). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// Seen from the middle of the world, one unit in front of it.
public struct SpaceScreen: Equatable, Sendable {
    /// Degrees across, and how far it bends around the viewer: 0 = flat, 1 = a cylinder with the viewer in its middle.
    public static let sizes: ClosedRange<Double> = 10...120, curves: ClosedRange<Double> = 0...1
    /// The diagonal angle of the Goggles 3's own picture.
    static let gogglesAngle = 44.0
    /// Out of sight this long, the goggles were off the head: the screen comes back in front of it.
    public static let lostAfter = 3.0

    public var size, curve: Double
    public init(size: Double = 52, curve: Double = 0.1) {
        self.size = min(max(size, Self.sizes.lowerBound), Self.sizes.upperBound)
        self.curve = min(max(curve, Self.curves.lowerBound), Self.curves.upperBound)
    }

    /// What the sum for one picture needs. `turn` goes from the head to the screen's own world.
    public struct Frame: Equatable, Sendable {
        public let turn: Rotation
        /// Pixels of the output per unit at distance 1.
        public let focal: Double
        /// Width and height of the screen.
        public let width, height: Double
        /// Radius of the bend; 0 = flat.
        public let radius: Double
    }

    /// - Parameters:
    ///   - centre: what the head faced when the screen was put there.
    ///   - shape: width by height of the shown picture.
    public func frame(head: HeadAngles, centre: HeadAngles, outputWidth: Double, outputHeight: Double, shape: Double) -> Frame {
        let width = 2 * tan(radians(size) / 2)
        return Frame(turn: Rotation(centre).transposed * Rotation(head),
                     focal: hypot(outputWidth, outputHeight) / 2 / tan(radians(Self.gogglesAngle) / 2),
                     width: width, height: width / shape, radius: curve < 1e-3 ? 0 : 1 / curve)
    }
}

extension SpaceScreen.Frame {
    /// Where on the screen (0...1 from the top left; outside = past its edge) this point of the output is.
    public func source(ofX x: Double, y: Double, outputWidth: Double, outputHeight: Double) -> (u: Double, v: Double)? {
        let ray = turn * Direction((x - outputWidth / 2) / focal, (outputHeight / 2 - y) / focal, 1)
        var (across, up) = (0.0, 0.0)
        if radius == 0 {
            guard ray.z >= 0.05 * ray.length else { return nil }
            (across, up) = (ray.x / ray.z, ray.y / ray.z)
        } else {
            // The axis of the cylinder stands at z = 1 - radius.
            let axis = 1 - radius
            let a = ray.x * ray.x + ray.z * ray.z, b = ray.z * axis
            let inside = b * b - a * (axis * axis - radius * radius)
            guard inside >= 0, a > 1e-9 else { return nil }
            let t = (b + inside.squareRoot()) / a
            let angle = atan2(t * ray.x, t * ray.z - axis)
            guard abs(angle) <= 2.5 else { return nil }
            (across, up) = (radius * angle, t * ray.y)
        }
        return (across / width + 0.5, 0.5 - up / height)
    }

    /// Whether any of it is in sight.
    public func isInSight(outputWidth: Double, outputHeight: Double) -> Bool {
        let (columns, rows) = (48, 27)
        return (0...columns).contains { column in
            (0...rows).contains { row in
                source(ofX: outputWidth * Double(column) / Double(columns), y: outputHeight * Double(row) / Double(rows),
                       outputWidth: outputWidth, outputHeight: outputHeight)
                    .map { (0...1).contains($0.u) && (0...1).contains($0.v) } ?? false
            }
        }
    }
}
