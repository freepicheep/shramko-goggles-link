// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import GogglesSession

/// What a run says: plain lines for a person, or events for the window that started the program. The plain lines also go to the
/// log file.
final class Reporter: Sendable {
    private let sendsEvents: Bool
    private let journal: Journal?
    /// nil once nobody reads any more. The stop of the goggles, which logs every step, goes on without it.
    private let listener: Locked<FileHandle?>

    init(sendsEvents: Bool, journal: URL?, listener: FileHandle = .standardOutput) {
        self.sendsEvents = sendsEvents
        self.journal = journal.map { Journal($0) }
        self.listener = Locked(listener)
    }

    /// Next to the logs of the released app.
    static func journal(_ environment: [String: String]) -> URL? {
        environment["LOCALAPPDATA"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }?
            .appendingPathComponent("ShramkoGogglesLink/logs/goggles-link-swift.log")
    }

    /// For a person only.
    func say(_ text: String) { if !sendsEvents { write(Data(text.utf8)) } }
    func log(_ text: String) { report(.log(text)) }

    func report(_ event: SessionEvent) {
        let text = Self.line(for: event)
        if let text { journal?.write(text.utf8) }
        if sendsEvents { send(.event(event)) } else if let text { write(Data(text.utf8)) }
    }

    func problem(_ problem: SessionProblem) {
        journal?.write("Problem (\(problem.code.rawValue)): \(problem.text)".utf8)
        if sendsEvents { send(.problem(problem)) } else { write(Data("\nProblem: \(problem.text)".utf8)) }
    }

    func exit(_ code: Int32) { if sendsEvents { send(.exit(code)) } }

    private func send(_ line: EventLine) { line.lines.forEach(write) }

    private func write(_ line: Data) {
        listener.with { listener in
            do { try listener?.write(contentsOf: line + [UInt8(ascii: "\n")]) } catch { listener = nil }
        }
    }

    static func line(for event: SessionEvent) -> String? {
        switch event {
        case .log(let text): return text
        case .warning(let text): return "WARNING: \(text)"
        case .device(let device):
            guard device.isConnected else { return "No goggles are connected." }
            if device.isInServiceMode == true { return "Goggles in service mode are connected." }
            guard let model = device.model else { return "Goggles are connected, but they do not answer. Are they switched on?" }
            return "\(model), firmware \(device.firmware ?? "unknown")"
        case .picture(_, _, let fps, _): return "The goggles show the picture (up to \(fps) a second)."
        case .state(.waitingForUSB): return "Waiting for the goggles. Connect them by USB and switch them on."
        case .state(.done): return "Done. Switch the goggles off and on again."
        case .state, .numbers: return nil       // what matters of these is in the log too
        }
    }
}
