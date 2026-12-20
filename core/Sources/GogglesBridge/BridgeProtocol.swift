// DUML V1 Virtual Flight protocol for DJI Goggles Integra (ZV901) and DJI Goggles 2 (ZV900).
// Ported from orchestrator/bridge_goggles2.py (AGPL-3.0-or-later; packet layout matches goggles-bridge GPL-3.0).
// Nothing here ever sends service mode (07/64), ADB, or writes to goggles firmware.
import Foundation
import GogglesProtocol

public enum BridgeConstants {
    /// Never raised: a frame >= ~65 KB can leave Goggles 2 / Integra black until power-cycled.
    public static let maxFrameBytes = 56_000
    public static let v1Packet = 1023
    public static let v1Framing = 45
    public static let v1Chunk = 978
    public static let v1Header = 13
    public static let videoHeaderBytes = 32
    public static let videoLastOffset = 2

    public static let hostAddr: UInt8 = 10 | (1 << 5)      // 0x2A (10/1)
    public static let goggles0: UInt8 = 28                 // 0x1C (28/0)
    public static let goggles1: UInt8 = 28 | (1 << 5)      // 0x3C (28/1)
    public static let flagsControl: UInt8 = 0x40
    public static let flagsVideo: UInt8 = 0x00
    public static let responseBit: UInt8 = 0x80

    public static let fpsChoices = [60, 100]
    public static let bitrateChoices = [8, 10, 12, 16, 20, 24, 30, 32, 40]
    /// 1.8.1 (goggles-bridge 0.3.1 #54): optional user-supplied FFmpeg path, read for Goggles 2 (ZV900) only.
    public static let gogglesFFmpegEnv = "GOGGLES_FFMPEG"
    /// 1.8.1: optional override for Goggles 2 encoder command (`160` default).
    public static let bridgeEncEnv = "SHRAMKO_BRIDGE_ENC"
}

public enum BridgeModel: String, Equatable, Sendable, CaseIterable {
    case goggles2 = "ZV900"
    case integra = "ZV901"

    public var displayName: String {
        switch self {
        case .goggles2: "DJI Goggles 2"
        case .integra: "DJI Goggles Integra"
        }
    }

    /// Contract C1: Goggles 2 requires explicit risk consent; Integra does not.
    public var requiresRiskConsent: Bool { self == .goggles2 }

    /// 1.8.1 (lane 181-g2): Goggles 2 (ZV900) uses goggles-bridge's own encoder command (`160`: IDR every 3s,
    /// every 0.1s during first 3s) so Goggles 2 that miss the opening keyframe recover quickly.
    public var usesUpstreamGoggles2EncoderDefaults: Bool { self == .goggles2 }

    /// Validates `GOGGLES_FFMPEG` override: allowed for Goggles 2 (`ZV900`) ONLY, and only as an absolute file path.
    public static func gogglesFFmpegProblem(path: String, model: BridgeModel?) -> String? {
        guard model == .goggles2 else {
            return "it is read for a Goggles 2 (E3T ZV900) only; this device is \(model?.rawValue ?? "not identified")"
        }
        let url = URL(fileURLWithPath: path)
        let isAbs = path.hasPrefix("/") || (path.count >= 3 && path.dropFirst().hasPrefix(":\\")) || (path.count >= 3 && path.dropFirst().hasPrefix(":/"))
        guard isAbs else { return "not an absolute path" }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else {
            return "no such file"
        }
        return nil
    }
}

public enum BridgeTemplateName: String, Equatable, Hashable, Sendable, CaseIterable {
    case heartbeat
    case identity
    case simulatorMode = "simulator mode"
    case video

    public var command: Duml.Kind {
        switch self {
        case .heartbeat: Duml.Kind(set: 0x00, id: 0x00)
        case .identity: Duml.Kind(set: 0x00, id: 0xFF)
        case .simulatorMode: Duml.Kind(set: 0x0B, id: 0x1A)
        case .video: Duml.Kind(set: 0x0B, id: 0x53)
        }
    }

    public var receiver: UInt8 {
        switch self {
        case .heartbeat, .simulatorMode: BridgeConstants.goggles0
        case .identity, .video: BridgeConstants.goggles1
        }
    }

    public var flags: UInt8 {
        self == .video ? BridgeConstants.flagsVideo : BridgeConstants.flagsControl
    }

    public var fixedPayload: [UInt8]? {
        switch self {
        case .heartbeat: [0x00, 0x00, 0x20, 0x00, 0x00, 0x00]
        case .identity: [0x00]
        case .simulatorMode: [0x01, 0x01, 0x00, 0x00]
        case .video: nil
        }
    }
}

public enum BridgeGuardStage: Int, Equatable, Sendable {
    /// New open: goggles have not identified themselves yet. ONLY `identity` may go out.
    case stage1 = 1
    /// Verified ZV900 / ZV901 identity on this open: heartbeat, identity, simulator mode, and video.
    case stage2 = 2

    public var allowed: Set<BridgeTemplateName> {
        switch self {
        case .stage1: [.identity]
        case .stage2: [.heartbeat, .identity, .simulatorMode, .video]
        }
    }
}

public struct BridgePacket: Equatable, Sendable {
    public let sender: UInt8
    public let receiver: UInt8
    public let sequence: UInt16
    public let flags: UInt8
    public let command: Duml.Kind
    public let payload: [UInt8]
}

public struct BridgeIdentity: Equatable, Sendable {
    /// `.goggles2` or `.integra` when exact `E3T ZV900` / `E3T ZV901` matched; nil for any other model.
    public let model: BridgeModel?
    public let text: String

    public var isGoggles3: Bool {
        text.hasPrefix("E3T ZV902")
            && (text.count == 9 || text[text.index(text.startIndex, offsetBy: 9)] == " ")
    }
}

public enum BridgeError: Error, Equatable, Sendable {
    case forbiddenPacket(String)
    case frameTooLarge(String)
    case identityRefused(String)
    case goggles3Answered(String)
    case consentRequired(String)
    case noGoggles(String)
    case multipleDevices(String)
    case usbBusy(String)
    case assistantOpen(String)
    case transportFailed(String)

    public var text: String {
        switch self {
        case .forbiddenPacket(let m), .frameTooLarge(let m), .identityRefused(let m),
             .goggles3Answered(let m), .consentRequired(let m), .noGoggles(let m),
             .multipleDevices(let m), .usbBusy(let m), .assistantOpen(let m), .transportFailed(let m):
            m
        }
    }
}

public enum BridgeProtocol {
    /// Builds one of the fixed control templates (heartbeat, identity, simulator mode).
    public static func buildControlPacket(_ template: BridgeTemplateName, sequence: UInt16) -> [UInt8] {
        guard let payload = template.fixedPayload else {
            preconditionFailure("\(template.rawValue) has no fixed payload")
        }
        let body: [UInt8] = [
            BridgeConstants.hostAddr,
            template.receiver,
            UInt8(sequence & 0xFF),
            UInt8(sequence >> 8),
            template.flags,
            template.command.set,
            template.command.id,
        ] + payload
        return Duml.frame(body)
    }

    /// Packetizes a single Annex-B H.264 frame into DUML V1 `0B/53` video packets (<= 978 encoded bytes each).
    public static func packetizeVideoFrame(
        _ encoded: [UInt8],
        frameIndex: UInt16,
        startingSequence: inout UInt16
    ) -> [UInt8] {
        guard !encoded.isEmpty else { return [] }
        var out: [UInt8] = []
        out.reserveCapacity(wireLimit(frameBytes: encoded.count))
        var offset = 0
        var chunkIndex: UInt16 = 0
        while offset < encoded.count {
            let end = min(offset + BridgeConstants.v1Chunk, encoded.count)
            let isLast = end == encoded.count
            var header = [UInt8](repeating: 0, count: BridgeConstants.videoHeaderBytes)
            header[0] = UInt8(frameIndex & 0xFF)
            header[1] = UInt8(frameIndex >> 8)
            header[BridgeConstants.videoLastOffset] = isLast ? 1 : 0
            header[4] = UInt8(chunkIndex & 0xFF)
            header[5] = UInt8(chunkIndex >> 8)
            let seq = startingSequence
            startingSequence &+= 1
            let body: [UInt8] = [
                BridgeConstants.hostAddr,
                BridgeConstants.goggles1,
                UInt8(seq & 0xFF),
                UInt8(seq >> 8),
                BridgeConstants.flagsVideo,
                BridgeTemplateName.video.command.set,
                BridgeTemplateName.video.command.id,
            ] + header + encoded[offset..<end]
            out += Duml.frame(body)
            offset = end
            chunkIndex &+= 1
        }
        return out
    }

    /// Wire bytes required for `frameBytes` of encoded H.264 once packetized into 1023-byte V1 packets.
    public static func wireLimit(frameBytes: Int = BridgeConstants.maxFrameBytes) -> Int {
        let (full, rest) = frameBytes.quotientAndRemainder(dividingBy: BridgeConstants.v1Chunk)
        return full * BridgeConstants.v1Packet + (rest > 0 ? rest + BridgeConstants.v1Framing : 0)
    }

    /// Strictly parses every DUML V1 packet in an outgoing write; any trailing bytes, wrong version, or bad CRC throws.
    public static func parseOutgoingPackets(_ data: [UInt8]) throws(BridgeError) -> [(packet: BridgePacket, span: Range<Int>)] {
        var k = 0
        var out: [(BridgePacket, Range<Int>)] = []
        while k < data.count {
            guard data.count - k >= BridgeConstants.v1Header, data[k] == 0x55 else {
                throw .forbiddenPacket("not a DUML V1 packet at byte \(k) of the write")
            }
            let word = UInt16(data[k + 1]) | (UInt16(data[k + 2]) << 8)
            let size = Int(word & 0x3FF)
            let version = Int(word >> 10)
            guard size >= BridgeConstants.v1Header, k + size <= data.count else {
                throw .forbiddenPacket("bad DUML V1 length at byte \(k) of the write")
            }
            guard version == 1 else {
                throw .forbiddenPacket("DUML version \(version) at byte \(k) of the write: this path sends only V1")
            }
            let slice = Array(data[k..<(k + size)])
            let gotCRC16 = UInt16(slice[size - 2]) | (UInt16(slice[size - 1]) << 8)
            guard Duml.crc8(slice[0..<3]) == slice[3], Duml.crc16(slice[0..<(size - 2)]) == gotCRC16 else {
                throw .forbiddenPacket("bad DUML V1 checksum at byte \(k) of the write")
            }
            let pkt = BridgePacket(
                sender: slice[4],
                receiver: slice[5],
                sequence: UInt16(slice[6]) | (UInt16(slice[7]) << 8),
                flags: slice[8],
                command: Duml.Kind(set: slice[9], id: slice[10]),
                payload: Array(slice[11..<(size - 2)])
            )
            out.append((pkt, k..<(k + size)))
            k += size
        }
        return out
    }

    /// Matches a packet as a whole against the 4 fixed templates (sender, receiver, flags, cmd, and exact payload or video chunk bounds).
    public static func template(of packet: BridgePacket) -> BridgeTemplateName? {
        for candidate in BridgeTemplateName.allCases {
            guard packet.sender == BridgeConstants.hostAddr,
                  packet.receiver == candidate.receiver,
                  packet.flags == candidate.flags,
                  packet.command == candidate.command else { continue }
            if let fixed = candidate.fixedPayload {
                return packet.payload == fixed ? candidate : nil
            }
            let encodedSize = packet.payload.count - BridgeConstants.videoHeaderBytes
            return (1...BridgeConstants.v1Chunk).contains(encodedSize) ? candidate : nil
        }
        return nil
    }

    /// Validates an outgoing USB write for `stage`: every packet must match a stage template and video cannot mix with control.
    public static func checkOutgoing(
        _ data: [UInt8],
        stage: BridgeGuardStage
    ) throws(BridgeError) -> [(packet: BridgePacket, span: Range<Int>)] {
        let parsed = try parseOutgoingPackets(data)
        let allowed = stage.allowed
        var sawVideo = false
        var sawControl = false
        for (p, _) in parsed {
            guard let name = template(of: p) else {
                throw .forbiddenPacket(
                    String(format: "refused to send DUML %02x/%02x from %02x to %02x, flags %02x, %d payload bytes",
                           p.command.set, p.command.id, p.sender, p.receiver, p.flags, p.payload.count)
                )
            }
            guard allowed.contains(name) else {
                throw .forbiddenPacket(
                    "refused to send \(name.rawValue) in guard stage \(stage.rawValue): before the goggles named themselves only identity goes out"
                )
            }
            if name == .video { sawVideo = true } else { sawControl = true }
        }
        if sawVideo && sawControl {
            throw .forbiddenPacket("refused a write that mixes video with control packets")
        }
        return parsed
    }

    /// True when the first video packet payload carries an Annex-B SPS (7) or IDR (5) NAL unit.
    public static func startsKeyframe(_ payload: [UInt8]) -> Bool {
        guard payload.count > BridgeConstants.videoHeaderBytes + 3 else { return false }
        let start = BridgeConstants.videoHeaderBytes
        var i = start
        while i + 3 < payload.count {
            if payload[i] == 0x00 && payload[i + 1] == 0x00 && payload[i + 2] == 0x01 {
                let nalType = payload[i + 3] & 0x1F
                if nalType == 5 || nalType == 7 { return true }
                i += 3
            } else {
                i += 1
            }
        }
        return false
    }

    /// Scans incoming bytes from USB for CRC-valid DUML V1 packets, skipping junk bytes.
    public static func incomingPackets(_ data: [UInt8]) -> [BridgePacket] {
        var k = 0
        var out: [BridgePacket] = []
        while k <= data.count - BridgeConstants.v1Header {
            if data[k] != 0x55 {
                k += 1
                continue
            }
            let word = UInt16(data[k + 1]) | (UInt16(data[k + 2]) << 8)
            let size = Int(word & 0x3FF)
            let version = Int(word >> 10)
            guard version == 1, size >= BridgeConstants.v1Header, k + size <= data.count else {
                k += 1
                continue
            }
            let slice = Array(data[k..<(k + size)])
            let gotCRC16 = UInt16(slice[size - 2]) | (UInt16(slice[size - 1]) << 8)
            guard Duml.crc8(slice[0..<3]) == slice[3], Duml.crc16(slice[0..<(size - 2)]) == gotCRC16 else {
                k += 1
                continue
            }
            out.append(BridgePacket(
                sender: slice[4],
                receiver: slice[5],
                sequence: UInt16(slice[6]) | (UInt16(slice[7]) << 8),
                flags: slice[8],
                command: Duml.Kind(set: slice[9], id: slice[10]),
                payload: Array(slice[11..<(size - 2)])
            ))
            k += size
        }
        return out
    }

    public static func replyText(_ body: [UInt8]) -> String {
        let upToNul = body.prefix { $0 != 0 }.prefix(80)
        return String(upToNul.map { (32..<127).contains($0) ? Character(UnicodeScalar($0)) : "?" })
    }

    /// Matches an identity reply to `sequence`: exact case-sensitive `E3T ZV900` / `E3T ZV901` (D11).
    public static func matchIdentity(reply: [UInt8], sequence: UInt16) -> BridgeIdentity? {
        for p in incomingPackets(reply) {
            guard p.command == BridgeTemplateName.identity.command,
                  (p.flags & BridgeConstants.responseBit) != 0,
                  p.sender == BridgeConstants.goggles1,
                  p.receiver == BridgeConstants.hostAddr,
                  p.sequence == sequence,
                  let status = p.payload.first, status == 0 else { continue }
            let body = Array(p.payload.dropFirst())
            let text = replyText(body)
            let model: BridgeModel?
            if text.hasPrefix("E3T ZV900") && (text.count == 9 || text[text.index(text.startIndex, offsetBy: 9)] == " ") {
                model = .goggles2
            } else if text.hasPrefix("E3T ZV901") && (text.count == 9 || text[text.index(text.startIndex, offsetBy: 9)] == " ") {
                model = .integra
            } else {
                model = nil
            }
            return BridgeIdentity(model: model, text: text)
        }
        return nil
    }
}
