// Goggles -> PC ReceiveSession: background receive loop, rolling FPS/Mbps stats, stall recovery,
// live recording toggle, per-run log (run-*-recv.log), and JSON-lines status reporting.
// Ported from gui/recv/session.py and gui/recv/runlog.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

public enum ReceivePhase: String, CaseIterable, Equatable, Sendable {
    case idle
    case preparing
    case waitingLink = "waiting_link"
    case waitingPicture = "waiting_picture"
    case live
    case stopping
    case error

    public var isRunning: Bool {
        switch self {
        case .preparing, .waitingLink, .waitingPicture, .live, .stopping: true
        case .idle, .error: false
        }
    }
}

public struct ReceiveStatusSnapshot: Equatable, Sendable {
    public var phase: ReceivePhase = .idle
    public var message: String = ""
    public var detail: String = ""
    public var width: Int?
    public var height: Int?
    public var fps: Double?
    public var mbps: Double?
    public var dropped: Int = 0
    public var recording: Bool = false
    public var recordFile: String = ""
    public var folder: String = ""

    public init() {}

    /// Serializes as a `{"v":1,"event":"receive", ...}` JSON line matching `mac-app` `ReceiveLine.parse`.
    public func jsonLine() -> String {
        var obj: [String: Any] = [
            "v": 1,
            "event": "receive",
            "phase": phase.rawValue,
            "message": message,
            "detail": detail,
            "dropped": dropped,
            "pipe_dropped": 0,
            "recording": recording,
            "record_file": recordFile,
            "folder": folder,
        ]
        if let width { obj["width"] = width }
        if let height { obj["height"] = height }
        if let fps { obj["fps"] = (fps * 10).rounded() / 10 }
        if let mbps { obj["mbps"] = (mbps * 10).rounded() / 10 }
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            return String(decoding: data, as: UTF8.self)
        }
        return "{\"v\":1,\"event\":\"receive\",\"phase\":\"\(phase.rawValue)\"}"
    }
}

/// First-start consent text explaining the goggles-side relay and crash/cable-pull leftovers (1.8.1 review).
public enum ReceiveConsent {
    public static let summary = """
        Goggles -> PC (beta, DJI Goggles 3) puts the goggles into service mode until you switch them off, \
        switches on the "Share Liveview to Mobile Device via Wi-Fi" tile (Stop switches it back off if this app \
        switched it on), and copies the SHA-256-verified helper ggl_lvrelay to /data/local/tmp (Stop deletes it). \
        If the app crashes or the cable is pulled, ggl_lvrelay stays in /data/local/tmp until the next Start and Stop; \
        switching the goggles off ends service mode and turns the tile back off.
        """
}

/// Per-Start run log (`run-YYYYMMDD-HHMMSS-recv.log`, keeping the last 19 logs).
public final class ReceiveRunLog: @unchecked Sendable {
    public static let maxKeep = 19
    private let lock = NSLock()
    public let path: URL?

    public init(logsFolder: URL, title: String) {
        do {
            try FileManager.default.createDirectory(at: logsFolder, withIntermediateDirectories: true)
            let fm = FileManager.default
            let existing = ((try? fm.contentsOfDirectory(at: logsFolder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("run-") && $0.lastPathComponent.hasSuffix(".log") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            if existing.count > Self.maxKeep {
                for old in existing.prefix(existing.count - Self.maxKeep) {
                    try? fm.removeItem(at: old)
                }
            }
            let fmt = DateFormatter()
            fmt.locale = Locale(identifier: "en_US_POSIX")
            fmt.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = fmt.string(from: Date())
            var candidate = logsFolder.appendingPathComponent("run-\(stamp)-recv.log")
            var n = 1
            while fm.fileExists(atPath: candidate.path) {
                candidate = logsFolder.appendingPathComponent("run-\(stamp)-\(n)-recv.log")
                n += 1
            }
            let header = "Started \(stamp) (Goggles -> PC): \(title)\n"
            try Data(header.utf8).write(to: candidate)
            self.path = candidate
        } catch {
            self.path = nil
        }
    }

    public func write(_ line: String) {
        guard let path else { return }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm:ss"
        let stamped = "\(fmt.string(from: Date())) \(line.trimmingCharacters(in: .newlines))\n"
        lock.withLock {
            if let fh = try? FileHandle(forWritingTo: path) {
                defer { try? fh.close() }
                _ = try? fh.seekToEnd()
                try? fh.write(contentsOf: Data(stamped.utf8))
            }
        }
    }
}

public final class ReceiveSession: @unchecked Sendable {
    public static let windowSeconds = 2.0
    public static let noticeSeconds = 10.0

    private let source: any ReceiveSource
    private let ffmpeg: String?
    private let folder: URL
    private let stallSeconds: Double
    private let linkPollSeconds: Double
    private let clock: @Sendable () -> Double
    private let onUnit: @Sendable ([UInt8]) -> Void
    private let onStatus: @Sendable (ReceiveStatusSnapshot) -> Void
    private let log: @Sendable (String) -> Void

    private let lock = NSLock()
    private let done = DispatchGroup()
    private var stopRequested = false
    private var wantRecord = false
    private var recorder: ReceiveRecorder?
    private var status = ReceiveStatusSnapshot()
    private var window: [(time: Double, bytes: Int, pictures: Int)] = []
    private var notice: (message: String, detail: String, at: Double)?

    public init(
        source: any ReceiveSource,
        ffmpeg: String? = nil,
        folder: URL = ReceiveRecorder.defaultFolder(),
        record: Bool = false,
        stallSeconds: Double = ReceiveConstants.stallSeconds,
        linkPollSeconds: Double = 0.5,
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
        onUnit: @escaping @Sendable ([UInt8]) -> Void = { _ in },
        onStatus: @escaping @Sendable (ReceiveStatusSnapshot) -> Void = { _ in },
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.source = source
        self.ffmpeg = ffmpeg
        self.folder = folder
        self.stallSeconds = stallSeconds
        self.linkPollSeconds = linkPollSeconds
        self.clock = clock
        self.onUnit = onUnit
        self.onStatus = onStatus
        self.log = log
        self.wantRecord = record
        self.status.folder = folder.path
    }

    public func currentStatus() -> ReceiveStatusSnapshot {
        lock.withLock { status }
    }

    public func start() {
        lock.withLock {
            stopRequested = false
            status.phase = .preparing
            status.message = ""
            status.detail = ""
        }
        emitStatus()
        done.enter()
        Thread.detachNewThread { [weak self] in
            self?.runLoop()
        }
    }

    public func stop(waitSeconds: Double? = nil) {
        lock.withLock {
            stopRequested = true
            if status.phase.isRunning { status.phase = .stopping }
        }
        emitStatus()
        if let waitSeconds {
            _ = done.wait(timeout: .now() + waitSeconds)
        }
    }

    public func waitUntilFinished(timeoutSeconds: Double = 10.0) -> Bool {
        done.wait(timeout: .now() + timeoutSeconds) == .success
    }

    public func setRecording(_ on: Bool) {
        let shouldFinish: ReceiveRecorder? = lock.withLock {
            wantRecord = on
            status.recording = on
            if !on {
                let old = recorder
                recorder = nil
                return old
            }
            return nil
        }
        if let rec = shouldFinish {
            finishRecorderAsync(rec)
        }
        emitStatus()
    }

    private func isStopped() -> Bool { lock.withLock { stopRequested } }

    private func runLoop() {
        defer {
            let rec: ReceiveRecorder? = lock.withLock {
                let r = recorder
                recorder = nil
                return r
            }
            if let rec {
                let res = rec.finish(ffmpeg: ffmpeg)
                applyRecordResult(res)
            }
            source.close()
            lock.withLock {
                if status.phase != .error {
                    status.phase = .idle
                }
                status.recording = false
            }
            emitStatus()
            done.leave()
        }

        // Wait for link readiness
        while !isStopped() && !source.ready() {
            lock.withLock {
                status.phase = .waitingLink
                status.message = "no_adapter"
            }
            emitStatus()
            Thread.sleep(forTimeInterval: linkPollSeconds)
        }
        guard !isStopped() else { return }

        do {
            try source.open()
        } catch {
            // Re-review (a): clean up any partial relay/tile left during failed open()
            source.close()
            fail(message: "error", detail: "\(error)")
            return
        }

        lock.withLock {
            status.phase = .waitingPicture
            status.message = "waiting_picture"
        }
        emitStatus()

        var lastUnitAt = clock()
        var lastEmitAt = clock()

        while !isStopped() {
            let unit: [UInt8]?
            do {
                unit = try source.read()
            } catch {
                if !isStopped() {
                    fail(message: "error", detail: "\(error)")
                }
                return
            }

            let now = clock()
            if let unit {
                lastUnitAt = now
                handleUnit(unit, at: now)
                onUnit(unit)
            } else {
                // Check stall or waiting hint
                let wasLive = lock.withLock { status.phase == .live }
                if wasLive && now - lastUnitAt >= stallSeconds {
                    log("Receive picture stopped for \(Int(stallSeconds))s; restarting live request.")
                    lock.withLock {
                        status.phase = .waitingPicture
                        status.message = "picture_stopped"
                        window.removeAll()
                        status.fps = nil
                        status.mbps = nil
                    }
                    emitStatus()
                    do {
                        try source.restart()
                        lastUnitAt = clock()
                    } catch {
                        fail(message: "error", detail: "\(error)")
                        return
                    }
                } else if !wasLive {
                    let hint = source.waitingKey()
                    if !hint.isEmpty {
                        let changed = lock.withLock { () -> Bool in
                            if status.message == hint { return false }
                            status.message = hint
                            if hint == "goggles_silent" { status.detail = source.silentReason() }
                            return true
                        }
                        if changed { emitStatus() }
                    }
                }
            }

            if now - lastEmitAt >= 0.5 {
                lastEmitAt = now
                refreshStats(at: now)
                emitStatus()
            }
        }
    }

    private func handleUnit(_ unit: [UInt8], at now: Double) {
        let pics = ReceiveH264.pictures(unit)
        let dims = ReceiveH264.unitSize(unit)

        let recordError: String? = lock.withLock {
            window.append((time: now, bytes: unit.count, pictures: pics))
            while let first = window.first, now - first.time > Self.windowSeconds {
                window.removeFirst()
            }
            if let dims {
                status.width = dims.width
                status.height = dims.height
            }
            status.dropped = source.dropped
            status.phase = .live
            if notice == nil || now - (notice?.at ?? 0) >= Self.noticeSeconds {
                notice = nil
                status.message = "live"
                status.detail = ""
            }
            if wantRecord {
                if recorder == nil {
                    do {
                        recorder = try ReceiveRecorder(folder: folder)
                        status.recordFile = recorder?.path.path ?? ""
                    } catch {
                        wantRecord = false
                        status.recording = false
                        return "could not open recording file: \(error.localizedDescription)"
                    }
                }
                do {
                    try recorder?.write(unit, at: now)
                } catch {
                    let broken = recorder
                    recorder = nil
                    wantRecord = false
                    status.recording = false
                    broken?.close()
                    return "recording write failed: \(error.localizedDescription)"
                }
            }
            return nil
        }
        if let recordError {
            log(recordError)
            lock.withLock {
                notice = ("record_failed", recordError, now)
                status.message = "record_failed"
                status.detail = recordError
            }
            emitStatus()
        }
    }

    private func refreshStats(at now: Double) {
        lock.withLock {
            while let first = window.first, now - first.time > Self.windowSeconds {
                window.removeFirst()
            }
            status.dropped = source.dropped
            guard let first = window.first, let last = window.last, last.time - first.time >= 0.25 else {
                return
            }
            let span = last.time - first.time
            let totalPics = window.reduce(0) { $0 + $1.pictures }
            let totalBytes = window.reduce(0) { $0 + $1.bytes }
            status.fps = Double(totalPics) / span
            status.mbps = (Double(totalBytes) * 8.0) / (span * 1_000_000.0)
        }
    }

    private func finishRecorderAsync(_ rec: ReceiveRecorder) {
        let ff = ffmpeg
        Thread.detachNewThread { [weak self] in
            let res = rec.finish(ffmpeg: ff)
            self?.applyRecordResult(res)
            self?.emitStatus()
        }
    }

    private func applyRecordResult(_ res: ReceiveRecordResult) {
        let now = clock()
        lock.withLock {
            switch res {
            case .saved(let file, let detail):
                status.recordFile = file
                notice = ("saved", detail, now)
                status.message = "saved"
                status.detail = detail
            case .failed(let file, let detail):
                status.recordFile = file
                notice = ("record_failed", detail, now)
                status.message = "record_failed"
                status.detail = detail
            case .empty:
                break
            }
        }
    }

    private func fail(message: String, detail: String) {
        log("Receive error (\(message)): \(detail)")
        lock.withLock {
            status.phase = .error
            status.message = message
            status.detail = detail
        }
        emitStatus()
    }

    private func emitStatus() {
        let snap = lock.withLock { status }
        onStatus(snap)
    }
}
