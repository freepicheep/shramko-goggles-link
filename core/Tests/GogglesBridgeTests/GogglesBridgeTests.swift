import Foundation
import Testing
import GogglesBridge
import GogglesProtocol
import GogglesStream
import GogglesUSB

// MARK: - Test doubles

private final class FakeRawTransport: BridgeRawTransport, Sendable {
    let written = Locked<[[UInt8]]>([])
    let replies = Locked<[[UInt8]]>([])
    let closed = Locked(false)

    init(replies: [[UInt8]] = []) {
        self.replies.value = replies
    }

    func write(_ bytes: [UInt8], timeoutMilliseconds: Int) throws {
        written.with { $0.append(bytes) }
    }

    func read(timeoutMilliseconds: Int) throws -> [UInt8] {
        replies.with { queue in
            queue.isEmpty ? [] : queue.removeFirst()
        }
    }

    func close() {
        closed.value = true
    }
}

private final class FakeBulkLink: BulkLink, @unchecked Sendable {
    let endpoints: Duml.Endpoints
    let interface: Int
    let written = Locked<[[UInt8]]>([])
    let replies = Locked<[[UInt8]]>([])
    let closed = Locked(false)

    init(interface: Int = 4, endpoints: Duml.Endpoints = Duml.endpoints[0], replies: [[UInt8]] = []) {
        self.interface = interface
        self.endpoints = endpoints
        self.replies.value = replies
    }

    func open() throws(USBError) {}
    func close() { closed.value = true }
    func write(_ bytes: [UInt8], timeoutMilliseconds: Int) throws(USBError) {
        written.with { $0.append(bytes) }
    }
    func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
        replies.with { $0.isEmpty ? [] : $0.removeFirst() }
    }
}

private final class FakeBridgeBus: USBBus, Sendable {
    let deviceList: [USBDeviceDescription]
    let replyBytes: [UInt8]
    let assistantMessage: String?
    let openedLinks = Locked<[FakeBulkLink]>([])

    init(devices: [USBDeviceDescription], reply: [UInt8] = [], assistantMessage: String? = nil) {
        self.deviceList = devices
        self.replyBytes = reply
        self.assistantMessage = assistantMessage
    }

    func devices() throws(USBError) -> [USBDeviceDescription] { deviceList }
    func checkForAssistant() throws(USBError) {
        if let assistantMessage { throw .assistantRuns(assistantMessage) }
    }
    func link(to device: USBDeviceDescription, interface: Int, endpoints: Duml.Endpoints) throws(USBError) -> FakeBulkLink {
        let link = FakeBulkLink(interface: interface, endpoints: endpoints, replies: replyBytes.isEmpty ? [] : [replyBytes])
        openedLinks.with { $0.append(link) }
        return link
    }
}

private final class ScriptedPictureSource: PictureSource {
    let capture = "test"
    let encoder = "fake"
    let frames: [(bytes: [UInt8], keyframe: Bool)]

    init(frames: [(bytes: [UInt8], keyframe: Bool)]) {
        self.frames = frames
    }

    func start(fps: Int, megabits: Double, keyframeSeconds: Int, sink: PictureSink) throws {
        for frame in frames {
            sink.deliver(frame.bytes, isKey: frame.keyframe)
        }
        sink.fail(SourceFailure("done", isFinal: true))
    }

    func requestKeyPicture() {}
    func stop() {}
    func stillPicture(saying text: String) -> [UInt8]? { nil }
}

private func makeIdentityReply(_ text: String, sequence: UInt16 = BridgeSession<FakeBridgeBus>.probeSequence, status: UInt8 = 0) -> [UInt8] {
    let body: [UInt8] = [
        BridgeConstants.goggles1,
        BridgeConstants.hostAddr,
        UInt8(sequence & 0xFF),
        UInt8(sequence >> 8),
        BridgeConstants.responseBit,
        BridgeTemplateName.identity.command.set,
        BridgeTemplateName.identity.command.id,
        status,
    ] + Array(text.utf8) + [0x00]
    return Duml.frame(body)
}

private func makeKeyframe(size: Int) -> [UInt8] {
    var bytes: [UInt8] = [0x00, 0x00, 0x00, 0x01, 0x67, 0x42, 0x00, 0x28, 0x00, 0x00, 0x00, 0x01, 0x65]
    if size > bytes.count {
        bytes.append(contentsOf: repeatElement(UInt8(0xAA), count: size - bytes.count))
    }
    return Array(bytes.prefix(size))
}

private func makePFrame(size: Int) -> [UInt8] {
    var bytes: [UInt8] = [0x00, 0x00, 0x00, 0x01, 0x41]
    if size > bytes.count {
        bytes.append(contentsOf: repeatElement(UInt8(0x55), count: size - bytes.count))
    }
    return Array(bytes.prefix(size))
}

private func makeDevice(_ name: String = "usb-1") -> USBDeviceDescription {
    USBDeviceDescription(
        productName: "e3t-serial",
        location: name,
        release: 0x0100,
        interfaces: [USBInterface(number: 4, class: 0xFF, subclass: 0x43, protocol: 0x01, endpoints: [0x03, 0x84])]
    )
}

// MARK: - Protocol & Template Tests

@Suite("GogglesBridge Protocol & Guard")
struct GogglesBridgeTests {
    @Test("Control packet templates round-trip and match stage rules")
    func controlTemplates() throws {
        let identity = BridgeProtocol.buildControlPacket(.identity, sequence: 0x2700)
        #expect(identity == Duml.identityRequest(sequence: 0x2700))

        let parsed = try BridgeProtocol.checkOutgoing(identity, stage: .stage1)
        #expect(parsed.count == 1)
        #expect(BridgeProtocol.template(of: parsed[0].packet) == .identity)

        let heartbeat = BridgeProtocol.buildControlPacket(.heartbeat, sequence: 1)
        let sim = BridgeProtocol.buildControlPacket(.simulatorMode, sequence: 2)

        // Stage 1 refuses heartbeat and simulator mode.
        #expect(throws: BridgeError.self) {
            _ = try BridgeProtocol.checkOutgoing(heartbeat, stage: .stage1)
        }
        #expect(throws: BridgeError.self) {
            _ = try BridgeProtocol.checkOutgoing(sim, stage: .stage1)
        }

        // Stage 2 allows heartbeat and simulator mode.
        let hbParsed = try BridgeProtocol.checkOutgoing(heartbeat, stage: .stage2)
        #expect(BridgeProtocol.template(of: hbParsed[0].packet) == .heartbeat)
        let simParsed = try BridgeProtocol.checkOutgoing(sim, stage: .stage2)
        #expect(BridgeProtocol.template(of: simParsed[0].packet) == .simulatorMode)
    }

    @Test("Guard NEVER allows service mode (07/64), altered payload, wrong CRC, or mixed video+control")
    func guardBlocksForbiddenPackets() throws {
        let serviceMode = Duml.serviceModeRequest(sequence: 0x2711)
        #expect(throws: BridgeError.self) {
            _ = try BridgeProtocol.checkOutgoing(serviceMode, stage: .stage1)
        }
        #expect(throws: BridgeError.self) {
            _ = try BridgeProtocol.checkOutgoing(serviceMode, stage: .stage2)
        }

        // Tamper checksum on identity packet.
        var badCRC = BridgeProtocol.buildControlPacket(.identity, sequence: 1)
        badCRC[badCRC.count - 1] ^= 0xFF
        #expect(throws: BridgeError.self) {
            _ = try BridgeProtocol.checkOutgoing(badCRC, stage: .stage2)
        }

        // Mix control + video in a single write.
        var seq: UInt16 = 10
        let video = BridgeProtocol.packetizeVideoFrame(makeKeyframe(size: 64), frameIndex: 0, startingSequence: &seq)
        let mixed = BridgeProtocol.buildControlPacket(.heartbeat, sequence: 9) + video
        #expect(throws: BridgeError.self) {
            _ = try BridgeProtocol.checkOutgoing(mixed, stage: .stage2)
        }
    }

    @Test("Identity matching accepts only exact E3T ZV900 / E3T ZV901 and flags ZV902 as Goggles 3")
    func identityMatching() {
        let g2 = BridgeProtocol.matchIdentity(reply: makeIdentityReply("E3T ZV900 01.08.00"), sequence: 0x2700)
        #expect(g2?.model == .goggles2)
        #expect(g2?.isGoggles3 == false)

        let integra = BridgeProtocol.matchIdentity(reply: makeIdentityReply("E3T ZV901 01.05.00"), sequence: 0x2700)
        #expect(integra?.model == .integra)

        let g3 = BridgeProtocol.matchIdentity(reply: makeIdentityReply("E3T ZV902 01.00.0600"), sequence: 0x2700)
        #expect(g3?.model == nil)
        #expect(g3?.isGoggles3 == true)

        // Wrong sequence is ignored.
        #expect(BridgeProtocol.matchIdentity(reply: makeIdentityReply("E3T ZV901", sequence: 0x2701), sequence: 0x2700) == nil)
        // Lowercase is rejected (strict case-sensitive D11).
        let lower = BridgeProtocol.matchIdentity(reply: makeIdentityReply("e3t zv901"), sequence: 0x2700)
        #expect(lower?.model == nil)
        // Prefix confusion (ZV9010) is rejected.
        let extra = BridgeProtocol.matchIdentity(reply: makeIdentityReply("E3T ZV9010"), sequence: 0x2700)
        #expect(extra?.model == nil)
    }

    @Test("56 KB FrameGuard drops oversized frame whole, drops P-frames until next IDR, then resumes")
    func frameGuardDropsAndResyncs() throws {
        let now = Locked(100.0)
        let events = Locked<[BridgeGuardEvent]>([])
        let inner = FakeRawTransport()
        let guardTx = GuardedTransport(
            inner: inner,
            stage: .stage2,
            clock: { now.value },
            onEvent: { ev in events.with { $0.append(ev) } }
        )

        var seq: UInt16 = 1
        // 1. Normal keyframe passes.
        let kf1 = BridgeProtocol.packetizeVideoFrame(makeKeyframe(size: 1200), frameIndex: 0, startingSequence: &seq)
        try guardTx.write(kf1)
        #expect(inner.written.value.count == 1)

        // 2. Oversized 60 KB frame is dropped whole (nothing written to USB).
        let huge = BridgeProtocol.packetizeVideoFrame(makePFrame(size: 60_000), frameIndex: 1, startingSequence: &seq)
        try guardTx.write(huge)
        #expect(inner.written.value.count == 1)
        #expect(events.value.count == 1)

        // 3. Subsequent P-frame while waiting for resync is also dropped.
        now.value += 0.1
        let p2 = BridgeProtocol.packetizeVideoFrame(makePFrame(size: 1000), frameIndex: 2, startingSequence: &seq)
        try guardTx.write(p2)
        #expect(inner.written.value.count == 1)

        // 4. Next keyframe clears resync and is sent.
        now.value += 0.1
        let kf2 = BridgeProtocol.packetizeVideoFrame(makeKeyframe(size: 1500), frameIndex: 3, startingSequence: &seq)
        try guardTx.write(kf2)
        #expect(inner.written.value.count == 2)
    }

    @Test("56 KB FrameGuard aborts stream on 3 oversized frames within 10 seconds")
    func frameGuardAbortsAfterThreeDrops() throws {
        let now = Locked(50.0)
        let inner = FakeRawTransport()
        let guardTx = GuardedTransport(inner: inner, stage: .stage2, clock: { now.value })

        var seq: UInt16 = 1
        // Drop 1 + resync
        try guardTx.write(BridgeProtocol.packetizeVideoFrame(makePFrame(size: 58_000), frameIndex: 0, startingSequence: &seq))
        now.value += 1.0
        try guardTx.write(BridgeProtocol.packetizeVideoFrame(makeKeyframe(size: 1000), frameIndex: 1, startingSequence: &seq))
        // Drop 2 + resync
        now.value += 1.0
        try guardTx.write(BridgeProtocol.packetizeVideoFrame(makePFrame(size: 58_000), frameIndex: 2, startingSequence: &seq))
        now.value += 1.0
        try guardTx.write(BridgeProtocol.packetizeVideoFrame(makeKeyframe(size: 1000), frameIndex: 3, startingSequence: &seq))
        // Drop 3 within 10 s -> aborts!
        now.value += 1.0
        #expect(throws: BridgeError.self) {
            try guardTx.write(BridgeProtocol.packetizeVideoFrame(makePFrame(size: 58_000), frameIndex: 4, startingSequence: &seq))
        }
        // Once stopped, even normal frames are refused.
        #expect(throws: BridgeError.self) {
            try guardTx.write(BridgeProtocol.packetizeVideoFrame(makeKeyframe(size: 500), frameIndex: 5, startingSequence: &seq))
        }
    }

    @Test("56 KB FrameGuard aborts when resync exceeds 3 seconds without a keyframe")
    func frameGuardAbortsOnResyncTimeout() throws {
        let now = Locked(10.0)
        let inner = FakeRawTransport()
        let guardTx = GuardedTransport(inner: inner, stage: .stage2, clock: { now.value })

        var seq: UInt16 = 1
        try guardTx.write(BridgeProtocol.packetizeVideoFrame(makePFrame(size: 57_000), frameIndex: 0, startingSequence: &seq))
        now.value += 3.5
        #expect(throws: BridgeError.self) {
            try guardTx.write(BridgeProtocol.packetizeVideoFrame(makePFrame(size: 500), frameIndex: 1, startingSequence: &seq))
        }
    }

    @Test("BridgeSession streams to Integra without consent, requires consent for Goggles 2, and refuses Goggles 3")
    func bridgeSessionModels() throws {
        // Integra succeeds without consent.
        let integraBus = FakeBridgeBus(devices: [makeDevice()], reply: makeIdentityReply("E3T ZV901 01.05"))
        let source = ScriptedPictureSource(frames: [
            (bytes: makeKeyframe(size: 1200), keyframe: true),
            (bytes: makePFrame(size: 800), keyframe: false),
        ])
        let stats = try BridgeSession(bus: integraBus, options: BridgeOptions(goggles2Consent: false)).stream(from: source)
        #expect(stats.model == .integra)
        #expect(stats.framesSent == 2)
        #expect(stats.framesDropped == 0)

        // Goggles 2 without consent throws .consentRequired.
        let g2BusNoConsent = FakeBridgeBus(devices: [makeDevice()], reply: makeIdentityReply("E3T ZV900 01.08"))
        #expect(throws: BridgeError.self) {
            _ = try BridgeSession(bus: g2BusNoConsent, options: BridgeOptions(goggles2Consent: false)).stream(from: source)
        }

        // Goggles 2 with consent succeeds.
        let g2BusConsent = FakeBridgeBus(devices: [makeDevice()], reply: makeIdentityReply("E3T ZV900 01.08"))
        let g2Stats = try BridgeSession(bus: g2BusConsent, options: BridgeOptions(goggles2Consent: true)).stream(from: source)
        #expect(g2Stats.model == .goggles2)
        #expect(g2Stats.framesSent == 2)

        // Goggles 3 is refused with .goggles3Answered.
        let g3Bus = FakeBridgeBus(devices: [makeDevice()], reply: makeIdentityReply("E3T ZV902 01.00"))
        do {
            _ = try BridgeSession(bus: g3Bus).stream(from: source)
            Issue.record("Expected goggles3Answered error")
        } catch let err as BridgeError {
            if case .goggles3Answered = err {} else { Issue.record("Unexpected error: \(err)") }
        }

        // Multiple USB devices without explicit selection are refused.
        let multiBus = FakeBridgeBus(devices: [makeDevice("usb-1"), makeDevice("usb-2")], reply: makeIdentityReply("E3T ZV901"))
        do {
            _ = try BridgeSession(bus: multiBus).stream(from: source)
            Issue.record("Expected multipleDevices error")
        } catch let err as BridgeError {
            if case .multipleDevices = err {} else { Issue.record("Unexpected error: \(err)") }
        }
    }
}
