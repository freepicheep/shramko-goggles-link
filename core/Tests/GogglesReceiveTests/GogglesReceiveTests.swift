import Foundation
import GogglesDeploy
import GogglesProtocol
import GogglesReceive
import Testing

private func makeVideoDatagram(session: UInt16, sequence: UInt16, part: Int, count: Int, payload: [UInt8]) -> [UInt8] {
    let totalLen = 20 + payload.count
    var pkt = [UInt8](repeating: 0, count: totalLen)
    let lenWord = UInt16(totalLen) | 0x8000
    pkt[0] = UInt8(lenWord & 0xFF)
    pkt[1] = UInt8(lenWord >> 8)
    pkt[2] = UInt8(session & 0xFF)
    pkt[3] = UInt8(session >> 8)
    pkt[4] = UInt8(sequence & 0xFF)
    pkt[5] = UInt8(sequence >> 8)
    pkt[6] = 2 // video
    pkt[7] = LiveProtocol.headerXOR(pkt)
    pkt[17] = UInt8((count & 0x7F) | ((part & 1) << 7))
    pkt[18] = UInt8((part >> 1) & 0xFF)
    pkt[19] = UInt8((part >> 9) & 0xFF)
    for (i, b) in payload.enumerated() { pkt[20 + i] = b }
    return pkt
}

private func makeConfirmDatagram(session: UInt16) -> [UInt8] {
    var pkt = [UInt8](repeating: 0, count: 12)
    let lenWord = UInt16(12) | 0x8000
    pkt[0] = UInt8(lenWord & 0xFF)
    pkt[1] = UInt8(lenWord >> 8)
    pkt[2] = UInt8(session & 0xFF)
    pkt[3] = UInt8(session >> 8)
    pkt[6] = 0 // confirmed
    pkt[7] = LiveProtocol.headerXOR(pkt)
    return pkt
}

private final class FakeShell: GogglesShell, @unchecked Sendable {
    let lock = NSLock()
    var commands: [String] = []
    var replies: [String: String] = [:]

    func run(_ command: String, timeout: Double) throws(Interrupted) -> String {
        lock.withLock {
            commands.append(command)
            return replies[command] ?? ""
        }
    }
    func readBytes(_ command: String, timeout: Double) throws(Interrupted) -> [UInt8] { [] }
    func push(_ file: URL, to remote: String) throws(TransferError) {}
    func forward(port: UInt16) throws(TransferError) {}
}

private final class FakeReceiveSource: ReceiveSource, @unchecked Sendable {
    let name = "fake"
    var dropped = 0
    private let lock = NSLock()
    private var units: [[UInt8]]
    var closed = false

    init(units: [[UInt8]]) { self.units = units }
    func ready() -> Bool { true }
    func open() throws {}
    func read() throws -> [UInt8]? {
        let next = lock.withLock { units.isEmpty ? nil : units.removeFirst() }
        if next == nil { Thread.sleep(forTimeInterval: 0.02) }
        return next
    }
    func restart() throws {}
    func close() { lock.withLock { closed = true } }
}

@Suite("GogglesReceive LiveProtocol, H.264, ShareSwitch, Recorder & Session")
struct GogglesReceiveTests {
    @Test("LiveProtocol handshake, out-of-order reassembly, ACK, and splitLiveDatagrams")
    func liveProtocolAndSplit() throws {
        let proto = LiveProtocol(session: 0x1234)
        let hs = proto.createHandshake()
        #expect(hs.count == 48)
        #expect(hs[7] == LiveProtocol.headerXOR(hs))

        let conf = makeConfirmDatagram(session: 0x1234)
        let confRes = proto.accept(conf)
        #expect(confRes.confirmed)
        #expect(confRes.video == nil)

        // Out-of-order 2-part unit across sequence wrap-around (0xFFF8 + 0x0000)
        let p1 = makeVideoDatagram(session: 0x1234, sequence: 0x0000, part: 1, count: 2, payload: [4, 5, 6])
        let p0 = makeVideoDatagram(session: 0x1234, sequence: 0xFFF8, part: 0, count: 2, payload: [1, 2, 3])
        let r1 = proto.accept(p1)
        #expect(r1.video == nil)
        #expect(r1.acknowledgement?.count == 30)
        let r0 = proto.accept(p0)
        #expect(r0.video == [1, 2, 3, 4, 5, 6])
        #expect(r0.acknowledgement == nil)

        // Split relay stream back into datagrams
        let stream = conf + p0 + p1 + [0x0C, 0x80] // trailing partial header
        let split = try splitLiveDatagrams(stream)
        #expect(split.datagrams.count == 3)
        #expect(split.consumed == conf.count + p0.count + p1.count)
    }

    @Test("ReceiveH264 injects recovery point SEI after SPS/PPS when no IDR is present")
    func recoveryPointInjection() {
        let sps: [UInt8] = [0, 0, 0, 1, 0x67, 0x64, 0x00, 0x2A, 0xAC, 0xD9, 0x40, 0x78, 0x02, 0x27, 0xE5, 0xC0, 0x44, 0x00, 0x00, 0x03, 0x00, 0x04, 0x00, 0x00, 0x03, 0x00, 0xF0, 0x3C, 0x60, 0xC6, 0x58]
        let pps: [UInt8] = [0, 0, 0, 1, 0x68, 0xEB, 0xEC, 0xB2, 0x2C]
        let nonIDR: [UInt8] = [0, 0, 0, 1, 0x41, 0x9A, 0x24]
        let unit = sps + pps + nonIDR

        #expect(ReceiveH264.hasSPS(unit))
        #expect(!ReceiveH264.hasIDR(unit))
        #expect(!ReceiveH264.hasRecoveryPoint(unit))
        #expect(ReceiveH264.pictures(unit) == 1)

        let dims = ReceiveH264.unitSize(unit)
        #expect(dims?.width == 1920 && dims?.height == 1080)

        let patched = ReceiveH264.withRecoveryPoint(unit)
        #expect(patched.inserted)
        #expect(ReceiveH264.hasRecoveryPoint(patched.data))
        // Second call is a no-op
        let again = ReceiveH264.withRecoveryPoint(patched.data)
        #expect(!again.inserted)
        #expect(again.data == patched.data)
    }

    @Test("ShareSwitch validates test_binder menu 8/9 before touching tile and restores only when switched")
    func shareSwitchSafety() {
        let badMenu = FakeShell()
        badMenu.replies[ShareSwitch.menuCommand] = "  5 : Format storage\n  8 : Reboot\n"
        let swBad = ShareSwitch(shell: badMenu)
        #expect(!swBad.switchOn())
        #expect(badMenu.commands == [ShareSwitch.menuCommand])

        let good = FakeShell()
        good.replies[ShareSwitch.menuCommand] = "   8 : Set parameter   \r\n   9 : Get parameter   \r\n"
        good.replies[ShareSwitch.readCommand] = "get param succeed: valInt 0 valBool 0\n"
        good.replies[ShareSwitch.onCommand] = "cmd excute succeed\n"
        good.replies[ShareSwitch.offCommand] = "cmd excute succeed\n"

        // Make second read confirm 1
        final class StatefulShell: GogglesShell, @unchecked Sendable {
            var state = 0
            var cmds: [String] = []
            func run(_ command: String, timeout: Double) throws(Interrupted) -> String {
                cmds.append(command)
                if command == ShareSwitch.menuCommand { return "  8 : Set parameter\n  9 : Get parameter\n" }
                if command == ShareSwitch.readCommand { return "get param succeed: valInt \(state) valBool \(state)\n" }
                if command == ShareSwitch.onCommand { state = 1; return "cmd excute succeed\n" }
                if command == ShareSwitch.offCommand { state = 0; return "cmd excute succeed\n" }
                return ""
            }
            func readBytes(_ command: String, timeout: Double) throws(Interrupted) -> [UInt8] { [] }
            func push(_ file: URL, to remote: String) throws(TransferError) {}
            func forward(port: UInt16) throws(TransferError) {}
        }
        let sShell = StatefulShell()
        let sw = ShareSwitch(shell: sShell)
        #expect(sw.switchOn())
        #expect(sw.switched)
        #expect(sShell.state == 1)
        sw.switchBack()
        #expect(!sw.switched)
        #expect(sShell.state == 0)
    }

    @Test("ReceiveRecorder starts at SPS, keeps .h264 when remux fails or under MIN_MP4_SHARE, and removes on valid MP4")
    func recorderSafety() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("recv-rec-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let spsUnit: [UInt8] = [0, 0, 0, 1, 0x67, 0x64, 0x00, 0x2A] + [UInt8](repeating: 0x11, count: 200)
        let nonSPS: [UInt8] = [0, 0, 0, 1, 0x41, 0x9A, 0x24]

        // Case 1: ffmpeg returns 0 but writes a tiny 10-byte broken MP4 -> raw .h264 MUST be kept!
        let r1 = try ReceiveRecorder(folder: tmp)
        try r1.write(nonSPS, at: 1.0)
        #expect(!r1.started)
        try r1.write(spsUnit, at: 1.1)
        #expect(r1.started && r1.recoveryPointInserted)
        let res1 = r1.finish(ffmpeg: "/fake/ffmpeg") { _, args in
            if let out = args.last { try? Data(repeating: 0xAA, count: 10).write(to: URL(fileURLWithPath: out)) }
            return (0, "")
        }
        if case .failed(let file, _) = res1 {
            #expect(file.hasSuffix(".h264"))
            #expect(FileManager.default.fileExists(atPath: file))
        } else {
            Issue.record("Expected failed remux keeping .h264, got \(res1)")
        }

        // Case 2: valid MP4 >= 50% size -> .mp4 kept and .h264 deleted
        let r2 = try ReceiveRecorder(folder: tmp)
        try r2.write(spsUnit, at: 2.0)
        let res2 = r2.finish(ffmpeg: "/fake/ffmpeg") { _, args in
            if let out = args.last { try? Data(repeating: 0xBB, count: 220).write(to: URL(fileURLWithPath: out)) }
            return (0, "")
        }
        if case .saved(let file, _) = res2 {
            #expect(file.hasSuffix(".mp4"))
            #expect(FileManager.default.fileExists(atPath: file))
            #expect(!FileManager.default.fileExists(atPath: r2.path.path))
        } else {
            Issue.record("Expected saved MP4, got \(res2)")
        }
    }

    @Test("ScreencastWire Reader skips stale bytes, syncs on INFO magic, and parses FRAM records")
    func screencastReader() throws {
        let nonce: UInt32 = 0xCAFEBABE
        let reader = ScreencastWire.Reader(nonce: nonce)
        var infoBody = [UInt8]()
        for v: UInt32 in [ScreencastWire.version, nonce, 1920, 1080, 60, 1] {
            withUnsafeBytes(of: v.bigEndian) { infoBody.append(contentsOf: $0) }
        }
        let infoRec = ScreencastWire.record(tag: "INFO", body: infoBody)
        let framRec = ScreencastWire.record(tag: "FRAM", body: [UInt8](repeating: 0, count: 12) + [0, 0, 0, 1, 0x65])
        let stale: [UInt8] = [0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01]

        let records = try reader.feed(stale + infoRec + framRec)
        #expect(reader.synced)
        #expect(reader.skipped == stale.count)
        #expect(records.count == 2)
        #expect(records[0].tag == "INFO")
        #expect(records[1].tag == "FRAM")
    }

    @Test("ReceiveSession streams live units, updates status JSON, and closes source cleanly on Stop")
    func receiveSessionLifecycle() {
        let sps: [UInt8] = [0, 0, 0, 1, 0x67, 0x64, 0x00, 0x2A, 0xAC, 0xD9, 0x40, 0x78, 0x02, 0x27, 0xE5, 0xC0, 0x44, 0x00, 0x00, 0x03, 0x00, 0x04, 0x00, 0x00, 0x03, 0x00, 0xF0, 0x3C, 0x60, 0xC6, 0x58, 0, 0, 0, 1, 0x65, 0x88]
        let src = FakeReceiveSource(units: [sps, sps])
        let seen = Locked(0)
        let session = ReceiveSession(source: src, onUnit: { _ in seen.with { $0 += 1 } })
        session.start()
        let deadline = Date(timeIntervalSinceNow: 3)
        while seen.value < 2 && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
        #expect(seen.value == 2)
        let live = session.currentStatus()
        #expect(live.phase == .live)
        #expect(live.width == 1920 && live.height == 1080)
        #expect(live.jsonLine().contains("\"event\":\"receive\""))
        session.stop(waitSeconds: 3)
        #expect(src.closed)
        #expect(session.currentStatus().phase == .idle)
    }
}
