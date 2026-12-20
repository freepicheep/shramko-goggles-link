// Two-stage outgoing DUML V1 allowlist guard and 56 KB frame guard for DJI Goggles 2 / Integra.
// Ported from orchestrator/bridge_goggles2.py (`GuardedTransport`). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

/// Minimal raw USB transport needed by `GuardedTransport` (satisfied by `BulkLink` adapter or test doubles).
public protocol BridgeRawTransport: Sendable {
    func write(_ bytes: [UInt8], timeoutMilliseconds: Int) throws
    func read(timeoutMilliseconds: Int) throws -> [UInt8]
    func close()
}

public enum BridgeGuardEvent: Equatable, Sendable {
    case frameDropped(wireBytes: Int, frameBytes: Int, limit: Int, droppedCount: Int)
    case frameGuardStopped(wireBytes: Int, frameBytes: Int, limit: Int, droppedCount: Int)
}

/// Wraps a USB link with strict stage 1/2 template enforcement and the 56,000-byte frame guard.
public final class GuardedTransport: Sendable {
    public static let dropLimit = 3
    public static let dropWindowSeconds = 10.0
    public static let resyncLimitSeconds = 3.0

    private struct State: Sendable {
        var stage: BridgeGuardStage
        var frameBytes = 0
        var frameWritten = false
        var frameDropping = false
        var frameKey = false
        var resync = false
        var resyncSince: Double?
        var resyncFrame: (wire: Int, frame: Int) = (0, 0)
        var drops: [Double] = []
        var stopped: String?
        var sent: [Duml.Kind: Int] = [:]
    }

    private let inner: any BridgeRawTransport
    private let limit: Int
    private let clock: @Sendable () -> Double
    private let onEvent: (@Sendable (BridgeGuardEvent) -> Void)?
    private let onFrame: (@Sendable (_ frameBytes: Int, _ keyframe: Bool, _ sent: Bool) -> Void)?
    private let state: Locked<State>

    public init(
        inner: any BridgeRawTransport,
        limit: Int = BridgeConstants.maxFrameBytes,
        stage: BridgeGuardStage = .stage1,
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
        onEvent: (@Sendable (BridgeGuardEvent) -> Void)? = nil,
        onFrame: (@Sendable (_ frameBytes: Int, _ keyframe: Bool, _ sent: Bool) -> Void)? = nil
    ) {
        self.inner = inner
        self.limit = min(limit, BridgeConstants.maxFrameBytes)
        self.clock = clock
        self.onEvent = onEvent
        self.onFrame = onFrame
        self.state = Locked(State(stage: stage))
    }

    public var stage: BridgeGuardStage { state.value.stage }
    public var sentCounts: [Duml.Kind: Int] { state.value.sent }

    /// Opens stage 2 ONLY after an exact Goggles 2 / Integra identity reply on this open.
    public func openStage2() {
        state.with { $0.stage = .stage2 }
    }

    public func write(_ data: [UInt8], timeoutMilliseconds: Int = 1000) throws {
        let stageResult: Result<BridgeGuardStage, BridgeError> = state.with { s in
            if let stopped = s.stopped { return .failure(.frameTooLarge(stopped)) }
            return .success(s.stage)
        }
        let currentStage = try stageResult.get()
        let parsed = try BridgeProtocol.checkOutgoing(data, stage: currentStage)
        guard let first = parsed.first else { return }

        if first.packet.command != BridgeTemplateName.video.command {
            try inner.write(data, timeoutMilliseconds: timeoutMilliseconds)
            state.with { s in
                for (p, _) in parsed {
                    s.sent[p.command, default: 0] += 1
                }
            }
            return
        }

        // Video packets: apply 56 KB frame guard + keyframe resync across writes.
        var toWrite: [UInt8] = []
        var completed: [(bytes: Int, key: Bool, sent: Bool)] = []
        var eventsToEmit: [BridgeGuardEvent] = []
        var stopError: BridgeError?

        state.with { s in
            var keep: [Int] = []
            var frame = s.frameBytes
            var written = s.frameWritten
            var dropping = s.frameDropping
            var start = 0

            for (i, entry) in parsed.enumerated() {
                let p = entry.packet
                let chunkSize = p.payload.count - BridgeConstants.videoHeaderBytes
                let isLast = p.payload[BridgeConstants.videoLastOffset] != 0

                if frame == 0 && !dropping {
                    start = keep.count
                    written = false
                    s.frameKey = BridgeProtocol.startsKeyframe(p.payload)
                    if s.resync {
                        if let since = s.resyncSince, clock() - since >= Self.resyncLimitSeconds {
                            let (wire, fb) = s.resyncFrame
                            let msg = "A frame larger than the goggles accept (over \(limit) bytes) reached the guard; it was not sent. The stream stopped; lower the bitrate (--mbit 16)"
                            s.stopped = msg
                            eventsToEmit.append(.frameGuardStopped(wireBytes: wire, frameBytes: fb, limit: limit, droppedCount: 1))
                            stopError = .frameTooLarge(msg)
                            break
                        }
                        if s.frameKey {
                            s.resync = false
                            s.resyncSince = nil
                        } else {
                            dropping = true
                        }
                    }
                }

                frame += chunkSize
                if !dropping && frame > limit {
                    let wire = BridgeProtocol.wireLimit(frameBytes: frame)
                    if written {
                        let msg = "A frame over \(limit) bytes exceeded the limit mid-write; they were not sent. The stream stopped; lower the bitrate (--mbit 16)"
                        s.stopped = msg
                        eventsToEmit.append(.frameGuardStopped(
                            wireBytes: wire, frameBytes: frame, limit: limit, droppedCount: max(1, s.drops.count)
                        ))
                        stopError = .frameTooLarge(msg)
                        break
                    }
                    // Whole-frame drop before any byte of this frame was written.
                    keep.removeSubrange(start..<keep.count)
                    dropping = true
                    s.resync = true
                    let now = clock()
                    if s.resyncSince == nil {
                        s.resyncSince = now
                        s.resyncFrame = (wire, frame)
                    }
                    s.drops = s.drops.filter { now - $0 < Self.dropWindowSeconds } + [now]
                    eventsToEmit.append(.frameDropped(wireBytes: wire, frameBytes: frame, limit: limit, droppedCount: s.drops.count))
                    if s.drops.count >= Self.dropLimit {
                        let msg = "\(s.drops.count) frames over \(limit) bytes within \(Int(Self.dropWindowSeconds)) s; they were not sent. The stream stopped; lower the bitrate (--mbit 16)"
                        s.stopped = msg
                        eventsToEmit.append(.frameGuardStopped(
                            wireBytes: wire, frameBytes: frame, limit: limit, droppedCount: max(1, s.drops.count)
                        ))
                        stopError = .frameTooLarge(msg)
                        break
                    }
                }

                if !dropping {
                    keep.append(i)
                }

                if isLast {
                    completed.append((frame, s.frameKey, !dropping))
                    frame = 0
                    written = false
                    dropping = false
                }
            }

            if stopError == nil {
                for idx in keep {
                    toWrite += data[parsed[idx].span]
                    s.sent[parsed[idx].packet.command, default: 0] += 1
                }
                s.frameBytes = frame
                s.frameDropping = dropping
                s.frameWritten = frame > 0 && !dropping && (written || keep.count > start)
            }
        }

        for ev in eventsToEmit { onEvent?(ev) }
        if let stopError { throw stopError }
        if !toWrite.isEmpty {
            try inner.write(toWrite, timeoutMilliseconds: timeoutMilliseconds)
        }
        if let onFrame {
            for item in completed { onFrame(item.bytes, item.key, item.sent) }
        }
    }

    public func read(timeoutMilliseconds: Int = 100) throws -> [UInt8] {
        try inner.read(timeoutMilliseconds: timeoutMilliseconds)
    }

    public func close() {
        inner.close()
    }
}
