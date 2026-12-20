import Foundation
import Testing
@testable import GogglesProtocol

/// Everything here is compared with what the Python modules produced (tests/swift_core/golden_protocol.py).
private func golden<T: Decodable>(_ name: String, as type: T.Type) throws -> T {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden/\(name).json")
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(type, from: Data(contentsOf: url))
}

private func bytes(_ hex: String) -> [UInt8] {
    var out: [UInt8] = []
    var rest = Substring(hex)
    while !rest.isEmpty {
        out.append(UInt8(rest.prefix(2), radix: 16)!)
        rest = rest.dropFirst(2)
    }
    return out
}

@Suite("DUML, as the Python sends and reads it")
struct DumlGoldenTests {
    struct File: Decodable {
        struct Reply: Decodable {
            let data, body: String
            let version: [String?]
            let model: String?
        }
        let handshake: [String]
        let serviceMode, identity: String
        let endpoints: [[UInt8]]
        let replies: [Reply]
        struct Identity: Decodable {
            let data: String
            let goggles3: Bool
        }
        let strictIdentities: [Identity]
    }

    let file: File
    init() throws { file = try golden("duml", as: File.self) }

    @Test func packets() {
        #expect(Duml.handshake == file.handshake.map(bytes))
        #expect(Duml.serviceModeRequest() == bytes(file.serviceMode))
        #expect(Duml.serviceModeRequest() == bytes("550e04662a1b112740076401349d"))
        #expect(Duml.identityRequest() == bytes(file.identity))
        #expect(Duml.endpoints.map { [$0.out, $0.in] } == file.endpoints)
    }

    @Test func replies() {
        #expect(file.replies.count > 50)
        for reply in file.replies {
            let data = bytes(reply.data)
            #expect(Duml.reassemble(data) == bytes(reply.body), "\(reply.data)")
            let found = Duml.describe(handshakeReply: data)
            #expect([found?.id, found?.firmware] == reply.version, "\(reply.data)")
            #expect(Duml.model(inIdentityReply: data)?.rawValue == reply.model, "\(reply.data)")
        }
    }

    @Test func onlyTheGogglesOwnAnswerSaysGoggles3() {
        #expect(file.strictIdentities.filter(\.goggles3).count >= 5 && file.strictIdentities.filter { !$0.goggles3 }.count >= 15)
        for identity in file.strictIdentities {
            #expect(Duml.saysGoggles3(identityReply: bytes(identity.data)) == identity.goggles3, "\(identity.data)")
        }
    }

    @Test("Only the service mode packet carries the command that changes the goggles")
    func kinds() {
        #expect(Duml.kind(of: Duml.identityRequest()) == .identity)
        #expect(Duml.kind(of: Duml.serviceModeRequest()) == .serviceMode)
        #expect(!Duml.handshake.contains { Duml.kind(of: $0) == .serviceMode })
        #expect(Duml.kind(of: [0x55]) == nil)
    }
}

@Suite("The device table, as the Python has it")
struct ProfileGoldenTests {
    struct File: Decodable {
        struct ID: Decodable { let id, code: String? }
        struct USB: Decodable { let name: String?; let tags: [String: String]; let result: [String?] }
        struct Profile: Decodable { let name, why: String; let serviceMode: Bool }
        enum Cell: Decodable {
            case number(UInt8), text(String)
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                self = if let n = try? c.decode(UInt8.self) { .number(n) } else { .text(try c.decode(String.self)) }
            }
        }
        let ids: [ID]
        let usb: [USB]
        let profiles: [String: Profile]
        let interfaces: [[Cell]]
    }

    let file: File
    init() throws { file = try golden("profiles", as: File.self) }

    @Test func models() throws {
        for id in file.ids { #expect(GogglesModel(identifiedIn: id.id)?.rawValue == id.code, "\(id.id ?? "nil")") }
        #expect(Set(file.profiles.keys) == Set(GogglesModel.allCases.map(\.rawValue)))
        for (code, profile) in file.profiles {
            let model = try #require(GogglesModel(rawValue: code))
            #expect(model.name == profile.name)
            #expect(model.refusal ?? "" == profile.why)
            #expect((model == .goggles3) == profile.serviceMode)
        }
    }

    @Test func usbDevices() {
        for device in file.usb {
            let tags = Dictionary(uniqueKeysWithValues: device.tags.map { (Int($0)!, InterfaceTag(rawValue: $1)!) })
            let verdict: [String?] = switch USBVerdict(productName: device.name, interfaces: tags) {
            case .goggles3: ["zv902", "zv902"]
            case .other(let model): [model?.rawValue, "not_zv902"]
            case .unknown: [nil, "unknown"]
            }
            #expect(verdict == device.result, "\(device.name ?? "nil") \(device.tags)")
        }
    }

    @Test func interfaceTags() {
        for row in file.interfaces {
            guard case .number(let c) = row[0], case .number(let s) = row[1], case .number(let p) = row[2],
                  case .text(let tag) = row[3] else { Issue.record("bad row"); continue }
            #expect(InterfaceTag(class: c, subclass: s, protocol: p).rawValue == tag)
        }
    }
}

@Suite("The Eyepiece protocol, as the Python speaks it")
struct EyepieceGoldenTests {
    struct File: Decodable {
        let stream, ping, headTracking, recenter, quit, accessUnit, key, delta, incoming: String
        let events: [[String: Value]]
        enum Value: Decodable, Equatable {
            case number(Int), text(String)
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                self = if let n = try? c.decode(Int.self) { .number(n) } else { .text(try c.decode(String.self)) }
            }
        }
    }

    let file: File
    init() throws { file = try golden("eyepiece", as: File.self) }

    @Test func outgoing() {
        #expect(Eyepiece.stream(width: 1920, height: 1080, fps: 100) == bytes(file.stream))
        #expect(Eyepiece.ping(at: (1 << 40) + 3) == bytes(file.ping))
        #expect(Eyepiece.control(.headTracking, 1) == bytes(file.headTracking))
        #expect(Eyepiece.control(.recenter) == bytes(file.recenter))
        #expect(Eyepiece.control(.quit) == bytes(file.quit))
        #expect(Eyepiece.video(bytes(file.accessUnit), pts: (1 << 33) + 1, isKey: true) == bytes(file.key))
        #expect(Eyepiece.video([0, 0, 1, 0x41], pts: 9, isKey: false) == bytes(file.delta))
    }

    private func row(_ event: Eyepiece.Event) -> [String: File.Value] {
        switch event {
        case .pose(let p):
            ["type": .number(0x81), "t_dev_us": .text("\(p.time)"), "yaw": .text("\(p.yaw)"),
             "pitch": .text("\(p.pitch)"), "roll": .text("\(p.roll)"), "active": .text("\(p.active)"),
             "source": .text("\(p.source)")]
        case .pong(let sent, let device):
            ["type": .number(0x82), "t_pc_us": .text("\(sent)"), "t_dev_us": .text("\(device)")]
        case .log(let text):
            ["type": .number(0x83), "text": .text(text)]
        case .frame(let f):
            ["type": .number(0x84), "pts": .text("\(f.pts)"), "t_recv": .text("\(f.received)"),
             "t_shown": .text("\(f.shown)"), "decode_us": .text("\(f.decodeMicroseconds)"),
             "convert_us": .text("\(f.convertMicroseconds)"), "queue_depth": .text("\(f.queueDepth)"),
             "dropped": .text("\(f.dropped)")]
        case .info(let i):
            ["type": .number(0x85), "version": .text("\(i.version)"), "fb_w": .text("\(i.width)"),
             "fb_h": .text("\(i.height)"), "decoder": .text("\(i.decoder)"), "headtrack": .text("\(i.headTracking)"),
             "features": .text("\(i.features)")]
        case .other(let type):
            ["type": .number(Int(type))]
        }
    }

    @Test("Whatever pieces the bytes arrive in", arguments: [1, 3, 7, 64, 10_000])
    func incoming(piece: Int) throws {
        let data = bytes(file.incoming)
        var reader = Eyepiece.Reader()
        var events: [Eyepiece.Event] = []
        for start in stride(from: 0, to: data.count, by: piece) {
            events += try reader.feed(data[start..<min(start + piece, data.count)])
        }
        #expect(events.map(row) == file.events)
    }

    @Test func refusesNonsense() {
        var reader = Eyepiece.Reader()
        #expect(throws: Eyepiece.ProtocolError.payloadTooLarge(1 << 24)) {
            try reader.feed([0x45, 0x50, 0x81, 0, 0, 0, 0, 1])
        }
        var other = Eyepiece.Reader()
        #expect(throws: Eyepiece.ProtocolError.badPayload(type: 0x84, length: 1)) {
            try other.feed([0x45, 0x50, 0x84, 0, 1, 0, 0, 0, 9])
        }
    }

    @Test func picturesNeverShareATime() {
        var clock = PresentationClock()
        #expect([5, 5, 4, 9].map { clock.next(at: $0) } == [5, 6, 7, 9])
    }
}
