// End-to-end Virtual Flight session for DJI Goggles Integra (ZV901) and DJI Goggles 2 (ZV900).
// Uses GuardedTransport (stage 1 identity -> stage 2 simulator mode + heartbeat + 56 KB guarded video).
// Zero service mode, zero ADB, zero writes to the goggles.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import GogglesStream
import GogglesUSB

/// Adapts any `BulkLink` from `GogglesUSB` to `BridgeRawTransport`.
public final class BulkLinkBridgeTransport<Link: BulkLink>: BridgeRawTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let link: Link

    public init(link: Link) {
        self.link = link
    }

    public func write(_ bytes: [UInt8], timeoutMilliseconds: Int) throws {
        try lock.withLock { try link.write(bytes, timeoutMilliseconds: timeoutMilliseconds) }
    }

    public func read(timeoutMilliseconds: Int) throws -> [UInt8] {
        try lock.withLock { try link.read(timeoutMilliseconds: timeoutMilliseconds) }
    }

    public func close() {
        lock.withLock { link.close() }
    }
}

public struct BridgeOptions: Equatable, Sendable {
    public var fps: Int = 60
    public var megabits: Double = 16.0
    public var goggles2Consent: Bool = false
    public var gogglesName: String? = nil
    public var maxSeconds: Double? = nil

    public init(
        fps: Int = 60,
        megabits: Double = 16.0,
        goggles2Consent: Bool = false,
        gogglesName: String? = nil,
        maxSeconds: Double? = nil
    ) {
        self.fps = fps
        self.megabits = megabits
        self.goggles2Consent = goggles2Consent
        self.gogglesName = gogglesName
        self.maxSeconds = maxSeconds
    }
}

public struct BridgeStats: Equatable, Sendable {
    public var model: BridgeModel
    public var framesSent: Int = 0
    public var framesDropped: Int = 0
    public var bytesSent: Int = 0
}

public final class BridgeSession<Bus: USBBus & Sendable>: Sendable {
    public static var probeSequence: UInt16 { 0x2700 }
    public static var probeWindowSeconds: Double { 2.0 }
    public static var probeReadMilliseconds: Int { 100 }
    public static var probeMaxReads: Int { 25 }
    public static var heartbeatIntervalSeconds: Double { 1.0 }

    private let bus: Bus
    private let signal: StopSignal
    private let options: BridgeOptions
    private let clock: @Sendable () -> Double
    private let log: @Sendable (String) -> Void

    public init(
        bus: Bus,
        signal: StopSignal = StopSignal(),
        options: BridgeOptions = BridgeOptions(),
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
        log: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.bus = bus
        self.signal = signal
        self.options = options
        self.clock = clock
        self.log = log
    }

    /// Stage 1 identity probe: writes ONLY the identity template once and reads until reply or deadline.
    public static func probeIdentity(
        transport: GuardedTransport,
        sequence: UInt16 = probeSequence,
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime }
    ) throws -> BridgeIdentity? {
        try transport.write(BridgeProtocol.buildControlPacket(.identity, sequence: sequence))
        var buffer: [UInt8] = []
        let deadline = clock() + probeWindowSeconds
        for _ in 0..<probeMaxReads {
            let chunk = (try? transport.read(timeoutMilliseconds: probeReadMilliseconds)) ?? []
            if !chunk.isEmpty {
                buffer.append(contentsOf: chunk)
                if buffer.count > 8192 { buffer.removeFirst(buffer.count - 8192) }
            }
            if let found = BridgeProtocol.matchIdentity(reply: buffer, sequence: sequence) {
                return found
            }
            if clock() >= deadline { break }
        }
        return nil
    }

    /// Opens the chosen DJI device (never guesses when multiple DJI devices are attached), probes identity,
    /// enters Virtual Flight simulator mode, and streams Annex-B H.264 frames from `source` until `signal` stops.
    @discardableResult
    public func stream(from source: any PictureSource) throws -> BridgeStats {
        do {
            try bus.checkForAssistant()
        } catch USBError.assistantRuns(let text) {
            throw BridgeError.assistantOpen(text)
        }

        let devices: [USBDeviceDescription]
        do {
            devices = try bus.devices()
        } catch {
            throw BridgeError.transportFailed("\(error)")
        }

        let target: USBDeviceDescription
        if let wanted = options.gogglesName, !wanted.isEmpty {
            guard let exact = devices.first(where: { $0.location == wanted || $0.productName == wanted }) else {
                throw BridgeError.noGoggles("Selected goggles (\(wanted)) are not connected on USB.")
            }
            target = exact
        } else if devices.isEmpty {
            throw BridgeError.noGoggles("No DJI goggles found on USB. Open More > DJI Virtual Flight on the goggles first.")
        } else if devices.count > 1 {
            throw BridgeError.multipleDevices("Several DJI devices are connected on USB. Connect only one pair of goggles.")
        } else {
            target = devices[0]
        }

        // Open control interface with endpoints matching DJI Virtual Flight.
        let frameStats = Locked<(sent: Int, dropped: Int, bytes: Int)>((0, 0, 0))
        var openedTransport: GuardedTransport?
        var identity: BridgeIdentity?
        for ep in Duml.endpoints {
            let iface = target.interfaces.first(where: {
                $0.endpoints.contains(ep.out) && $0.endpoints.contains(ep.in)
            })?.number ?? 4
            guard let link = try? bus.link(to: target, interface: iface, endpoints: ep) else { continue }
            do {
                try link.open()
            } catch {
                link.close()
                continue
            }
            let guarded = GuardedTransport(
                inner: BulkLinkBridgeTransport(link: link),
                clock: clock,
                onFrame: { bytes, _, sent in
                    frameStats.with { st in
                        if sent {
                            st.sent += 1
                            st.bytes += bytes
                        } else {
                            st.dropped += 1
                        }
                    }
                }
            )
            if let found = try? Self.probeIdentity(transport: guarded, clock: clock) {
                openedTransport = guarded
                identity = found
                break
            }
            guarded.close()
        }

        guard let transport = openedTransport, let found = identity else {
            throw BridgeError.noGoggles("The goggles did not answer the identity request. Open More > DJI Virtual Flight on the goggles.")
        }
        defer { transport.close() }

        guard let model = found.model else {
            if found.isGoggles3 {
                throw BridgeError.goggles3Answered("These are DJI Goggles 3 (\(found.text)). Use the Goggles 3 path instead of Virtual Flight bridge.")
            }
            throw BridgeError.identityRefused("Refused device \"\(found.text)\": only DJI Goggles Integra and DJI Goggles 2 use the Virtual Flight bridge.")
        }

        if model.requiresRiskConsent && !options.goggles2Consent {
            throw BridgeError.consentRequired("DJI Goggles 2 is experimental and requires explicit consent (--goggles2-consent).")
        }

        // Exact ZV900 / ZV901 verified on this open: open stage 2 and enter simulator mode.
        transport.openStage2()
        var seq: UInt16 = 1
        try transport.write(BridgeProtocol.buildControlPacket(.heartbeat, sequence: seq)); seq &+= 1
        try transport.write(BridgeProtocol.buildControlPacket(.simulatorMode, sequence: seq)); seq &+= 1
        log("\(model.displayName) ready on DJI Virtual Flight (no head tracking).")

        let sink = PictureSink(fps: options.fps, keyframeSeconds: 1, signal: signal)
        try source.start(fps: options.fps, megabits: options.megabits, keyframeSeconds: 1, sink: sink)
        defer { source.stop() }

        var lastHeartbeat = clock()
        var frameIndex: UInt16 = 0
        let startTime = clock()

        while !signal.wasRequested {
            if let maxS = options.maxSeconds, clock() - startTime >= maxS {
                signal.request()
                break
            }
            if let next = sink.takeNext() {
                let now = clock()
                if now - lastHeartbeat >= Self.heartbeatIntervalSeconds {
                    let hbSeq = seq
                    seq &+= 1
                    try transport.write(BridgeProtocol.buildControlPacket(.heartbeat, sequence: hbSeq))
                    lastHeartbeat = now
                }
                let idx = frameIndex
                frameIndex &+= 1
                let packets = BridgeProtocol.packetizeVideoFrame(next.picture, frameIndex: idx, startingSequence: &seq)
                try transport.write(packets)
                continue
            }
            if let failure = sink.failure {
                if failure.isFinal { break }
                throw BridgeError.transportFailed(failure.text)
            }
            _ = signal.wait(until: signal.now + 0.05, graceAfterStop: 0) { sink.hasPending }
        }

        let counts = frameStats.value
        return BridgeStats(model: model, framesSent: counts.sent, framesDropped: counts.dropped, bytesSent: counts.bytes)
    }
}
