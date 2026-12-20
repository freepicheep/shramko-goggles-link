import Foundation
import Testing
import GogglesPhone
import GogglesProtocol
import GogglesStream

// MARK: - Synthetic H.264 Annex-B bit writer for exact SPS / PPS / Slice tests

private struct BitWriter {
    var bytes: [UInt8] = []
    var bitCount: Int = 0

    mutating func u(_ value: UInt64, bits: Int) {
        for i in stride(from: bits - 1, through: 0, by: -1) {
            let bit = UInt8((value >> i) & 1)
            if (bitCount & 7) == 0 { bytes.append(0) }
            bytes[bytes.count - 1] |= bit << (7 - (bitCount & 7))
            bitCount += 1
        }
    }

    mutating func ue(_ value: UInt64) {
        let codeNum = value + 1
        var leadingZeros = 0
        var tmp = codeNum
        while tmp > 1 { tmp >>= 1; leadingZeros += 1 }
        u(0, bits: leadingZeros)
        u(codeNum, bits: leadingZeros + 1)
    }

    mutating func finish() -> [UInt8] {
        // RBSP trailing stop bit
        u(1, bits: 1)
        return bytes
    }
}

private func escapeRBSP(_ rbsp: [UInt8]) -> [UInt8] {
    var out: [UInt8] = []
    var zeros = 0
    for b in rbsp {
        if zeros >= 2 && b <= 3 {
            out.append(0x03)
            zeros = 0
        }
        out.append(b)
        zeros = (b == 0) ? (zeros + 1) : 0
    }
    return out
}

private func makeSPS(
    width: Int = 1920,
    height: Int = 1080,
    maxRef: UInt64 = 1,
    spsID: UInt64 = 0,
    fps: Int? = 60
) -> [UInt8] {
    var w = BitWriter()
    w.u(66, bits: 8)   // Baseline profile (non-high, simple path)
    w.u(0, bits: 8)    // constraint flags
    w.u(42, bits: 8)   // level 4.2
    w.ue(spsID)
    w.ue(4)            // log2_max_frame_num_minus4
    w.ue(0)            // poc_type = 0
    w.ue(4)            // log2_max_pic_order_cnt_lsb_minus4
    w.ue(maxRef)
    w.u(0, bits: 1)    // gaps_in_frame_num_value_allowed_flag
    let wMbs = (width + 15) / 16
    let hMbs = (height + 15) / 16
    w.ue(UInt64(wMbs - 1))
    w.ue(UInt64(hMbs - 1))
    w.u(1, bits: 1)    // frame_mbs_only_flag = 1
    w.u(1, bits: 1)    // direct_8x8_inference_flag
    let cropR = (wMbs * 16 - width) / 2
    let cropB = (hMbs * 16 - height) / 2
    if cropR > 0 || cropB > 0 {
        w.u(1, bits: 1)
        w.ue(0); w.ue(UInt64(cropR)); w.ue(0); w.ue(UInt64(cropB))
    } else {
        w.u(0, bits: 1)
    }
    if let fps {
        w.u(1, bits: 1) // vui_parameters_present_flag
        w.u(0, bits: 1) // aspect_ratio
        w.u(0, bits: 1) // overscan
        w.u(0, bits: 1) // video_signal_type
        w.u(0, bits: 1) // chroma_loc
        w.u(1, bits: 1) // timing_info_present_flag
        w.u(1, bits: 32)             // num_units_in_tick
        w.u(UInt64(fps * 2), bits: 32) // time_scale
        w.u(1, bits: 1) // fixed_frame_rate_flag
    } else {
        w.u(0, bits: 1)
    }
    return [0, 0, 0, 1, 0x67] + escapeRBSP(w.finish())
}

private func makePPS(ppsID: UInt64 = 0, spsID: UInt64 = 0, activeMinus1: UInt64 = 0) -> [UInt8] {
    var w = BitWriter()
    w.ue(ppsID)
    w.ue(spsID)
    w.u(0, bits: 1) // entropy_coding_mode_flag
    w.u(0, bits: 1) // bottom_field_pic_order_in_frame_present_flag
    w.ue(0)         // num_slice_groups_minus1
    w.ue(activeMinus1)
    return [0, 0, 0, 1, 0x68] + escapeRBSP(w.finish())
}

private func makeSlice(idr: Bool, sliceType: UInt64, ppsID: UInt64 = 0) -> [UInt8] {
    var w = BitWriter()
    w.ue(0)         // first_mb_in_slice
    w.ue(sliceType) // 0=P, 1=B, 2=I, 5=P, 6=B, 7=I
    w.ue(ppsID)
    let nalHeader: UInt8 = idr ? 0x65 : 0x41
    return [0, 0, 0, 1, nalHeader] + escapeRBSP(w.finish())
}

private let audNAL: [UInt8] = [0, 0, 0, 1, 0x09, 0xF0]

private func makeValidIDR(width: Int = 1920, height: Int = 1080, maxRef: UInt64 = 1, activeMinus1: UInt64 = 0, fps: Int? = 60) -> [UInt8] {
    audNAL + makeSPS(width: width, height: height, maxRef: maxRef, fps: fps) + makePPS(activeMinus1: activeMinus1) + makeSlice(idr: true, sliceType: 7)
}

private func makeValidPFrame(sliceType: UInt64 = 0, ppsID: UInt64 = 0) -> [UInt8] {
    audNAL + makeSlice(idr: false, sliceType: sliceType, ppsID: ppsID)
}

// MARK: - Tests

@Suite("GogglesPhone Gate, Listener & Relay")
struct GogglesPhoneTests {
    @Test("checkListenAddress allows loopback and private/link-local IPv4 and refuses 0.0.0.0 and public IPs")
    func listenAddressRules() throws {
        #expect(try PhoneNetwork.checkListenAddress("127.0.0.1") == "127.0.0.1")
        #expect(try PhoneNetwork.checkListenAddress("192.168.1.20") == "192.168.1.20")
        #expect(try PhoneNetwork.checkListenAddress("10.0.0.5") == "10.0.0.5")
        #expect(try PhoneNetwork.checkListenAddress("172.16.4.2") == "172.16.4.2")
        #expect(try PhoneNetwork.checkListenAddress("169.254.1.10") == "169.254.1.10")

        #expect(throws: PhoneStreamError.self) { _ = try PhoneNetwork.checkListenAddress("0.0.0.0") }
        #expect(throws: PhoneStreamError.self) { _ = try PhoneNetwork.checkListenAddress("8.8.8.8") }
        #expect(throws: PhoneStreamError.self) { _ = try PhoneNetwork.checkListenAddress("not-an-ip") }

        #expect(PhoneNetwork.maskIP("127.0.0.1") == "127.0.0.1")
        #expect(PhoneNetwork.maskIP("192.168.1.42") == "192.168.1.x")
    }

    @Test("StreamGate passes valid 1920x1080 1-ref no-B-frame stream and rejects violations")
    func streamGateChecks() throws {
        var gate = StreamGate(expectedFPS: 60)
        try gate.check(makeValidIDR())
        try gate.check(makeValidPFrame())

        // Wrong resolution (1280x720) -> refused.
        var wrongRes = StreamGate(expectedFPS: 60)
        #expect(throws: PhoneStreamError.self) {
            try wrongRes.check(makeValidIDR(width: 1280, height: 720))
        }

        // Too many reference frames in SPS (maxRef = 4) -> refused.
        var tooManyRefs = StreamGate(expectedFPS: 60)
        #expect(throws: PhoneStreamError.self) {
            try tooManyRefs.check(makeValidIDR(maxRef: 4))
        }

        // PPS active refs > 1 -> refused.
        var activeRefs = StreamGate(expectedFPS: 60)
        #expect(throws: PhoneStreamError.self) {
            try activeRefs.check(makeValidIDR(activeMinus1: 1))
        }

        // B-frame slice (sliceType = 1) -> refused.
        var bFrameGate = StreamGate(expectedFPS: 60)
        try bFrameGate.check(makeValidIDR())
        #expect(throws: PhoneStreamError.self) {
            try bFrameGate.check(makeValidPFrame(sliceType: 1))
        }

        // FPS > 100 in VUI -> refused.
        var fastGate = StreamGate(expectedFPS: 60)
        #expect(throws: PhoneStreamError.self) {
            try fastGate.check(makeValidIDR(fps: 120))
        }

        // Stream not starting with IDR -> refused.
        var noStartIDR = StreamGate(expectedFPS: 60)
        #expect(throws: PhoneStreamError.self) {
            try noStartIDR.check(makeValidPFrame())
        }

        // Missing keyframe for > rate frames -> refused.
        var gopGate = StreamGate(expectedFPS: 10)
        try gopGate.check(makeValidIDR(fps: 10))
        for _ in 0..<10 {
            try gopGate.check(makeValidPFrame())
        }
        #expect(throws: PhoneStreamError.self) {
            try gopGate.check(makeValidPFrame())
        }
    }

    @Test("PhoneReceiver pairs with constant-time code check and rejects wrong code")
    func pairingAndSplitting() throws {
        var bad = PhoneReceiver(pairingCode: "secret-123", expectedFPS: 60)
        #expect(throws: PhoneStreamError.self) {
            try bad.pair(line: Array("wrong-code\n".utf8))
        }

        var good = PhoneReceiver(pairingCode: "secret-123", expectedFPS: 60)
        try good.pair(line: Array("secret-123\r\n".utf8))
        let idr = makeValidIDR()
        let p = makeValidPFrame()
        let first = try good.feed(idr + p)
        #expect(first.count == 1)
        let last = try good.flush()
        #expect(last.count == 1)
    }

    @Test("PhonePictureSource accepts real loopback TCP pairing and delivers checked H.264 frames")
    func phonePictureSourceLoopback() throws {
        let signal = StopSignal()
        let sink = PictureSink(fps: 60, keyframeSeconds: 1, signal: signal)
        let source = PhonePictureSource(options: PhoneSourceOptions(
            bindAddress: "127.0.0.1",
            port: 0,
            pairingCode: "482910",
            expectedFPS: 60,
            acceptTimeoutSeconds: 5.0,
            pairingTimeoutSeconds: 5.0,
            recvTimeoutSeconds: 5.0
        ))
        try source.start(fps: 60, megabits: 16, keyframeSeconds: 1, sink: sink)
        defer { source.stop() }
        #expect(source.boundPort > 0)

        let client = try PhoneTCPConnection.connect(host: "127.0.0.1", port: source.boundPort)
        defer { client.close() }
        try client.writeAll(Array("482910\n".utf8) + makeValidIDR() + makeValidPFrame())
        client.shutdownWrite()

        var received = 0
        let deadline = signal.now + 3.0
        while received < 2 && signal.now < deadline {
            if sink.takeNext() != nil {
                received += 1
            } else {
                _ = signal.wait(until: signal.now + 0.1, graceAfterStop: 0) { sink.hasPending }
            }
        }
        #expect(received == 2, "failure=\(String(describing: sink.failure))")
    }

    @Test("ReverseRelay pipes bytes bidirectionally between devPort and pcPort and writes readyFile")
    func reverseRelayLoopback() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("relay-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let ready = tmpDir.appendingPathComponent("ready")

        let relay = try ReverseRelay(devPort: 0, pcPort: 0, readyFile: ready)
        defer { relay.stop() }

        let dev = try PhoneTCPConnection.connect(host: "127.0.0.1", port: relay.devPort)
        defer { dev.close() }
        let pc = try PhoneTCPConnection.connect(host: "127.0.0.1", port: relay.pcPort)
        defer { pc.close() }

        try dev.writeAll(Array("hello-from-goggles".utf8))
        let fromDev = try pc.read(maxBytes: 64, timeoutSeconds: 2.0)
        #expect(String(decoding: fromDev, as: UTF8.self) == "hello-from-goggles")

        try pc.writeAll(Array("hello-from-pc".utf8))
        let fromPC = try dev.read(maxBytes: 64, timeoutSeconds: 2.0)
        #expect(String(decoding: fromPC, as: UTF8.self) == "hello-from-pc")

        #expect(FileManager.default.fileExists(atPath: ready.path))
    }
}
