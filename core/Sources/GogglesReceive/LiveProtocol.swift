// DJI Goggles 3 LiveView UDP/ADB-relay session layer: 48-byte handshake, 30-byte ACK,
// 8-byte XOR header verification, and bounded 32-unit reassembly with sequence wrap-around.
// Ported from gui/recv/live_protocol.py (knpuma/goggle-3-liveview MIT; Shramko Goggles Link AGPL-3.0-or-later).
import Foundation

public struct LivePacketResult: Equatable, Sendable {
    public let video: [UInt8]?
    public let acknowledgement: [UInt8]?
    public let confirmed: Bool

    public init(video: [UInt8]?, acknowledgement: [UInt8]?, confirmed: Bool) {
        self.video = video
        self.acknowledgement = acknowledgement
        self.confirmed = confirmed
    }
}

public final class LiveProtocol: @unchecked Sendable {
    private static let maxUnits = 32

    private final class Unit {
        var parts: [[UInt8]?]
        var received = 0
        var complete = false
        init(count: Int) { self.parts = Array(repeating: nil, count: count) }
    }

    public let session: UInt16
    private var units: [UInt16: Unit] = [:]
    private var order: [UInt16] = []
    public private(set) var videoBytes = 0
    public private(set) var droppedUnits = 0

    /// `session` defaults to 1...0xFFFE (never 0 or 0xFFFF).
    public init(session: UInt16? = nil) {
        if let session {
            self.session = session
        } else {
            self.session = UInt16.random(in: 1...0xFFFE)
        }
    }

    /// XOR of the first 7 header bytes.
    public static func headerXOR(_ data: [UInt8]) -> UInt8 {
        var r: UInt8 = 0
        for i in 0..<7 { r ^= data[i] }
        return r
    }

    /// 48-byte LiveView subscription handshake.
    public func createHandshake() -> [UInt8] {
        var b: [UInt8] = [
            0x30, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0xD0, 0xE9, 0x64, 0x00, 0x64, 0x00, 0xC0, 0x05,
            0x14, 0x00, 0x00, 0x0A, 0x00, 0x64, 0x00, 0x64,
            0x00, 0xC0, 0x05, 0x14, 0x00, 0x00, 0x64, 0x00,
            0x14, 0x00, 0x64, 0x00, 0xC0, 0x05, 0x14, 0x00,
            0x00, 0x64, 0x00, 0x01, 0x01, 0x04, 0x0A, 0x02,
        ]
        b[2] = UInt8(session & 0xFF)
        b[3] = UInt8((session >> 8) & 0xFF)
        b[7] = Self.headerXOR(b)
        return b
    }

    /// 30-byte type-4 acknowledgement packet for the last part of a unit.
    public func createAck(sequence: UInt16) -> [UInt8] {
        var b: [UInt8] = [
            0x1E, 0x80, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xD0, 0xE9,
            0xD0, 0xE9, 0x00, 0x00, 0xD0, 0xE9, 0xD8, 0xE9,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        ]
        b[2] = UInt8(session & 0xFF)
        b[3] = UInt8((session >> 8) & 0xFF)
        b[8] = UInt8(sequence & 0xFF)
        b[9] = UInt8((sequence >> 8) & 0xFF)
        b[10] = UInt8(sequence & 0xFF)
        b[11] = UInt8((sequence >> 8) & 0xFF)
        b[7] = Self.headerXOR(b)
        return b
    }

    /// Feeds one received UDP/relay datagram and returns any completed video unit, ACK, or confirmation.
    public func accept(_ message: [UInt8]) -> LivePacketResult {
        let n = message.count
        guard n >= 8 else { return LivePacketResult(video: nil, acknowledgement: nil, confirmed: false) }
        let declaredLen = Int(UInt16(message[0]) | (UInt16(message[1]) << 8)) & 0x7FFF
        guard declaredLen == n else { return LivePacketResult(video: nil, acknowledgement: nil, confirmed: false) }
        let msgSession = UInt16(message[2]) | (UInt16(message[3]) << 8)
        guard msgSession == session else { return LivePacketResult(video: nil, acknowledgement: nil, confirmed: false) }
        guard message[7] == Self.headerXOR(message) else {
            return LivePacketResult(video: nil, acknowledgement: nil, confirmed: false)
        }
        let ptype = message[6]
        if ptype == 0 {
            return LivePacketResult(video: nil, acknowledgement: nil, confirmed: true)
        }
        guard ptype == 2, n >= 20 else {
            return LivePacketResult(video: nil, acknowledgement: nil, confirmed: false)
        }
        let count = Int(message[17] & 0x7F)
        let part = Int(message[17] >> 7) | (Int(message[18]) << 1) | (Int(message[19]) << 9)
        guard count > 0, part < count else {
            return LivePacketResult(video: nil, acknowledgement: nil, confirmed: false)
        }
        let sequence = UInt16(message[4]) | (UInt16(message[5]) << 8)
        let key = (sequence & 0xFFF8) &- UInt16(truncatingIfNeeded: part &* 8)

        let unit: Unit
        if let existing = units[key] {
            unit = existing
        } else {
            if units.count >= Self.maxUnits, let oldest = order.first {
                order.removeFirst()
                if let removed = units.removeValue(forKey: oldest), !removed.complete {
                    droppedUnits += 1
                }
            }
            let created = Unit(count: count)
            units[key] = created
            order.append(key)
            unit = created
        }

        guard unit.parts.count == count else {
            return LivePacketResult(video: nil, acknowledgement: nil, confirmed: false)
        }
        let ack = (part + 1 == count) ? createAck(sequence: sequence) : nil
        if unit.complete || unit.parts[part] != nil {
            return LivePacketResult(video: nil, acknowledgement: ack, confirmed: false)
        }
        let payload = Array(message[20...])
        unit.parts[part] = payload
        videoBytes += payload.count
        unit.received += 1
        if unit.received != count {
            return LivePacketResult(video: nil, acknowledgement: ack, confirmed: false)
        }
        var frame: [UInt8] = []
        let totalSize = unit.parts.reduce(0) { $0 + ($1?.count ?? 0) }
        frame.reserveCapacity(totalSize)
        for chunk in unit.parts {
            if let chunk { frame.append(contentsOf: chunk) }
        }
        unit.parts = Array(repeating: nil, count: count)
        unit.complete = true
        return LivePacketResult(video: frame, acknowledgement: ack, confirmed: false)
    }
}

public enum DatagramSplitError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidHeader(String)

    public var description: String {
        switch self {
        case .invalidHeader(let msg): msg
        }
    }
}

/// Splits the byte stream from `ggl_lvrelay` stdout back into individual LiveView datagrams.
/// Every datagram begins with a 2-byte little-endian length with bit 15 (`0x8000`) set, >= 8 bytes.
public func splitLiveDatagrams(_ buffer: [UInt8]) throws(DatagramSplitError) -> (datagrams: [[UInt8]], consumed: Int) {
    var datagrams: [[UInt8]] = []
    var at = 0
    let total = buffer.count
    while total - at >= 8 {
        let word = UInt16(buffer[at]) | (UInt16(buffer[at + 1]) << 8)
        let length = Int(word & 0x7FFF)
        guard (word & 0x8000) != 0, length >= 8, length <= 2048 else {
            throw .invalidHeader("unexpected relay stream header 0x\(String(word, radix: 16))")
        }
        guard total - at >= length else { break }
        let slice = Array(buffer[at..<(at + length)])
        guard slice[7] == LiveProtocol.headerXOR(slice) else {
            throw .invalidHeader("corrupted relay datagram checksum")
        }
        datagrams.append(slice)
        at += length
    }
    return (datagrams, at)
}
