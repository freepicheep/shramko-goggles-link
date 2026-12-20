import AVFoundation
import Foundation
import GogglesProtocol
import GogglesStream
import GogglesView

/// A 360° or 180° film around the viewer. The Mac plays it, with sound; the goggles get the part in front of the
/// head. The film keeps its place when the picture starts again.
final class FilmScene: HeadScene, @unchecked Sendable {     // the player is thread-safe here: see `state`
    /// Why this file cannot be shown, in one line.
    struct Refused: Error, Equatable { let text: String }

    private struct State: @unchecked Sendable {     // the pictures are only read
        var film: FilmProjection
        var latest: CVPixelBuffer?
        var isPaused = false, isRunning = false
        var fail: (@Sendable (SourceFailure) -> Void)?
    }

    private let player: AVPlayer, item: AVPlayerItem, output: AVPlayerItemVideoOutput
    private let state: Locked<State>

    /// Reads the file. For a thread that may wait.
    init(_ file: URL, degreesAcross: Double) throws(Refused) {
        func refused(_ reason: String) -> Refused {
            Refused(text: "Cannot play \(file.lastPathComponent) all around: \(reason). "
                    + "Only equirectangular 360° or 180° films work (mp4, mov, m4v).")
        }
        let asset = AVURLAsset(url: file)
        var layout: FilmLayout
        do {
            layout = try FilmLayout(fileName: file.lastPathComponent)
            guard FileManager.default.isReadableFile(atPath: file.path) else {
                throw FilmLayout.Refused(reason: "the file is not there or may not be read")
            }
            try layout.read(trackDescription: Self.about(asset))
        } catch {
            throw refused((error as? FilmLayout.Refused)?.reason ?? error.localizedDescription)
        }
        item = AVPlayerItem(asset: asset)
        output = AVPlayerItemVideoOutput(outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: Picture.format, kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Int](),
            // Films with more colours or brightness are brought to what the goggles show.
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        ])
        Self.add(output, to: item)
        player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
        state = Locked(State(film: FilmProjection(layout: layout, degreesAcross: degreesAcross)))
    }

    var layout: FilmLayout { state.value.film.layout }
    var seconds: Double { player.currentTime().seconds }

    /// The SDK of macOS 15 wants this on the main thread, which the engine leaves free.
    private static func add(_ output: AVPlayerItemVideoOutput, to item: AVPlayerItem) {
        nonisolated(unsafe) let output = output     // nobody else has it yet, and this waits
        if Thread.isMainThread {
            MainActor.assumeIsolated { item.add(output) }
        } else {
            DispatchQueue.main.sync { item.add(output) }
        }
    }

    /// The description of the film's video track, as it stands in the file.
    private static func about(_ asset: AVURLAsset) throws -> [UInt8] {
        let (answer, isDone) = (Locked<Result<[UInt8], any Error>?>(nil), DispatchSemaphore(value: 0))
        Task.detached {
            do {
                guard let track = try await asset.loadTracks(withMediaType: .video).first,
                      let format = try await track.load(.formatDescriptions).first else {
                    throw FilmLayout.Refused(reason: "there is no video in it")
                }
                guard try await track.load(.isPlayable) else { throw FilmLayout.Refused(reason: "this Mac cannot decode it") }
                let bytes = format.extensions[.verbatimSampleDescription]?.propertyListRepresentation as? Data
                answer.value = .success([UInt8](bytes ?? Data()))
            } catch {
                answer.value = .failure(error)
            }
            isDone.signal()
        }
        guard isDone.wait(timeout: .now() + 20) == .success, let answer = answer.value else {
            throw FilmLayout.Refused(reason: "reading it took too long")
        }
        return try answer.get()
    }

    func start(fps: Int, fail: @escaping @Sendable (SourceFailure) -> Void) {
        let isPaused = state.with {
            ($0.isRunning, $0.fail) = (true, fail)
            return $0.isPaused
        }
        if !isPaused { player.play() }
    }

    func stop() {
        state.with { ($0.isRunning, $0.fail) = (false, nil) }
        player.pause()
    }

    func take(_ command: HeadCommand) {
        switch command {
        case .play:
            let isRunning = state.with {
                $0.isPaused = false
                return $0.isRunning
            }
            // After the end: from the beginning.
            if item.duration.isNumeric, player.currentTime() >= item.duration { player.seek(to: .zero) }
            if isRunning { player.play() }
        case .pause:
            state.with { $0.isPaused = true }
            player.pause()
        case .skip(let seconds):
            let wanted = max(0, player.currentTime().seconds + seconds)
            let last = item.duration.isNumeric ? max(0, item.duration.seconds - 1) : wanted
            // Exactly: by itself the player goes to the nearest key picture, which may be many seconds away.
            player.seek(to: CMTime(seconds: min(wanted, last), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        case .angle(let degrees):
            state.with { $0.film = FilmProjection(layout: $0.film.layout, degreesAcross: degrees) }
        case .recenter, .size, .curve:
            break
        }
    }

    func look(from head: HeadAngles, isTracked: Bool, at seconds: Double) -> (picture: CVPixelBuffer, scene: HeadRenderer.Scene)? {
        if item.status == .failed {
            let why = item.error?.localizedDescription ?? "no reason given"
            state.with { $0.fail?(SourceFailure("the film cannot be played: \(why)")) }
        }
        let time = output.itemTime(forHostTime: seconds)
        let new = output.hasNewPixelBuffer(forItemTime: time) ? output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) : nil
        return state.with {
            $0.latest = new ?? $0.latest
            let film = $0.film
            return $0.latest.map { ($0, .film(film, view: head)) }
        }
    }
}
