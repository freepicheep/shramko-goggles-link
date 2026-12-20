// DJI's DUML protocol, as far as DJI Goggles 3 need it. Pure: no I/O.
//
// Ported from orchestrator/duml.py, which is ported from grom-labs/toolya (core/src/lib.rs and
// contract.rs, AGPL-3.0). Part of Shramko Goggles Link (AGPL-3.0-or-later).
//
// Frame: 0x55 | length | version | crc8(header) | sender receiver seq ack set id payload | crc16 (LE)

public enum Duml {
    public static let vendorID: UInt16 = 0x2CA3
    public static let productID: UInt16 = 0x0020

    static let host: UInt8 = 0x2A
    static let wms: UInt8 = 0x1B
    /// Receiver type 28, index 1: the node that answers identity requests.
    static let identityReceiver: UInt8 = 0x3C

    /// The end of a complete handshake reply.
    public static let handshakeEnd: [UInt8] = Array("</dji>".utf8)

    public struct Kind: Hashable, Sendable {
        public let set: UInt8
        public let id: UInt8

        public init(set: UInt8, id: UInt8) {
            self.set = set
            self.id = id
        }

        /// The only request a device that is not known as Goggles 3 may receive.
        public static let identity = Kind(set: 0x00, id: 0xFF)
        /// Switches temporary service mode on (undone by a restart of the goggles).
        public static let serviceMode = Kind(set: 0x07, id: 0x64)
    }

    // MARK: - Checksums

    private static let table8: [UInt8] = (0..<256).map { i in
        (0..<8).reduce(UInt8(i)) { c, _ in c & 1 == 1 ? (c >> 1) ^ 0x8C : c >> 1 }
    }

    private static let table16: [UInt16] = (0..<256).map { i in
        (0..<8).reduce(UInt16(i)) { c, _ in c & 1 == 1 ? (c >> 1) ^ 0x8408 : c >> 1 }
    }

    public static func crc8(_ data: some Sequence<UInt8>) -> UInt8 {
        data.reduce(0x77) { table8[Int($0 ^ $1)] }
    }

    public static func crc16(_ data: some Sequence<UInt8>) -> UInt16 {
        data.reduce(0x3692) { table16[Int(UInt8(truncatingIfNeeded: $0) ^ $1)] ^ ($0 >> 8) }
    }

    // MARK: - Packets

    public static func frame(_ body: [UInt8]) -> [UInt8] {
        let length = body.count + 6
        precondition(length < 1024, "a DUML frame has an 11-bit length, of which this program uses 10")
        var out: [UInt8] = [0x55, UInt8(length & 0xFF), UInt8((length >> 8) & 3) | 4]
        out.append(crc8(out))
        out += body
        let crc = crc16(out)
        out += [UInt8(crc & 0xFF), UInt8(crc >> 8)]
        return out
    }

    static func packet(to receiver: UInt8, _ kind: Kind, payload: [UInt8], sequence: UInt16) -> [UInt8] {
        frame([host, receiver, UInt8(sequence & 0xFF), UInt8(sequence >> 8), 0x40, kind.set, kind.id] + payload)
    }

    public static func identityRequest(sequence: UInt16 = 0x2700) -> [UInt8] {
        packet(to: identityReceiver, .identity, payload: [0x00], sequence: sequence)
    }

    /// Only for a device identified as Goggles 3 (device-safety rule 2).
    public static func serviceModeRequest(sequence: UInt16 = 0x2711) -> [UInt8] {
        packet(to: wms, .serviceMode, payload: [0x01], sequence: sequence)
    }

    /// The first packets of the handshake; the rest ask for the device description piece by piece.
    public static let handshakeOpeningCount = 4

    public static let handshake: [[UInt8]] = {
        let opening: [[UInt8]] = [
            [0x2A, 0x1F, 0x10, 0x27, 0x40, 0x00, 0x01],
            [0x2A, 0x5C, 0x11, 0x27, 0x40, 0x00, 0x51, 0x04],
            [0x2A, 0x9C, 0x12, 0x27, 0x42, 0x00, 0x32, 0x00],
            [0x2A, 0x9C, 0x13, 0x27, 0x42, 0x00, 0x32, 0x31, 0x31, 0x00, 0x00, 0x00],
        ]
        let pieces: [[UInt8]] = (0..<24).map { i in
            [0x2A, 0xBC, 0x14 + i, 0x27, 0x40, 0x00, 0x4F, 0x01, 0x00, i, 0x00, 0x00, 0xE8, 0x03, 0x00, 0x00]
        }
        return (opening + pieces).map(frame)
    }()

    /// What a packet asks for, or nil for something too short to be one.
    public static func kind(of packet: [UInt8]) -> Kind? {
        packet.count >= 11 ? Kind(set: packet[9], id: packet[10]) : nil
    }

    /// Bulk endpoints the goggles may answer on, best first. Interface 1 of Goggles 3 never answers a
    /// handshake and its timeouts cost about 17 s, so it comes last.
    public struct Endpoints: Hashable, Sendable {
        public let out: UInt8
        public let `in`: UInt8
    }

    public static let endpoints = [Endpoints(out: 0x04, in: 0x85), Endpoints(out: 0x01, in: 0x81)]

    // MARK: - Replies

    /// The bodies of the frames in raw USB data, one after the other, without headers and checksums.
    public static func reassemble(_ data: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var i = 0
        while i + 4 <= data.count {
            let length = Int(data[i + 1]) | Int(data[i + 2] & 3) << 8
            guard data[i] == 0x55, length >= 6, i + length <= data.count else {
                i += 1
                continue
            }
            out += data[(i + 4)..<(i + length - 2)]
            i += length
        }
        return out
    }

    private static func printable(_ data: [UInt8]) -> String {
        String(decoding: data.map { (0x20..<0x7F).contains($0) ? $0 : 0x20 }, as: UTF8.self)
    }

    /// The model named in the answer to an identity request ("E3T ZV90x").
    public static func model(inIdentityReply data: [UInt8]) -> GogglesModel? {
        for text in [printable(reassemble(data)), printable(data)] {
            if let model = GogglesModel(identifiedIn: text) { return model }
        }
        return nil
    }

    /// Whether this is the goggles' own answer to exactly this identity request, and it says Goggles 3. For a device whose USB name
    /// says nothing: a whole packet with correct checksums, from the node that was asked, and nothing like it.
    public static func saysGoggles3(identityReply data: [UInt8], sequence: UInt16 = 0x2700) -> Bool {
        guard let reply = packets(in: data).first(where: {
            $0.sender == identityReceiver && $0.receiver == host && $0.sequence == sequence && $0.isReply && $0.kind == .identity
                && $0.payload.first == 0
        }) else { return false }
        let text = Array(reply.payload.dropFirst().prefix { $0 != 0 }), name = Array("E3T ZV902".utf8)
        guard text.starts(with: name), text.count == name.count || text[name.count] == UInt8(ascii: " ") else { return false }
        return GogglesModel(identifiedIn: printable(text)) == .goggles3
    }

    private struct Packet {
        let sender, receiver: UInt8
        let sequence: UInt16
        let isReply: Bool
        let kind: Kind
        let payload: [UInt8]
    }

    /// The packets with correct checksums; everything between them is skipped.
    private static func packets(in data: [UInt8]) -> [Packet] {
        var out: [Packet] = [], i = 0
        while i + 11 <= data.count {
            let length = Int(data[i + 1]) | Int(data[i + 2] & 3) << 8, end = i + length
            guard data[i] == 0x55, data[i + 2] >> 2 == 1, length >= 13, end <= data.count, crc8(data[i..<(i + 3)]) == data[i + 3],
                  crc16(data[i..<(end - 2)]) == UInt16(data[end - 2]) | UInt16(data[end - 1]) << 8
            else {
                i += 1
                continue
            }
            out.append(Packet(sender: data[i + 4], receiver: data[i + 5], sequence: UInt16(data[i + 6]) | UInt16(data[i + 7]) << 8,
                              isReply: data[i + 8] & 0x80 != 0, kind: Kind(set: data[i + 9], id: data[i + 10]),
                              payload: Array(data[(i + 11)..<(end - 2)])))
            i = end
        }
        return out
    }

    public struct DeviceDescription: Equatable, Sendable {
        public let id: String?
        public let firmware: String?

        public init(id: String?, firmware: String?) {
            self.id = id
            self.firmware = firmware
        }
    }

    /// Device id and firmware version from the XML in a handshake reply; nil when it has neither.
    public static func describe(handshakeReply data: [UInt8]) -> DeviceDescription? {
        for text in [printable(reassemble(data)), printable(data)] {
            let id = attribute("id=\"", in: text)
            let firmware = attribute("formal=\"", in: text) ?? attribute("version=\"", in: text)
            if id != nil || firmware != nil { return DeviceDescription(id: id, firmware: firmware) }
        }
        return nil
    }

    private static func attribute(_ key: String, in text: String) -> String? {
        let bytes = Array(text.utf8), wanted = Array(key.utf8)
        guard let start = bytes.firstIndex(of: wanted),
              let end = bytes[(start + wanted.count)...].firstIndex(of: UInt8(ascii: "\"")) else { return nil }
        let value = bytes[(start + wanted.count)..<end]
            .drop { $0 == 0x20 }.reversed().drop { $0 == 0x20 }.reversed()
        return value.isEmpty ? nil : String(decoding: value, as: UTF8.self)
    }
}

extension Collection where Element == UInt8, Index == Int {
    /// Where `pattern` starts, or nil. (The standard library has no portable search for this.)
    func firstIndex(of pattern: [UInt8]) -> Int? {
        guard !pattern.isEmpty, count >= pattern.count else { return nil }
        return (startIndex...(endIndex - pattern.count)).first { i in
            pattern.indices.allSatisfy { self[i + $0] == pattern[$0] }
        }
    }
}

extension [UInt8] {
    public func contains(_ pattern: [UInt8]) -> Bool { firstIndex(of: pattern) != nil }
}
