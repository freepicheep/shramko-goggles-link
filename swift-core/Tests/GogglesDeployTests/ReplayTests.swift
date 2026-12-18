import Foundation
import GogglesProtocol
import Testing
@testable import GogglesDeploy

/// What the Python did on simulated goggles (scripts/golden_deploy.py), and what they answered.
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

    static let folder = Bundle.module.url(forResource: "Golden", withExtension: nil)!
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

@Suite("Install, stop and uninstall do what the Python does, step for step")
struct DeployReplayTests {
    static let groups = Dictionary(grouping: Recordings.all.recordings.keys) { String($0.split(separator: "/")[0]) }

    /// How it ended, the way the recordings name it.
    private func outcome(_ body: () throws -> Void) -> [String]? {
        do {
            try body()
            return nil
        } catch let failure as SetupFailure {
            switch failure.kind {
            case .stoppedForSafety: return ["stoppedForSafety", failure.message]
            case .firstFileRefused: return ["firstFileRefused", failure.message]
            case .tinkerglass: return ["tinkerglass", failure.message]
            case .refused, .failed: return ["other", failure.message]
            }
        } catch {
            return ["interrupted", ""]
        }
    }

    private func play(_ name: String) {
        let recording = Recordings.all.recordings[name]!
        let tape = Tape(Recordings.all.steps(of: name))
        var options = Receiver.Options()
        options.analogWasSeen = { recording.seen }
        let isInstall = recording.kind == "install"
        let warn: @Sendable (String) -> Void = { tape.say("warn " + $0) }
        let receiver = Receiver(shell: tape, clock: tape,
                                files: ReceiverFiles(folder: Recordings.folder.appendingPathComponent("receiver-files")),
                                options: options, shield: {}, log: { tape.say("log " + $0) },
                                warn: isInstall ? warn : nil)
        let ended = outcome { try isInstall ? receiver.install() : receiver.uninstall() }
        if isInstall, receiver.needsStop { receiver.stop() }

        if let difference = tape.difference {
            Issue.record("\(name): \(difference)")
            return
        }
        #expect(tape.left.isEmpty, "\(name): the Python went on with \(String(describing: tape.left.first))")
        let python = recording.said.map { Recordings.all.lines[$0] }
        if let at = zip(tape.said, python).map({ $0 == $1 }).firstIndex(of: false) {
            Issue.record("\(name): line \(at)\n  python \(python[at])\n  swift  \(tape.said[at])")
        }
        #expect(tape.said.count == python.count, "\(name): another number of lines")
        #expect(ended == recording.error, "\(name)")
        let s = receiver.state
        let end = Recordings.Recording.End(owes: s.owesEnforcing, blocked: s.isBlocked, started: s.receiverStarted,
                                           cannot_restore: s.cannotRestore)
        #expect(end == recording.end, "\(name)")
    }

    @Test(arguments: groups.keys.sorted())
    func replay(situation: String) {
        Self.groups[situation, default: []].sorted().forEach(play)
    }

    @Test func theRecordingsAreThere() {
        #expect(Recordings.all.recordings.count > 700)
        #expect(Recordings.all.recordings.keys.contains("plain/install/stop at 0"))
    }
}
