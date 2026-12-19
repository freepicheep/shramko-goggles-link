// How a 360° film is stored and where its pixels are. Ported from eyepiece-pc/vr360/decode.py and view_math.py.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// Equirectangular: longitude across, latitude down.
public struct FilmLayout: Equatable, Sendable {
    /// Two pictures, one for each eye. The goggles get the left one.
    public enum Stereo: Int32, Sendable { case none, sideBySide, topBottom }
    /// A film of the front half only.
    public var isHalf = false
    public var stereo = Stereo.none
    public init(isHalf: Bool = false, stereo: Stereo = .none) { (self.isHalf, self.stereo) = (isHalf, stereo) }

    /// Not a film that can be shown all around; `reason` fits after "cannot play: ".
    public struct Refused: Error, Equatable {
        public let reason: String
        public init(reason: String) { self.reason = reason }
    }

    private static let otherFormats = ["360": "GoPro .360 (EAC cubemap)", "insv": "Insta360 .insv (dual fisheye, not stitched)",
                                       "lrv": "low resolution preview (.lrv)"]

    /// From the words in the file's name, as "Dive_180_LR.mp4".
    public init(fileName: String) throws(Refused) {
        let dot = fileName.lastIndex(of: ".").flatMap { $0 == fileName.startIndex ? nil : $0 } ?? fileName.endIndex
        if let format = Self.otherFormats[fileName[dot...].dropFirst().lowercased()] { throw Refused(reason: format) }
        let words = fileName[..<dot].split(whereSeparator: { "_-. ".contains($0) })
        func word(_ known: Set<String>) -> Substring? { words.first { known.contains($0.lowercased()) } }
        if let word = word(["cube", "cubemap", "eac", "fisheye", "dualfisheye", "fish"]) {
            throw Refused(reason: "the name says '\(word)' (not equirectangular)")
        }
        if word(["lr", "sbs", "3dh", "rl"]) != nil {
            stereo = .sideBySide
        } else if word(["tb", "ou", "3dv", "bt"]) != nil {
            stereo = .topBottom
        }
        isHalf = word(["180", "vr180", "180x180"]) != nil
    }

    /// The file's own word goes first: the boxes `st3d` and `sv3d` of Google's spherical video, as they stand in the
    /// description of the video track.
    public mutating func read(trackDescription: [UInt8]) throws(Refused) {
        if let box = Self.box("st3d", in: trackDescription), box.count > 4 {        // after version and flags
            switch box[box.startIndex + 4] {
            case 0: break
            case 1: stereo = .topBottom
            case 2: stereo = .sideBySide
            case let other: throw Refused(reason: "stereo layout \(other)")
            }
        }
        if Self.box("cbmp", in: trackDescription) != nil { throw Refused(reason: "projection 'cubemap'") }
        if Self.box("mshp", in: trackDescription) != nil { throw Refused(reason: "projection 'mesh'") }
        if let box = Self.box("equi", in: trackDescription), box.count >= 20 {
            // Four shares of 2^32 cut off: top, bottom, left, right.
            let cut = (0..<4).map { n in box.dropFirst(4 + 4 * n).prefix(4).reduce(0.0) { $0 * 256 + Double($1) } / 4_294_967_296 }
            switch cut.map({ ($0 * 100).rounded() }) {
            case [0, 0, 0, 0]: break
            case [0, 0, 25, 25]: isHalf = true
            default: throw Refused(reason: "a film that shows only a part of the sphere")
            }
        }
    }

    private static func box(_ name: String, in bytes: [UInt8]) -> ArraySlice<UInt8>? {
        let name = Array(name.utf8)
        guard bytes.count >= 8 else { return nil }
        for start in 4...(bytes.count - 4) where bytes[start..<(start + 4)].elementsEqual(name) {
            let size = bytes[(start - 4)..<start].reduce(0) { $0 << 8 | Int($1) }
            if size >= 8, start - 4 + size <= bytes.count { return bytes[(start + 4)..<(start - 4 + size)] }
        }
        return nil
    }
}

/// The part of the film in front of the head. The graphics card does the same sum for every pixel; this one is what
/// the tests hold against the Python.
public struct FilmProjection: Sendable {
    public static let angles: ClosedRange<Double> = 30...110
    public static let usualAngle = 60.0

    public var layout: FilmLayout
    /// How much of the film is seen across the picture.
    public var degreesAcross: Double
    public init(layout: FilmLayout, degreesAcross: Double = usualAngle) {
        (self.layout, self.degreesAcross) = (layout, min(max(degreesAcross, Self.angles.lowerBound), Self.angles.upperBound))
    }

    /// Of the view, at distance 1.
    public var halfWidth: Double { tan(radians(degreesAcross) / 2) }

    /// Where in the stored picture (0...1 from the top left) this point of the output is; nil = nothing there.
    public func source(ofX x: Double, y: Double, width: Double, height: Double, view: HeadAngles) -> (u: Double, v: Double)? {
        let ray = Rotation(view) * Direction((2 * x / width - 1) * halfWidth, (1 - 2 * y / height) * halfWidth * height / width, 1)
        let longitude = degrees(atan2(ray.x, ray.z)), latitude = degrees(asin(min(max(ray.y / ray.length, -1), 1)))
        if layout.isHalf, abs(longitude) > 90 { return nil }
        var u = 0.5 + longitude / (layout.isHalf ? 180 : 360), v = 0.5 - latitude / 180
        u = layout.isHalf ? u : u - u.rounded(.down)
        if layout.stereo == .sideBySide { u /= 2 }
        if layout.stereo == .topBottom { v /= 2 }
        return (u, v)
    }
}
