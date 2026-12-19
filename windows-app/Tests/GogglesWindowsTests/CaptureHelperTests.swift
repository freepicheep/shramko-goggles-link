#if !os(Windows)        // the stand-in for the helper is a shell script
import Foundation
import GogglesProtocol
import Testing
@testable import GogglesStream
@testable import GogglesWindows

@Suite("The capture helper's process")
struct CaptureHelperTests {
    /// Notes its arguments and every command, and writes one key picture "ab" for each "idr".
    private static let script = #"""
        #!/bin/sh
        cd "$(dirname "$0")"
        echo "$*" >> arguments
        case "$*" in *--probe*) echo "$PROBE_SAYS" >&2; [ -f broken ] && { echo "no such output" >&2; exit 1; }; echo "RESULT ok" >&2; exit 0;; esac
        echo "sgl-capture-win: capture output 0 of Card, 1x1 -> 1920x1080, nvenc, 100 fps cap, screen 60 Hz" >&2
        picture() { printf 'SGLF\002\000\000\000\001\000\000\000\000\000\000\000\000ab'; }
        picture
        while read -r command; do
            echo "$command" >> commands
            case "$command" in
            idr) [ -f dies ] && { echo "the display is gone" >&2; exit 1; }; [ -f garbage ] && printf 'this is not a picture at all'; picture;;
            quit) echo "RESULT out 1 fps" >&2; exit 0;;
            esac
        done
        echo "end of input" >> commands
        """#

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("helper-\(UUID().uuidString)")
    private let logged = Locked<[String]>([])
    private let helper: CaptureHelper

    init() throws {
        signal(SIGPIPE, SIG_IGN)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = folder.appendingPathComponent("helper")
        try Self.script.write(to: program, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let logged = logged
        helper = CaptureHelper(program: program, screen: .init(), log: { line in logged.with { $0.append(line) } })
    }

    private func mark(_ name: String) throws { try Data().write(to: folder.appendingPathComponent(name)) }
    private func notes(_ name: String) -> String { (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "" }
    private func wait(_ what: () -> Bool) -> Bool {
        for _ in 0..<500 {
            if what() { return true }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return false
    }
    private func next(_ sink: PictureSink) -> [UInt8]? {
        var got: [UInt8]?
        return wait {
            got = sink.arrivals.with { $0.queue.pick(at: ProcessInfo.processInfo.systemUptime) }?.picture
            return got != nil
        } ? got : nil
    }

    @Test func picturesKeyPicturesAndStop() throws {
        let sink = PictureSink(fps: 100, keyframeSeconds: 1, signal: StopSignal())
        try helper.start(fps: 100, megabits: 30, keyframeSeconds: 1, sink: sink)
        #expect(next(sink) == Array("ab".utf8))
        helper.requestKeyPicture()
        #expect(next(sink) == Array("ab".utf8))
        #expect(helper.keptUp() == true)
        helper.stop()
        #expect(wait { logged.value.contains("RESULT out 1 fps") })
        #expect(logged.value.first?.contains("capture output 0 of Card") == true)
        #expect(notes("commands") == "idr\nquit\n")
        #expect(notes("arguments").contains("--fps 100 --bitrate 30000000"))
        #expect(sink.arrivals.value.failure == nil)      // a stop is no failure
    }

    @Test(arguments: [("dies", "the display is gone"), ("garbage", "no picture")])
    func problemsReachTheStream(how: String, says: String) throws {
        try mark(how)
        let sink = PictureSink(fps: 100, keyframeSeconds: 1, signal: StopSignal())
        try helper.start(fps: 100, megabits: 30, keyframeSeconds: 1, sink: sink)
        helper.requestKeyPicture()
        #expect(wait { sink.arrivals.value.failure != nil })
        #expect(sink.arrivals.value.failure?.text.contains(says) == true)
        helper.stop()
    }

    @Test func theCheckBeforeAnythingIsDoneToTheGoggles() throws {
        #expect(helper.probe() == nil)
        try mark("broken")
        #expect(helper.probe() == "no such output")
        let missing = CaptureHelper(program: folder.appendingPathComponent("nothing"), screen: .init(), log: { _ in })
        #expect(missing.probe() != nil)
        let sink = PictureSink(fps: 100, keyframeSeconds: 1, signal: StopSignal())
        #expect(throws: SourceFailure.self) { try missing.start(fps: 100, megabits: 30, keyframeSeconds: 1, sink: sink) }
    }
}
#endif
