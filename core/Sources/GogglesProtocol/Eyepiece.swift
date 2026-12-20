// The Eyepiece wire protocol, PC side: one TCP connection carried over USB by `adb forward`.
//
// Every message is an 8-byte little-endian header ('E' 'P' type flags length) and its payload.
// Ported from eyepiece-pc/ep_protocol.py, grounded in grom-labs/natartos mods/eyepiece/bridge/proto.h
// (AGPL-3.0). Part of Shramko Goggles Link (AGPL-3.0-or-later).

public enum Eyepiece {
    public static let port: UInt16 = 42420
    public static let maxPayload = 4 << 20
    public static let headerSize = 8

    enum Outgoing: UInt8 {
        case video = 0x01, ping = 0x02, control = 0x03, stream = 0x04
    }

    enum Incoming: UInt8 {
        case pose = 0x81, pong = 0x82, log = 0x83, frame = 0x84, info = 0x85
    }

    public enum Control: UInt8, Sendable {
        case recenter = 1, quit = 2, headTracking = 3
    }

    // MARK: - To the goggles

    private static func message(_ type: Outgoing, flags: UInt8 = 0, capacity: Int = 0,
                                _ fill: (inout [UInt8]) -> Void) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(headerSize + capacity)
        out += [UInt8(ascii: "E"), UInt8(ascii: "P"), type.rawValue, flags, 0, 0, 0, 0]
        fill(&out)
        let length = UInt32(out.count - headerSize)
        for i in 0..<4 { out[4 + i] = UInt8(truncatingIfNeeded: length >> (8 * i)) }
        return out
    }

    /// Announces the H.264 stream; goes out before any picture.
    public static func stream(width: UInt16, height: UInt16, fps: UInt8) -> [UInt8] {
        message(.stream) {
            $0.append(littleEndian: width)
            $0.append(littleEndian: height)
            $0 += [0, fps, 0, 0]
        }
    }

    /// One access unit in Annex-B form.
    public static func video(_ accessUnit: some Collection<UInt8>, pts: UInt64, isKey: Bool) -> [UInt8] {
        message(.video, flags: isKey ? 1 : 0, capacity: 12 + accessUnit.count) {
            $0.append(littleEndian: pts)
            $0 += [0, 0, 0, 0]
            $0 += accessUnit
        }
    }

    public static func ping(at microseconds: UInt64) -> [UInt8] {
        message(.ping) { $0.append(littleEndian: microseconds) }
    }

    public static func control(_ op: Control, _ argument: UInt8? = nil) -> [UInt8] {
        message(.control) {
            $0.append(op.rawValue)
            if let argument { $0.append(argument) }
        }
    }

    // MARK: - From the goggles

    public struct Pose: Equatable, Sendable {
        public let time: UInt64
        public let yaw, pitch, roll: Float
        public let active, source: UInt8

        public init(time: UInt64, yaw: Float, pitch: Float, roll: Float, active: UInt8 = 1, source: UInt8 = 0) {
            (self.time, self.yaw, self.pitch, self.roll) = (time, yaw, pitch, roll)
            (self.active, self.source) = (active, source)
        }
    }

    /// One shown picture. `received` and `shown` are microseconds on the goggles' clock.
    public struct Frame: Equatable, Sendable {
        public let pts, received, shown: UInt64
        public let decodeMicroseconds, convertMicroseconds, queueDepth, dropped: UInt32
    }

    public struct Info: Equatable, Sendable {
        public let version: UInt32
        public let width, height: UInt16
        public let decoder, headTracking: UInt8
        public let features: UInt16
    }

    public enum Event: Equatable, Sendable {
        case pose(Pose)
        case pong(sent: UInt64, device: UInt64)
        case log(String)
        case frame(Frame)
        case info(Info)
        /// A type this program does not use.
        case other(UInt8)
    }

    public enum ProtocolError: Error, Equatable {
        case payloadTooLarge(Int)
        case badPayload(type: UInt8, length: Int)
    }

    /// Turns the bytes from the goggles into events, whatever pieces they arrive in.
    public struct Reader: Sendable {
        private var buffer: [UInt8] = []

        public init() {}

        public mutating func feed(_ data: some Sequence<UInt8>) throws(ProtocolError) -> [Event] {
            buffer += data
            var events: [Event] = []
            var at = 0
            defer { buffer.removeFirst(at) }
            while buffer.count - at >= headerSize {
                guard buffer[at] == UInt8(ascii: "E"), buffer[at + 1] == UInt8(ascii: "P") else {
                    at += 1         // resynchronize: drop one byte and look again
                    continue
                }
                var header = Fields(buffer[(at + 4)..<(at + 8)])
                let length = Int(header.next(UInt32.self))
                guard length <= maxPayload else { throw .payloadTooLarge(length) }
                let end = at + headerSize + length
                guard buffer.count >= end else { break }
                let type = buffer[at + 2], payload = buffer[(at + headerSize)..<end]
                at = end
                events.append(try Event(type: type, payload: payload))
            }
            return events
        }
    }
}

extension Eyepiece.Event {
    init(type: UInt8, payload: ArraySlice<UInt8>) throws(Eyepiece.ProtocolError) {
        guard let known = Eyepiece.Incoming(rawValue: type) else {
            self = .other(type)
            return
        }
        // The pong may grow at its end; the others have exactly this size.
        let fits = switch known {
        case .pose: payload.count == 24
        case .pong: payload.count >= 16
        case .frame: payload.count == 40
        case .info: payload.count == 12
        case .log: true
        }
        guard fits else { throw .badPayload(type: type, length: payload.count) }
        var f = Fields(payload)
        switch known {
        case .pose:
            self = .pose(.init(time: f.next(), yaw: Float(bitPattern: f.next()), pitch: Float(bitPattern: f.next()),
                               roll: Float(bitPattern: f.next()), active: f.next(), source: f.next()))
        case .pong:
            self = .pong(sent: f.next(), device: f.next())
        case .frame:
            self = .frame(.init(pts: f.next(), received: f.next(), shown: f.next(), decodeMicroseconds: f.next(),
                                convertMicroseconds: f.next(), queueDepth: f.next(), dropped: f.next()))
        case .info:
            self = .info(.init(version: f.next(), width: f.next(), height: f.next(), decoder: f.next(),
                               headTracking: f.next(), features: f.next()))
        case .log:
            self = .log(String(decoding: payload, as: UTF8.self))
        }
    }
}

/// Reads little-endian numbers one after the other. The caller has checked the length.
private struct Fields {
    private var rest: ArraySlice<UInt8>

    init(_ bytes: ArraySlice<UInt8>) { rest = bytes }

    mutating func next<T: FixedWidthInteger>(_: T.Type = T.self) -> T {
        let size = MemoryLayout<T>.size
        defer { rest = rest.dropFirst(size) }
        return rest.prefix(size).reversed().reduce(0) { $0 << 8 | T(truncatingIfNeeded: $1) }
    }
}

extension [UInt8] {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        for i in 0..<MemoryLayout<T>.size { append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }
}

/// The picture times on the wire: strictly increasing microseconds, so no two pictures share one.
public struct PresentationClock: Sendable {
    private var last: UInt64?

    public init() {}

    public mutating func next(at microseconds: UInt64) -> UInt64 {
        let value = last.map { Swift.max($0 + 1, microseconds) } ?? microseconds
        last = value
        return value
    }
}
