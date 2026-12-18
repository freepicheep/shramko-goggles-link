import Foundation
import GogglesDeploy
import GogglesProtocol

/// What the Python did on simulated goggles (tests/swift_core/golden_deploy.py), and what they answered.
struct Recordings: Decodable {
    enum Cell: Decodable, Equatable {
        case number(Double), text(String)
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            self = if let n = try? c.decode(Double.self) { .number(n) } else { .text(try c.decode(String.self)) }
        }
        var text: String { if case .text(let t) = self { t } else { "" } }
    }

    struct Recording: Decodable {
        struct End: Decodable, Equatable { let owes, blocked, started, cannot_restore: Bool }
        let said, ops: [Int]
        let same: Int
        let error: [String]?
        let end: End
        let kind: String
        let seen: Bool
    }

    let steps: [[Cell]]
    let lines: [String]
    let recordings: [String: Recording]
    let dumps: [String: [Int]?]

    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("GogglesDeployTests/Golden")
    static let all = try! JSONDecoder().decode(
        Recordings.self, from: Data(contentsOf: folder.appendingPathComponent("deploy.json")))

    func steps(of name: String) -> [[Cell]] {
        let recording = recordings[name]!
        let base = name.split(separator: "/").prefix(2).joined(separator: "/")
        let shared = recording.same == 0 ? [] : recordings[base]!.ops.prefix(recording.same)
        return (shared + recording.ops).map { steps[$0] }
    }

    /// A copy of kernel memory with something that looks like the SELinux state at each offset.
    func memory(_ name: String) -> [UInt8] {
        guard let known = dumps[name], let offsets = known else { return Array(repeating: 0, count: 1000) }
        var out = [UInt8](repeating: 0, count: 4 << 20)
        for offset in offsets {
            out.replaceSubrange(offset..<(offset + 24), with: [0, 1, 0, 1, 1, 1, 0, 0,
                                                               0, 0x10, 0, 0, 0x80, 0xFF, 0xFF, 0xFF,
                                                               0, 0x20, 0, 0, 0x80, 0xFF, 0xFF, 0xFF])
        }
        return out
    }
}

/// Plays a recording back: every step has to be the recorded one.
final class Tape: GogglesShell, SessionClock, @unchecked Sendable {
    typealias Cell = Recordings.Cell
    private var rest: ArraySlice<[Cell]>
    private var done = 0
    private(set) var difference: String?
    private(set) var said: [String] = []
    var now = 100.0

    init(_ steps: [[Cell]]) { rest = steps[...] }

    var left: [[Cell]] { Array(rest) }

    func say(_ line: String) { said.append(line) }

    private func next(_ step: [Cell]) throws(Interrupted) -> String {
        guard let recorded = rest.popFirst() else {
            difference = difference ?? "step \(done): the recording had ended, but came \(step)"
            throw Interrupted()
        }
        done += 1
        let stops = recorded.first == .text("stop")
        let wanted = stops ? Array(recorded.dropFirst()) : Array(recorded.prefix(step.count))
        guard wanted == step else {
            difference = difference ?? "step \(done - 1):\n  python \(recorded)\n  swift  \(step)"
            throw Interrupted()
        }
        if stops { throw Interrupted() }
        return recorded.count > step.count ? recorded[step.count].text : ""
    }

    func sleep(_ seconds: Double) throws(Interrupted) {
        _ = try next([.text("sleep"), .number(seconds)])
        now += seconds
    }

    private func command(_ step: [Cell]) throws(Interrupted) -> String {
        let answer = try next(step)
        now += 0.05
        return answer
    }

    func run(_ command: String, timeout: Double) throws(Interrupted) -> String {
        try self.command([.text("run"), .text(command), .number((timeout * 1000).rounded() / 1000)])
    }

    func readBytes(_ command: String, timeout: Double) throws(Interrupted) -> [UInt8] {
        let name = try self.command([.text("read"), .text(command), .number((timeout * 1000).rounded() / 1000)])
        return Recordings.all.dumps.keys.contains(name) ? Recordings.all.memory(name) : []
    }

    private func transfer(_ step: [Cell]) throws(TransferError) {
        let why: String
        do { why = try command(step) } catch { throw .interrupted }
        if !why.isEmpty { throw .failed(why) }
    }

    func push(_ file: URL, to remote: String) throws(TransferError) {
        try transfer([.text("push"), .text(file.lastPathComponent), .text(remote)])
    }

    func forward(port: UInt16) throws(TransferError) { try transfer([.text("forward"), .number(Double(port))]) }
}
