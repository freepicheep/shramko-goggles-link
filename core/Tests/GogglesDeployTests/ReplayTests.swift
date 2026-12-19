import Foundation
import GogglesProtocol
import Testing
@testable import GogglesDeploy
@testable import TestSupport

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
