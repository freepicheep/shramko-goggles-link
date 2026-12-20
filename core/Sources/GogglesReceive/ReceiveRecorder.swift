// Crash-safe Goggles -> PC video recorder: writes raw Annex-B .h264 starting at the first SPS
// (injecting a recovery-point SEI if no IDR is present) and remuxes to .mp4 via ffmpeg -c copy.
// Ported from gui/recv/record.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public enum ReceiveRecordResult: Equatable, Sendable {
    case saved(file: String, detail: String)
    case failed(file: String, detail: String)
    case empty
}

public final class ReceiveRecorder: @unchecked Sendable {
    public static let gapSeconds = 1.0
    public static let minMP4Share = 0.5
    public static let remuxTimeoutSeconds = 120.0

    public let path: URL
    private var handle: FileHandle?
    public private(set) var bytes = 0
    public private(set) var units = 0
    public private(set) var pictures = 0
    public private(set) var seconds = 0.0
    private var lastTime: Double?
    public private(set) var started = false
    public private(set) var recoveryPointInserted = false

    public static func defaultFolder() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        #if os(macOS)
        return home.appendingPathComponent("Movies/Goggles Link", isDirectory: true)
        #else
        return home.appendingPathComponent("Videos/Goggles Link", isDirectory: true)
        #endif
    }

    public static func newPath(in folder: URL, now: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: now)
        let fm = FileManager.default
        for n in 1..<1000 {
            let stem = (n == 1) ? "goggles-\(stamp)" : "goggles-\(stamp)-\(n)"
            let h264 = folder.appendingPathComponent("\(stem).h264")
            let mp4 = folder.appendingPathComponent("\(stem).mp4")
            if !fm.fileExists(atPath: h264.path) && !fm.fileExists(atPath: mp4.path) {
                return h264
            }
        }
        throw NSError(domain: "ReceiveRecorder", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "no free file name in \(folder.path)",
        ])
    }

    public static func remuxArguments(source: URL, target: URL, fps: Double?) -> [String] {
        var args = ["-hide_banner", "-loglevel", "error", "-nostdin", "-n"]
        if let fps, fps > 0 {
            let rounded = Int((fps * 1000).rounded())
            let whole = rounded / 1000
            let frac = String(rounded % 1000)
            let padded = String(repeating: "0", count: max(0, 3 - frac.count)) + frac
            args += ["-r", "\(whole).\(padded)"]
        }
        args += ["-f", "h264", "-i", source.path, "-map", "0:v:0", "-c", "copy", "-copyinkf", target.path]
        return args
    }

    public init(folder: URL, now: Date = Date()) throws {
        let dst = try Self.newPath(in: folder, now: now)
        guard FileManager.default.createFile(atPath: dst.path, contents: nil) else {
            throw NSError(domain: "ReceiveRecorder", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "could not create \(dst.path)",
            ])
        }
        self.path = dst
        self.handle = try FileHandle(forWritingTo: dst)
    }

    deinit { close() }

    public func write(_ unit: [UInt8], at now: Double) throws {
        var payload = unit
        if !started {
            guard ReceiveH264.hasSPS(unit) else { return }
            started = true
            let marked = ReceiveH264.withRecoveryPoint(unit)
            payload = marked.data
            recoveryPointInserted = marked.inserted
        }
        guard let handle else { return }
        try handle.write(contentsOf: Data(payload))
        bytes += payload.count
        units += 1
        pictures += ReceiveH264.pictures(payload)
        if let lastTime, now - lastTime < Self.gapSeconds {
            seconds += max(0, now - lastTime)
        }
        lastTime = now
    }

    public func rate() -> Double? {
        guard pictures >= 2, seconds >= 0.5 else { return nil }
        return Double(pictures - 1) / seconds
    }

    public func close() {
        if let handle {
            try? handle.close()
            self.handle = nil
        }
    }

    public func finish(
        ffmpeg: String?,
        fps: Double? = nil,
        runFFmpeg: ((String, [String]) -> (status: Int32, stderr: String))? = nil
    ) -> ReceiveRecordResult {
        close()
        let fm = FileManager.default
        if units == 0 {
            try? fm.removeItem(at: path)
            return .empty
        }
        guard let ffmpeg, !ffmpeg.isEmpty else {
            return .saved(file: path.path, detail: "ffmpeg was not found, so the file stays raw H.264")
        }
        let target = path.deletingPathExtension().appendingPathExtension("mp4")
        let effectiveFPS = rate() ?? fps
        let args = Self.remuxArguments(source: path, target: target, fps: effectiveFPS)

        let outcome: (status: Int32, stderr: String)
        if let runFFmpeg {
            outcome = runFFmpeg(ffmpeg, args)
        } else {
            outcome = Self.defaultRunFFmpeg(executable: ffmpeg, arguments: args)
        }

        let made = ((try? fm.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.intValue) ?? 0
        let raw = ((try? fm.attributesOfItem(atPath: path.path)[.size] as? NSNumber)?.intValue) ?? bytes

        if outcome.status == 0 && made > 0 && Double(made) >= Double(raw) * Self.minMP4Share {
            try? fm.removeItem(at: path)
            return .saved(file: target.path, detail: "")
        }
        if fm.fileExists(atPath: target.path) && (outcome.status != 0 || Double(made) < Double(raw) * Self.minMP4Share) {
            try? fm.removeItem(at: target)
        }
        let why: String
        if outcome.status == 0 {
            why = "ffmpeg wrote \(made) bytes of MP4 from \(raw) bytes of H.264: the video did not get into it"
        } else {
            let lastLine = outcome.stderr.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
            why = lastLine.isEmpty ? "ffmpeg exit code \(outcome.status)" : lastLine
        }
        return .failed(file: path.path, detail: "the MP4 could not be made (\(why)); the raw H.264 file is kept")
    }

    private static func defaultRunFFmpeg(executable: String, arguments: [String]) -> (status: Int32, stderr: String) {
        let process = Process()
        let errPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe
        do {
            try process.run()
        } catch {
            return (127, error.localizedDescription)
        }
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: errData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
