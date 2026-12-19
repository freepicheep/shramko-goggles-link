import Foundation
import GogglesProtocol
import Testing
@testable import GogglesView

/// Everything here is compared with what the Python shows (tests/swift_core/golden_view.py).
private func golden<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden/\(name).json")
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(type, from: Data(contentsOf: url))
}

private func angles(_ v: [Double]) -> HeadAngles { HeadAngles(yaw: v[0], pitch: v[1], roll: v[2]) }

/// The largest turn between two heads, whatever numbers say it.
private func apart(_ a: HeadAngles, _ b: HeadAngles) -> Double {
    let d = Rotation(a).transposed * Rotation(b)
    return degrees(acos(min(max((d.rows.0.x + d.rows.1.y + d.rows.2.z - 1) / 2, -1), 1)))
}

@Suite("360°, as the Python shows it")
struct ViewGoldenTests {
    @Test func theViewFollowsTheHead() throws {
        struct File: Decodable {
            struct Run: Decodable {
                let name: String, predictMs: Double, recenterAt: Int?, poses: [[Double]], views: [[[Double]]]
            }
            let runs: [Run]
        }
        for run in try golden("view", as: File.self).runs {
            var view = HeadView(predictMilliseconds: run.predictMs)
            for (n, (pose, expected)) in zip(run.poses, run.views).enumerated() {
                let now = pose[0] / 1_000_000 + 1
                if n == run.recenterAt { view.recenter() }
                view.take(Eyepiece.Pose(time: UInt64(pose[0]), yaw: Float(pose[1]), pitch: Float(pose[2]), roll: Float(pose[3]),
                                        active: 1, source: 0), at: now)
                for (wait, wanted) in zip([0, 0.004, 0.2], expected) {
                    let seen = view.view(at: now + wait)
                    #expect(apart(seen, angles(wanted)) < 0.02, "\(run.name) \(n) +\(wait): \(seen), not \(wanted)")
                }
            }
        }
    }

    @Test func whatIsNoPoseChangesNothing() {
        var view = HeadView(predictMilliseconds: 50)
        #expect(view.view(at: 0) == HeadAngles())
        for (time, yaw) in [(1, 30), (2, Float.nan), (3, 50)] {
            view.take(Eyepiece.Pose(time: UInt64(time * 10_000), yaw: yaw, pitch: 0, roll: 0, active: 1, source: 0), at: Double(time))
            #expect(abs(view.view(at: Double(time)).yaw - (time == 3 ? 20 : 0)) < 1e-6)
        }
    }

    @Test func whereThePixelsAre() throws {
        struct File: Decodable {
            struct Point: Decodable { let half: Bool, stereo: String, x, y, across: Double, pose: [Double], uv: [Double]? }
            struct Name: Decodable { let name: String, refused: String?, stereo: String, half: Bool }
            let points: [Point], files: [Name]
        }
        let file = try golden("film", as: File.self)
        let stereo: [String: FilmLayout.Stereo] = ["none": .none, "sbs": .sideBySide, "tb": .topBottom]
        for p in file.points {
            let film = FilmProjection(layout: FilmLayout(isHalf: p.half, stereo: stereo[p.stereo]!), degreesAcross: p.across)
            let found = film.source(ofX: p.x, y: p.y, width: 1920, height: 1080, view: angles(p.pose))
            #expect((found == nil) == (p.uv == nil))
            if let found, let wanted = p.uv { #expect(abs(found.u - wanted[0]) < 2e-6 && abs(found.v - wanted[1]) < 2e-6) }
        }
        for f in file.files {
            do throws(FilmLayout.Refused) {
                let layout = try FilmLayout(fileName: f.name)
                #expect(f.refused == nil && layout == FilmLayout(isHalf: f.half, stereo: stereo[f.stereo]!), "\(f.name)")
            } catch {
                #expect(error.reason == f.refused, "\(f.name)")
            }
        }
    }

    @Test func theScreenStaysInSpace() throws {
        struct File: Decodable {
            struct Case: Decodable { let size, curve, shape: Double, turn: [Double], cells: [[Double]] }
            let cases: [Case]
        }
        let centre = HeadAngles(yaw: 10, pitch: -4, roll: 1)
        for c in try golden("space", as: File.self).cases {
            let head = HeadAngles(yaw: 10 + c.turn[0], pitch: -4 + c.turn[1], roll: 1 + c.turn[2])
            let frame = SpaceScreen(size: c.size, curve: c.curve)
                .frame(head: head, centre: centre, outputWidth: 1920, outputHeight: 1080, shape: c.shape)
            for cell in c.cells {
                let found = frame.source(ofX: cell[0], y: cell[1], outputWidth: 1920, outputHeight: 1080)
                if cell.count == 4 {
                    let found = try #require(found)
                    #expect(abs(found.u - cell[2]) < 2e-4 && abs(found.v - cell[3]) < 2e-4)
                } else if let found {
                    #expect(!(0.0001...0.9999).contains(found.u) || !(0.0001...0.9999).contains(found.v))
                }
            }
            // Turned by 40 degrees the widest is still in sight, the narrowest is not.
            let reach = c.size / 2 + 19.5
            #expect(frame.isInSight(outputWidth: 1920, outputHeight: 1080) == (abs(c.turn[0]) < reach))
        }
    }
}

@Suite("What a 360° file says about itself")
struct FilmDescriptionTests {
    private func box(_ name: String, _ content: [UInt8]) -> [UInt8] {
        withUnsafeBytes(of: UInt32(content.count + 8).bigEndian, Array.init) + Array(name.utf8) + content
    }
    private func layout(_ boxes: [UInt8], named name: String = "film.mp4") throws -> FilmLayout {
        var layout = try FilmLayout(fileName: name)
        try layout.read(trackDescription: [0, 0, 0, 90] + Array("avc1".utf8) + boxes)
        return layout
    }
    private func equirectangular(_ cut: [UInt32]) -> [UInt8] {
        box("sv3d", box("proj", box("equi", [0, 0, 0, 0] + cut.flatMap { withUnsafeBytes(of: $0.bigEndian, Array.init) })))
    }

    @Test func boxes() throws {
        #expect(try layout([]) == FilmLayout())
        #expect(try layout(box("st3d", [0, 0, 0, 0, 1])) == FilmLayout(stereo: .topBottom))
        #expect(try layout(box("st3d", [0, 0, 0, 0, 2]) + equirectangular([0, 0, 1 << 30, 1 << 30]))
                == FilmLayout(isHalf: true, stereo: .sideBySide))
        // The name fills in what the file does not say.
        #expect(try layout(equirectangular([0, 0, 0, 0]), named: "a_180_LR.mp4") == FilmLayout(isHalf: true, stereo: .sideBySide))
    }

    @Test func refused() {
        for boxes in [box("sv3d", box("proj", box("cbmp", [0, 0, 0, 0]))), box("st3d", [0, 0, 0, 0, 3]), equirectangular([1 << 30, 0, 0, 0])] {
            #expect(throws: FilmLayout.Refused.self) { try layout(boxes) }
        }
        // Cut off, or a size that runs past the end: as if it were not there.
        #expect(throws: Never.self) { try layout([0xFF, 0xFF, 0xFF, 0xFF] + Array("cbmp".utf8)) }
        #expect(throws: Never.self) { try layout(Array("st3d".utf8)) }
    }
}
