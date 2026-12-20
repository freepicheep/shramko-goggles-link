import Foundation
import GogglesProtocol
import GogglesSession

/// Writes events as JSON lines, as backend/gl_events.py does, with a copy in the journal.
final class Output: Sendable {
    /// nil once nobody reads any more. The stop of the goggles, which logs every step, goes on without it.
    private let listener: Locked<Int32?>
    private let journal: Journal?

    init(listener: Int32 = STDOUT_FILENO, journal: URL?) {
        self.listener = Locked(listener)
        self.journal = journal.map { Journal($0) }
    }

    func report(_ event: SessionEvent) { write(.event(event)) }
    func log(_ text: String) { report(.log(text)) }
    func problem(_ problem: SessionProblem) { write(.problem(problem)) }
    func exit(_ code: Int32) { write(.exit(code)) }

    private func write(_ event: EventLine) {
        for line in event.lines {
            listener.with { listener in
                journal?.write(line)
                if let open = listener, !Self.write(line + [UInt8(ascii: "\n")], to: open) { listener = nil }
            }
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

    /// ~/Library/Logs/Goggles Link/session.log, or what GL_JOURNAL says: a file, or "off".
    static func journal(_ environment: [String: String]) -> URL? {
        let chosen = environment["GL_JOURNAL"] ?? ""
        if chosen.trimmingCharacters(in: .whitespaces).lowercased() == "off" { return nil }
        if !chosen.isEmpty { return URL(fileURLWithPath: chosen) }
        let home = URL(fileURLWithPath: environment["HOME"] ?? NSHomeDirectory())
        return home.appendingPathComponent("Library/Logs/Goggles Link/session.log")
    }
}
