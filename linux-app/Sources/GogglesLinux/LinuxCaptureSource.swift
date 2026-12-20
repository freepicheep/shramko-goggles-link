// Linux screen capture and H.264 Annex-B encoding via ffmpeg (X11 x11grab, PipeWire, or lavfi test pattern).
// Meets all DJI Goggles 3 decoder requirements: exact 1920x1080, yuv420p, 1 ref, 0 B-frames, AUD per frame.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesPhone
import GogglesProtocol
import GogglesStream

public final class LinuxCaptureSource: PictureSource, @unchecked Sendable {
    public let capture: String
    public let encoder: String

    private let mode: LinuxRequest.CaptureMode
    private let encoderChoice: LinuxRequest.EncoderChoice
    private let display: String
    private let ffmpegPath: String
    private let log: @Sendable (String) -> Void
    private let lock = NSLock()
    private var ffmpegProcess: Process?
    private var pipewireProcess: Process?
    private var stopped = false

    public init(
        mode: LinuxRequest.CaptureMode,
        encoder: LinuxRequest.EncoderChoice = .x264,
        display: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        ffmpegPath: String = "/usr/bin/ffmpeg",
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        let resolvedMode: LinuxRequest.CaptureMode
        if mode == .auto {
            let isWayland = (environment["XDG_SESSION_TYPE"]?.lowercased() == "wayland")
                || !(environment["WAYLAND_DISPLAY"] ?? "").isEmpty
            resolvedMode = isWayland ? .pipewire : .x11
        } else {
            resolvedMode = mode
        }
        self.mode = resolvedMode
        self.encoderChoice = encoder
        self.display = display ?? environment["DISPLAY"] ?? ":0.0"
        self.ffmpegPath = FileManager.default.isExecutableFile(atPath: ffmpegPath) ? ffmpegPath : "/usr/bin/env"
        self.capture = resolvedMode.rawValue
        self.encoder = encoder.rawValue
        self.log = log
    }

    /// Builds the exact ffmpeg argument vector for deterministic testing and execution.
    public static func ffmpegArguments(
        mode: LinuxRequest.CaptureMode,
        encoder: LinuxRequest.EncoderChoice,
        display: String,
        fps: Int,
        megabits: Double,
        keyframeSeconds: Int
    ) -> [String] {
        var args: [String] = ["-hide_banner", "-loglevel", "error", "-nostdin"]

        switch mode {
        case .test:
            args += ["-re", "-f", "lavfi", "-i", "testsrc2=size=1920x1080:rate=\(fps)"]
        case .pipewire:
            // Reads raw NV12 1920x1080 from stdin (fed by gst-launch-1.0 pipewiresrc).
            args += ["-f", "rawvideo", "-pixel_format", "nv12", "-video_size", "1920x1080", "-framerate", "\(fps)", "-i", "pipe:0"]
        case .x11, .auto:
            args += ["-f", "x11grab", "-framerate", "\(fps)", "-video_size", "1920x1080", "-i", display]
        }

        let gop = max(1, fps * max(1, keyframeSeconds))
        let bitrateK = max(1000, Int((megabits * 1000.0).rounded()))
        let bufK = max(1000, bitrateK / 2)

        args += ["-vf", "scale=1920:1080,format=yuv420p", "-r", "\(fps)"]
        switch encoder {
        case .nvenc:
            args += [
                "-c:v", "h264_nvenc", "-preset", "p1", "-tune", "ull", "-profile:v", "high",
                "-rc", "cbr", "-b:v", "\(bitrateK)k", "-maxrate", "\(bitrateK)k", "-bufsize", "\(bufK)k",
                "-bf", "0", "-refs", "1", "-g", "\(gop)", "-aud", "1",
            ]
        case .vaapi:
            args += [
                "-c:v", "h264_vaapi", "-profile:v", "high",
                "-b:v", "\(bitrateK)k", "-maxrate", "\(bitrateK)k", "-bufsize", "\(bufK)k",
                "-bf", "0", "-refs", "1", "-g", "\(gop)", "-aud", "1",
            ]
        case .x264:
            args += [
                "-c:v", "libx264", "-preset", "ultrafast", "-tune", "zerolatency", "-profile:v", "high",
                "-b:v", "\(bitrateK)k", "-maxrate", "\(bitrateK)k", "-bufsize", "\(bufK)k",
                "-bf", "0", "-refs", "1", "-g", "\(gop)",
                "-x264-params", "aud=1:repeat-headers=1:bframes=0:ref=1:keyint=\(gop):min-keyint=\(gop):scenecut=0",
            ]
        }
        args += ["-bsf:v", "h264_metadata=aud=insert", "-f", "h264", "pipe:1"]
        return args
    }

    public func start(fps: Int, megabits: Double, keyframeSeconds: Int, sink: PictureSink) throws {
        let ffArgs = Self.ffmpegArguments(
            mode: mode,
            encoder: encoderChoice,
            display: display,
            fps: fps,
            megabits: megabits,
            keyframeSeconds: keyframeSeconds
        )

        let ff = Process()
        if ffmpegPath.hasSuffix("/env") {
            ff.executableURL = URL(fileURLWithPath: ffmpegPath)
            ff.arguments = ["ffmpeg"] + ffArgs
        } else {
            ff.executableURL = URL(fileURLWithPath: ffmpegPath)
            ff.arguments = ffArgs
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        ff.standardOutput = outPipe
        ff.standardError = errPipe

        var pwProc: Process?
        if mode == .pipewire {
            let bridgePipe = Pipe()
            let gst = Process()
            gst.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            gst.arguments = [
                "gst-launch-1.0", "-q",
                "pipewiresrc", "!", "videoconvert", "!", "videoscale", "!",
                "video/x-raw,format=NV12,width=1920,height=1080,framerate=\(fps)/1", "!",
                "fdsink", "fd=1",
            ]
            gst.standardOutput = bridgePipe
            gst.standardError = FileHandle.nullDevice
            ff.standardInput = bridgePipe
            try gst.run()
            pwProc = gst
        }

        try ff.run()
        lock.withLock {
            stopped = false
            ffmpegProcess = ff
            pipewireProcess = pwProc
        }

        Thread.detachNewThread { [weak self] in
            self?.readLoop(handle: outPipe.fileHandleForReading, process: ff, errPipe: errPipe, sink: sink)
        }
    }

    public func requestKeyPicture() {}

    public func stop() {
        let (ff, pw) = lock.withLock { () -> (Process?, Process?) in
            stopped = true
            let f = ffmpegProcess; ffmpegProcess = nil
            let p = pipewireProcess; pipewireProcess = nil
            return (f, p)
        }
        if let ff, ff.isRunning { ff.terminate() }
        if let pw, pw.isRunning { pw.terminate() }
    }

    public func stillPicture(saying text: String) -> [UInt8]? { nil }

    private func readLoop(handle: FileHandle, process: Process, errPipe: Pipe, sink: PictureSink) {
        var splitter = AccessUnitSplitter()
        while true {
            let data = handle.availableData
            if data.isEmpty { break }
            do {
                let aus = try splitter.feed(Array(data))
                for au in aus {
                    sink.deliver(au, isKey: AnnexB.isIDR(au))
                }
            } catch {
                log("capture split error: \(error)")
            }
        }
        if let rest = try? splitter.flush() {
            for au in rest {
                sink.deliver(au, isKey: AnnexB.isIDR(au))
            }
        }
        process.waitUntilExit()
        let wasStopped = lock.withLock { stopped }
        if !wasStopped {
            let errText = String(decoding: errPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            sink.fail(SourceFailure(errText.isEmpty ? "ffmpeg capture ended (exit \(process.terminationStatus))" : errText, isFinal: false))
        }
    }
}
