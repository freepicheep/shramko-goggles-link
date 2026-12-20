import CoreMedia
import Foundation
import GogglesProtocol
import GogglesStream
import Testing
import VideoToolbox
@testable import GogglesEngine

/// Feeds pictures by hand.
private final class HandFeed: PictureFeed {
    let show = Locked<(@Sendable (CVPixelBuffer) -> Void)?>(nil), fail = Locked<(@Sendable (SourceFailure) -> Void)?>(nil)
    let started = DispatchSemaphore(value: 0)
    func start(fps: Int, show: @escaping @Sendable (CVPixelBuffer) -> Void, fail: @escaping @Sendable (SourceFailure) -> Void) {
        (self.show.value, self.fail.value) = (show, fail)
        started.signal()
    }
    func stop() {}
}

/// The NAL units of an Annex-B picture, by type.
private func units(_ picture: [UInt8]) -> [(type: UInt8, bytes: ArraySlice<UInt8>)] {
    let starts = picture.indices.dropLast(4).filter { picture[$0..<($0 + 4)] == [0, 0, 0, 1] }
    return zip(starts, starts.dropFirst() + [picture.count]).map { (picture[$0 + 4] & 0x1F, picture[($0 + 4)..<$1]) }
}

@Suite("Picture and encoder", .serialized)
struct PictureTests {
    /// The goggles' decoder wants: High profile, one reference picture, parameter sets before every key picture,
    /// no B-pictures.
    @Test func whatTheEncoderGives() throws {
        let made = Locked<[([UInt8], Bool)]>([])
        let encoder = try Encoder(.init(fps: 100, megabits: 30, keyframeSeconds: 1)) { unit, isKey in
            made.with { $0.append((unit, isKey)) }
        }
        let picture = try #require(Picture.blank())
        for n in 0..<150 {
            if n == 50 { encoder.requestKeyPicture() }
            try encoder.encode(picture, at: CMTime(value: CMTimeValue(n), timescale: 100))
        }
        encoder.finish()
        let pictures = made.value
        #expect(pictures.count == 150)
        let keys = pictures.indices.filter { pictures[$0].1 }
        #expect(keys.first == 0 && keys.contains(50) && keys.count >= 2)
        for (unit, isKey) in pictures {
            let types = units(unit).map(\.type)
            #expect(types.first == 9)                                   // delimiter, then SPS, PPS, the picture
            #expect(types.contains(7) == isKey && types.contains(8) == isKey && types.contains(5) == isKey)
            #expect(!types.contains(12))                                // no filler
        }
        let sps = try #require(units(pictures[0].0).first { $0.type == 7 }).bytes
        #expect(sps[sps.startIndex + 1] == 100)                         // High
        var format: CMFormatDescription?
        let sets = units(pictures[0].0).filter { [7, 8].contains($0.type) }.map { Array($0.bytes) }
        try sets[0].withUnsafeBufferPointer { sps in
            try sets[1].withUnsafeBufferPointer { pps in
                let pointers = [try #require(sps.baseAddress), try #require(pps.baseAddress)]
                #expect(CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2, parameterSetPointers: pointers, parameterSetSizes: [sps.count, pps.count],
                    nalUnitHeaderLength: 4, formatDescriptionOut: &format) == noErr)
            }
        }
        let size = CMVideoFormatDescriptionGetDimensions(try #require(format))
        #expect(size.width == 1920 && size.height == 1080)
    }

    @Test func darkPicture() throws {
        let dark = try #require(Picture.dark(saying: "Paused: still picture - back when the screen changes"))
        let small = try #require(Picture.thumbnail(of: dark))
        #expect(small.count == 64 * 36)
        // Black around a line of dim text in the middle.
        #expect(small.prefix(64 * 14).allSatisfy { $0 == 16 } && small.suffix(64 * 14).allSatisfy { $0 == 16 })
        Picture.write(to: dark) { luma, _ in
            let all = UnsafeBufferPointer(start: luma.bytes, count: luma.bytesPerRow * luma.rows)
            #expect((80...130).contains(all.max()!) && all.filter { $0 > 60 }.count > 2000)
        }
        let still = try #require(MacPictureSource(TestFeed(), named: "test").stillPicture(saying: "Paused"))
        let types = units(still).map(\.type).filter { $0 != 6 }
        // Hardware VideoToolbox emits 1 IDR slice; software VideoToolbox on Intel emits multiple slices — both are valid.
        #expect(types.prefix(3) == [9, 7, 8] && types.count >= 4 && types.dropFirst(3).allSatisfy { $0 == 5 })
        #expect(still.count < H264.largestPicture)
    }

    @Test func thumbnailSeesWhatMoves() throws {
        let picture = try #require(Picture.blank())
        Picture.write(to: picture) { luma, _ in
            for y in 0..<30 { (luma.bytes + y * luma.bytesPerRow).update(repeating: 216, count: 30) }
        }
        let small = try #require(Picture.thumbnail(of: picture))
        #expect(small[0] == 216 && small[1] == 16 && small[64] == 16)
    }
}

/// Goggles that show everything, through the real encoder: see `Streamer`.
private final class Goggles: ReceiverLink {
    struct State { var bytes = 0, answers: [UInt8] = [], pictures = 0, isClosed = false }
    let state = Locked(State())

    func send(_ message: [UInt8]) {
        guard message[2] == 1 else { return }
        state.with { state in
            state.pictures += 1
            state.bytes += message.count
            state.answers += [0x45, 0x50, 0x84, 0, 40, 0, 0, 0] + [UInt8](repeating: 0, count: 40)
        }
    }

    func receive() throws(LinkLost) -> [UInt8] {
        usleep(1000)
        let (data, isClosed) = state.with { state in
            defer { state.answers = [] }
            return (state.answers, state.isClosed)
        }
        if isClosed { throw LinkLost("closed") }
        return data
    }

    func close() { state.with { $0.isClosed = true } }
}

@Suite("The whole picture path", .serialized)
struct PicturePathTests {
    /// Test picture, Apple's encoder and the stream engine, for a second and a half.
    @Test func testPictureToTheGoggles() {
        let signal = StopSignal(), goggles = Goggles(), shown = Locked(false)
        var hooks = Streamer.Hooks { _ in }
        hooks.pictureShown = { _, _, _, _ in
            shown.value = true
            Thread.detachNewThread { Thread.sleep(forTimeInterval: 1.5); signal.request() }
        }
        Thread.detachNewThread { Thread.sleep(forTimeInterval: 15); signal.request() }
        #expect(throws: Interrupted.self) {
            try Streamer(source: MacPictureSource(TestFeed(), named: "test"), options: StreamOptions(), signal: signal,
                         hooks: hooks, connect: { goggles }).run()
        }
        #expect(shown.value && goggles.state.value.pictures > 100)
    }

    @Test func failuresReachTheStreamAndStopEndsEverything() throws {
        let feed = HandFeed(), source = MacPictureSource(feed, named: "hand"), signal = StopSignal()
        let goggles = Goggles()
        DispatchQueue.global().async {
            _ = feed.started.wait(timeout: .now() + 10)
            Thread.sleep(forTimeInterval: 0.1)
            feed.fail.value?(SourceFailure("closed", isFinal: true))
        }
        #expect(throws: StreamEnd.sourceEnded("closed")) {
            try Streamer(source: source, options: StreamOptions(), signal: signal, hooks: .init { _ in },
                         connect: { goggles }).run()
        }
        // The feed was told to stop; a picture it still brings goes nowhere and does no harm.
        feed.show.value?(try #require(Picture.blank()))
        source.requestKeyPicture()
    }
}
