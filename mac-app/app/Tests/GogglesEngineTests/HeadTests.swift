import AVFoundation
import Foundation
import GogglesProtocol
import GogglesSession
import GogglesStream
import GogglesView
import Testing
@testable import GogglesEngine

/// A picture whose brightness and colour say where in it one looks.
private func chart(_ width: Int, _ height: Int) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    let attributes = [kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [String: Int]()] as CFDictionary
    CVPixelBufferCreate(nil, width, height, Picture.format, attributes, &made)
    let picture = try #require(made)
    Picture.write(to: picture) { luma, chroma in
        for y in 0..<height {
            for x in 0..<width { luma.bytes[y * luma.bytesPerRow + x] = UInt8(brightness(Double(x) / Double(width), Double(y) / Double(height))) }
        }
        for y in 0..<(height / 2) {
            for x in 0..<(width / 2) {
                chroma.bytes[y * chroma.bytesPerRow + 2 * x] = UInt8(40 + 400 * x / width)
                chroma.bytes[y * chroma.bytesPerRow + 2 * x + 1] = UInt8(40 + 400 * y / height)
            }
        }
    }
    return picture
}

/// Without a jump where the film's left and right edge meet.
private func brightness(_ u: Double, _ v: Double) -> Double { 120 + 50 * sin(2 * .pi * u) + 40 * cos(3 * v) }

private func colour(_ share: Double) -> Double { 40 + 200 * share }

private struct Pixel { let luma, u, v: Double }
private func pixels(_ picture: CVPixelBuffer, every step: Int = 97) -> [(x: Int, y: Int, Pixel)] {
    var all: [(Int, Int, Pixel)] = []
    Picture.write(to: picture) { luma, chroma in
        for y in stride(from: 1, to: Picture.height, by: step) {
            for x in stride(from: 1, to: Picture.width, by: step) {
                let c = y / 2 * chroma.bytesPerRow + x / 2 * 2
                all.append((x, y, Pixel(luma: Double(luma.bytes[y * luma.bytesPerRow + x]), u: Double(chroma.bytes[c]), v: Double(chroma.bytes[c + 1]))))
            }
        }
    }
    return all
}

@Suite("What the graphics card draws", .serialized)
struct HeadRendererTests {
    private let heads = [HeadAngles(), HeadAngles(yaw: 170, pitch: 30, roll: 10), HeadAngles(yaw: -80, pitch: -75, roll: -20)]
    private let width = Double(Picture.width), height = Double(Picture.height)

    @Test func theFilmInFrontOfTheHead() throws {
        let renderer = try HeadRenderer(), film = try chart(2048, 1024)
        for layout in [FilmLayout(), FilmLayout(isHalf: true, stereo: .sideBySide), FilmLayout(stereo: .topBottom)] {
            let projection = FilmProjection(layout: layout, degreesAcross: 90)
            for head in heads {
                let seen = try #require(renderer.draw(.film(projection, view: head), from: film))
                for (x, y, pixel) in pixels(seen) {
                    let at = projection.source(ofX: Double(x) + 0.5, y: Double(y) + 0.5, width: width, height: height, view: head)
                    guard let at else {
                        #expect(pixel.luma == 16 && pixel.u == 128 && pixel.v == 128)
                        continue
                    }
                    #expect(abs(pixel.luma - brightness(at.u, at.v)) < 2.5, "\(layout) \(head) \(x),\(y)")
                    // The colour's seam is where the film's edges meet.
                    if (0.01...0.99).contains(at.u), abs(at.u - 0.5) > 0.01 || layout.stereo != .sideBySide {
                        #expect(abs(pixel.u - colour(at.u)) < 3 && abs(pixel.v - colour(at.v)) < 3)
                    }
                }
            }
        }
    }

    @Test func theScreenInSpace() throws {
        let renderer = try HeadRenderer(), screen = try chart(2560, 1600)
        for shape in [SpaceScreen(), SpaceScreen(size: 40, curve: 0), SpaceScreen(size: 110, curve: 1)] {
            for head in [HeadAngles(), HeadAngles(yaw: 15, pitch: -8, roll: 5), HeadAngles(yaw: 180)] {
                let frame = shape.frame(head: head, centre: HeadAngles(yaw: 2), outputWidth: width, outputHeight: height, shape: 1.6)
                let seen = try #require(renderer.draw(.screen(frame), from: screen))
                var shown = 0
                for (x, y, pixel) in pixels(seen) {
                    let at = frame.source(ofX: Double(x) + 0.5, y: Double(y) + 0.5, outputWidth: width, outputHeight: height)
                    if let at, (0.002...0.998).contains(at.u), (0.002...0.998).contains(at.v) {
                        shown += 1
                        #expect(abs(pixel.luma - brightness(at.u, at.v)) < 2.5 && abs(pixel.u - colour(at.u)) < 3, "\(shape) \(head) \(x),\(y)")
                    } else if at.map({ !(-0.002...1.002).contains($0.u) || !(-0.002...1.002).contains($0.v) }) ?? true {
                        #expect(pixel.luma == 16 && pixel.u == 128 && pixel.v == 128)
                    }
                }
                #expect((shown > 0) == (head.yaw < 90))
            }
        }
    }
}

/// A scene that says what it was asked.
private final class Watcher: HeadScene, @unchecked Sendable {      // the picture is only read
    let heads = Locked<[(HeadAngles, Bool)]>([]), commands = Locked<[HeadCommand]>([])
    private let picture = Picture.blank()!
    func start(fps: Int, fail: @escaping @Sendable (SourceFailure) -> Void) {}
    func stop() {}
    func take(_ command: HeadCommand) { commands.with { $0.append(command) } }
    func look(from head: HeadAngles, isTracked: Bool, at: Double) -> (picture: CVPixelBuffer, scene: HeadRenderer.Scene)? {
        heads.with { $0.append((head, isTracked)) }
        return (picture, .film(FilmProjection(layout: FilmLayout()), view: head))
    }
}

/// A film of `count` pictures, each a little brighter than the one before.
private func film(_ count: Int, fps: Int32 = 30, named name: String = "film.mp4") async throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(name)
    let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1024, AVVideoHeightKey: 512])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: Picture.format, kCVPixelBufferWidthKey as String: 1024, kCVPixelBufferHeightKey as String: 512])
    writer.add(input)
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for n in 0..<count {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &made)
        let picture = try #require(made)
        Picture.write(to: picture) { luma, chroma in
            luma.bytes.update(repeating: UInt8(30 + 180 * n / count), count: luma.bytesPerRow * luma.rows)
            chroma.bytes.update(repeating: 128, count: chroma.bytesPerRow * chroma.rows)
        }
        adaptor.append(picture, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: fps))
    }
    input.markAsFinished()
    await writer.finishWriting()
    return file
}

/// What a thread that only waits manages at a steady rate. A shared computer (GitHub's) wakes it 30 to 90 ms late at times,
/// and no picture can come while the computer does not wake us.
private final class BareClock: Sendable {
    private let ticks = Locked(0), isOver = Locked(false)
    var count: Int { ticks.value }

    init(fps: Int) {
        let thread = Thread { [ticks, isOver] in
            let gate = NSCondition(), period = 1 / Double(fps)
            var due = ProcessInfo.processInfo.systemUptime
            while !isOver.value {
                let now = ProcessInfo.processInfo.systemUptime
                if now >= due {
                    due = max(due + period, now)
                    ticks.with { $0 += 1 }
                } else {
                    gate.withLock { _ = gate.wait(until: Date(timeIntervalSinceNow: due - now)) }
                }
            }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() { isOver.value = true }
}

@Suite("Pictures that follow the head", .serialized)
struct HeadFeedTests {
    private func pose(_ n: Int, yaw: Float) -> Eyepiece.Pose { .init(time: UInt64(n) * 10_000, yaw: yaw, pitch: 0, roll: 0) }

    @Test func steadyAndFresh() async throws {
        let watcher = Watcher(), feed = HeadFeed(watcher, predictMilliseconds: 0), shown = Locked(0), times = Locked<[Date]>([])
        feed.start(fps: 50, show: { _ in shown.with { $0 += 1 }; times.with { $0.append(Date()) } }, fail: { Issue.record("\($0)") })
        // Counted from the first picture: the graphics card's set-up takes its time on some computers.
        for _ in 0..<500 { if shown.value > 0 { break }; try await Task.sleep(for: .milliseconds(10)) }
        let clock = BareClock(fps: 50)
        defer { clock.stop() }
        // 40 of 50 wherever the computer keeps time; where it does not, nearly what it lets a bare clock have.
        func least(_ ticks: Int, in seconds: Double) -> Double { min(40, 0.8 * Double(ticks) / seconds) }
        let first = shown.value, start = Date()
        try await Task.sleep(for: .seconds(1))
        let without = shown.value, began = Date()       // no pose yet: straight ahead, at the full rate
        let ticks = clock.count, rateWithout = Double(without - first) / began.timeIntervalSince(start)
        let leastWithout = least(ticks, in: began.timeIntervalSince(start))
        #expect((leastWithout...53).contains(rateWithout), "\(rateWithout), bare clock \(ticks); gaps in ms: \(zip(times.value, times.value.dropFirst()).map { Int($1.timeIntervalSince($0) * 1000) })")
        #expect(watcher.heads.value.allSatisfy { $0.0 == HeadAngles() && !$0.1 })
        for n in 1...50 {
            feed.turn(pose(n, yaw: Float(100 + n)))
            try await Task.sleep(for: .milliseconds(20))
        }
        feed.stop()
        let count = shown.value, seconds = Date().timeIntervalSince(began), rate = Double(count - without) / seconds
        let ticksWith = clock.count - ticks
        #expect((least(ticksWith, in: seconds)...53).contains(rate), "\(rate) a second, bare clock \(ticksWith) in \(seconds) s: never faster than the stream, however many poses come")
        let (last, isTracked) = try #require(watcher.heads.value.last)
        #expect(isTracked && last.yaw > 40)      // from the first pose on
        try await Task.sleep(for: .milliseconds(100))
        #expect(shown.value <= count + 1)
        feed.take(.recenter)
        #expect(watcher.commands.value == [.recenter])
    }

    @Test func theScreenWaitsForTheHeadAndComesBack() throws {
        let scene = SpaceScene(TestFeed(), SpaceScreen())
        #expect(scene.look(from: HeadAngles(), isTracked: false, at: 0) == nil)
        let shown = Locked(false)
        scene.start(fps: 100, fail: { _ in })
        let deadline = Date(timeIntervalSinceNow: 5)
        while !shown.value, Date() < deadline { shown.value = scene.look(from: HeadAngles(), isTracked: false, at: 0) != nil }
        func turn(_ yaw: Double, at time: Double) throws -> HeadAngles {
            let seen = try #require(scene.look(from: HeadAngles(yaw: yaw), isTracked: true, at: time))
            guard case .screen(let frame) = seen.scene else { throw SourceFailure("not a screen") }
            return HeadAngles(yaw: atan2(frame.turn.rows.0.z, frame.turn.rows.2.z) * 180 / .pi)
        }
        #expect(abs(try turn(70, at: 1).yaw) < 1e-9)            // put in front of the first real pose
        #expect(abs(try turn(90, at: 2).yaw - 20) < 1e-9)       // and stays there
        _ = try turn(-100, at: 3)
        _ = try turn(-100, at: 5)
        #expect(abs(try turn(-100, at: 5.5).yaw) > 100)
        _ = try turn(-100, at: 6.1)                             // out of sight for three seconds
        #expect(abs(try turn(-100, at: 6.2).yaw) < 1e-9)
        scene.take(.recenter)
        #expect(abs(try turn(10, at: 7).yaw) < 1e-9)
        scene.stop()
        #expect(scene.look(from: HeadAngles(), isTracked: true, at: 8) == nil)
    }

    @Test func aFilmPlaysPausesAndKeepsItsPlace() async throws {
        let file = try await film(150)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let scene = try FilmScene(file, degreesAcross: 60)
        #expect(scene.layout == FilmLayout())
        let feed = HeadFeed(scene, predictMilliseconds: 50), seen = Locked<[Double]>([])
        func start() {
            feed.start(fps: 50, show: { picture in
                let middle = pixels(picture, every: 1000).last!.2.luma
                seen.with { $0.append(middle) }
            }, fail: { Issue.record("\($0)") })
        }
        func brightness(after seconds: Double) async throws -> Double {
            try await Task.sleep(for: .seconds(seconds))
            return try #require(seen.value.last)
        }
        start()
        let first = try await brightness(after: 1.5)
        #expect(seen.value.count > 30 && first > 45 && zip(seen.value, seen.value.dropFirst()).allSatisfy { $0 <= $1 + 1 })
        feed.take(.pause)
        let paused = try await brightness(after: 0.3), still = try await brightness(after: 0.5)
        #expect(paused == still)
        // The stream starts the source again: the film stays paused, where it was.
        feed.stop()
        start()
        #expect(abs(try await brightness(after: 0.4) - still) <= 1)
        feed.take(.skip(2))
        #expect(abs(try await brightness(after: 0.4) - still - 72) < 6)
        feed.take(.play)
        #expect(try await brightness(after: 0.5) > still + 80)
        feed.stop()
    }

    @Test func filmsThatCannotBeShown() async throws {
        let file = try await film(3, named: "walk_fisheye.mp4")
        let folder = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("no film".utf8).write(to: folder.appendingPathComponent("text.mp4"))
        for name in ["walk_fisheye.mp4", "text.mp4", "gone.mp4", "x.insv"] {
            let error = #expect(throws: SessionProblem.self) {
                try Engine.source(.init(film: .init(path: folder.appendingPathComponent(name).path)))
            }
            #expect(error?.code == .filmRefused && error?.text.contains(name) == true)
        }
    }

    @Test func commands() {
        let lines: [(String, HeadCommand?)] = [
            ("recenter", .recenter), ("play", .play), ("pause", .pause), ("skip -10", .skip(-10)), ("angle 75.5", .angle(75.5)),
            ("size 60", .size(60)), ("curve 0", .curve(0)), ("", nil), ("skip", nil), ("skip nan", nil), ("recenter now", nil),
            ("fly 3", nil), ("pause 1", nil),
        ]
        for (line, command) in lines { #expect(HeadCommand(line: line) == command, "\(line)") }
    }
}
