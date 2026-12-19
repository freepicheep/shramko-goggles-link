import Foundation
import GogglesProtocol
import GogglesSession

/// Writes events as JSON lines, as backend/gl_events.py does, with a timestamped copy in the journal.
final class Output: Sendable {
    private static let protocolVersion = 1

    private struct Files {
        /// nil once nobody reads any more. The stop of the goggles, which logs every step, goes on without it.
        var listener: Int32?
        var journal: FileHandle?
    }

    private let files: Locked<Files>

    init(listener: Int32 = STDOUT_FILENO, journal: URL?) {
        files = Locked(Files(listener: listener, journal: journal.flatMap(Self.open)))
    }

    func report(_ event: SessionEvent) {
        switch event {
        case .state(let state): emit("state", ["state": state.rawValue])
        case .log(let text): log(text)
        case .warning(let text): log(text, level: "warn")
        case .device(let device) where !device.isConnected: emit("device", ["connected": false])
        case .device(let device):
            emit("device", ["model": device.model, "firmware": device.firmware, "device_id": device.deviceID,
                            "service_mode": device.isInServiceMode])
        case .numbers(let numbers):
            emit("stats", ["text": numbers.line, "send_fps": numbers.sendFPS, "shown_fps": numbers.shownFPS,
                           "lat_p50_ms": numbers.latencyP50, "lat_p95_ms": numbers.latencyP95])
        case .picture(let capture, let encoder, let fps, let shown):
            emit("picture", ["capture": capture, "encoder": encoder, "fps": fps, "shown": shown])
        }
    }

    func log(_ text: String, level: String = "info") {
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            emit("log", ["level": level, "text": String(line)])
        }
    }

    func problem(_ problem: SessionProblem) { emit("error", ["code": problem.code.rawValue, "text": problem.text]) }
    func exit(_ code: Int32) { emit("exit", ["code": code]) }

    private func emit(_ event: String, _ fields: [String: (any Sendable)?]) {
        var record: [String: Any] = fields.compactMapValues { $0 }
        (record["v"], record["event"]) = (Self.protocolVersion, event)
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return }
        let line = data + [UInt8(ascii: "\n")]
        files.with { files in
            do {
                try files.journal?.write(contentsOf: Data(Self.stamp(Date()).utf8) + line)
            } catch {
                files.journal = nil     // disk full: the session goes on without it
            }
            if let listener = files.listener, !Self.write(line, to: listener) { files.listener = nil }
        }
    }

    private static func write(_ data: Data, to file: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            var at = 0
            while at < bytes.count {
                let count = Darwin.write(file, bytes.baseAddress! + at, bytes.count - at)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                at += count
            }
            return true
        }
    }

    // MARK: - Journal

    private static let largestJournal = 2 << 20      // one older file is kept next to it

    /// ~/Library/Logs/Goggles Link/session.log, or what GL_JOURNAL says: a file, or "off".
    static func journal(_ environment: [String: String]) -> URL? {
        let chosen = environment["GL_JOURNAL"] ?? ""
        if chosen.trimmingCharacters(in: .whitespaces).lowercased() == "off" { return nil }
        if !chosen.isEmpty { return URL(fileURLWithPath: chosen) }
        let home = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory())
        return home.appendingPathComponent("Library/Logs/Goggles Link/session.log")
    }

    private static func open(_ journal: URL) -> FileHandle? {
        let files = FileManager.default
        try? files.createDirectory(at: journal.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = try? files.attributesOfItem(atPath: journal.path)[.size] as? Int, size > largestJournal {
            let older = journal.deletingPathExtension().appendingPathExtension("1.log")
            _ = rename(journal.path, older.path)
        }
        let file = Darwin.open(journal.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o644)
        return file < 0 ? nil : FileHandle(fileDescriptor: file, closeOnDealloc: true)
    }

    static func stamp(_ date: Date) -> String {
        let milliseconds = Int((date.timeIntervalSince1970 * 1000).rounded(.down))
        var (seconds, parts) = (time_t(milliseconds / 1000), tm())
        localtime_r(&seconds, &parts)
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d.%03d ", parts.tm_year + 1900, parts.tm_mon + 1, parts.tm_mday,
                      parts.tm_hour, parts.tm_min, parts.tm_sec, milliseconds % 1000)
    }
}
