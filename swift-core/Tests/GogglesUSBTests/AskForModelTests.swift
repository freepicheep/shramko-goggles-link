@testable import GogglesProtocol
import Testing
@testable import GogglesUSB

/// Goggles 3 that were switched on by charging show as "e3t-<serial>" with the Integra's interfaces (tests/test_e3t_goggles3.py).
@Suite("Goggles 3 or Integra")
struct AskForModelTests {
    /// Goggles that answer a request with what `answers` has for it.
    private final class Link: BulkLink {
        let endpoints = Duml.endpoints[0], interface = 4
        var written: [[UInt8]] = [], opened = 0, driverIsMissing = false
        private let answers: [Duml.Kind: [UInt8]]
        private var pending: [[UInt8]] = []

        init(_ answers: [Duml.Kind: [UInt8]] = [:]) { self.answers = answers }

        func open() throws(USBError) {
            if driverIsMissing { throw .noDriver("none") }
            opened += 1
        }
        func close() {}
        func write(_ packet: [UInt8], timeoutMilliseconds: Int) {
            written.append(packet)
            if let kind = Duml.kind(of: packet), let answer = answers[kind] { pending.append(answer) }
        }
        func read(timeoutMilliseconds: Int) -> [UInt8] { pending.isEmpty ? [] : pending.removeFirst() }
    }

    private static func device(_ name: String = "e3t-X", without missing: Int? = nil, extra: USBInterface? = nil) -> USBDeviceDescription {
        let classes: [(Int, UInt8, UInt8, UInt8)] = [(0, 0xE0, 1, 3), (2, 8, 6, 0x50), (3, 0xFF, 0x43, 1), (4, 0xFF, 0x43, 1), (5, 0xFF, 0x43, 1),
                                                     (6, 0xFF, 0x43, 1), (7, 0xFF, 0x43, 1)]
        let interfaces = classes.filter { $0.0 != missing }.map {
            USBInterface(number: $0.0, class: $0.1, subclass: $0.2, protocol: $0.3, endpoints: $0.0 == 4 ? [0x04, 0x85] : [])
        }
        return USBDeviceDescription(productName: name, location: "1", release: 0x0404, interfaces: interfaces + (extra.map { [$0] } ?? []))
    }

    /// The reply as the goggles send it: from the node that was asked, with the request's number.
    private static func identity(_ text: String) -> [UInt8] {
        Duml.frame([0x3C, 0x2A, 0x00, 0x27, 0x80, 0x00, 0xFF, 0x00] + Array(text.utf8))
    }

    private static let handshake = Array("<dji><device id=\"E3T ZV902\"/><release version=\"01.00.1400\"/></dji>".utf8)
    private static let handshakeKind = Duml.kind(of: Duml.handshake[0])!

    private func goggles(_ link: Link, _ device: USBDeviceDescription = device(), isOnly: Bool = true) -> GogglesConnection {
        GogglesConnection(device: device, links: [link], isOnly: isOnly, clock: Instant())
    }

    private struct Instant: SessionClock {
        let now = 0.0
        func sleep(_ seconds: Double) {}
    }

    @Test func onlyThisNameWithTheseInterfaces() {
        #expect(Self.device().mayBeGoggles3OrIntegra && Self.device("E3T-X").mayBeGoggles3OrIntegra)
        // A Mac also lists the second half of the network interface.
        #expect(Self.device(extra: USBInterface(number: 1, class: 0x0A, subclass: 0, protocol: 0, endpoints: [])).mayBeGoggles3OrIntegra)
        #expect(!Self.device(extra: USBInterface(number: 1, class: 0xFF, subclass: 0x42, protocol: 1, endpoints: [])).mayBeGoggles3OrIntegra)
        #expect(!Self.device(without: 7).mayBeGoggles3OrIntegra)
        for name in ["", "e3t2-X", "DJI Goggles Integra-X", "Goggles3-X"] { #expect(!Self.device(name).mayBeGoggles3OrIntegra) }
    }

    @Test func goggles3AreAskedAndThenTreatedAsGoggles3() throws {
        let link = Link([.identity: Self.identity("E3T ZV902"), Self.handshakeKind: Self.handshake])
        let goggles = goggles(link)
        guard case .goggles3(let answer) = try goggles.identify() else { Issue.record("not Goggles 3"); return }
        #expect(answer.firmware == "01.00.1400" && link.written.first == Duml.identityRequest())
        // Asked again at the next open: what they said before proves nothing about now.
        let before = link.written.count
        _ = try goggles.identify()
        #expect(link.written[before] == Duml.identityRequest() && link.opened == 2)
    }

    @Test(arguments: [GogglesModel.integra, .goggles2, .n3]) func anotherAnswerIsRefused(model: GogglesModel) throws {
        let link = Link([.identity: Self.identity("E3T " + model.rawValue.uppercased())])
        guard case .refused(let name, _) = try goggles(link).identify() else { Issue.record("not refused"); return }
        #expect(name == model.name && link.written == [Duml.identityRequest()])
        #expect(try !goggles(link).enableServiceMode { _ in })
        #expect(!link.written.contains(Duml.serviceModeRequest()))
    }

    /// Silence, and an answer that only looks like Goggles 3.
    @Test(arguments: [nil, Array("E3T ZV902".utf8)]) func noClearAnswerIsRefusedAtOnce(answer: [UInt8]?) throws {
        let link = Link(answer.map { [.identity: $0] } ?? [:])
        guard case .refused(_, let why) = try goggles(link).identify() else { Issue.record("not refused"); return }
        #expect(why.contains("Only the question for their model was sent") && why.contains("switch them on with the power button"))
        #expect(link.written == [Duml.identityRequest()])
    }

    @Test func noHandshakeIsSaid() throws {
        let link = Link([.identity: Self.identity("E3T ZV902")])
        guard case .refused(_, let why) = try goggles(link).identify() else { Issue.record("not refused"); return }
        #expect(why.contains("not to the handshake") && !link.written.contains(Duml.serviceModeRequest()))
    }

    /// No driver is ever set up for a device that may be an Integra.
    @Test func noDriverIsRefused() throws {
        let link = Link()
        link.driverIsMissing = true
        guard case .refused(_, let why) = try goggles(link).identify() else { Issue.record("not refused"); return }
        #expect(why.contains("Nothing was sent to them"))
    }

    @Test func besideAnotherDeviceNothingIsAsked() throws {
        let link = Link([.identity: Self.identity("E3T ZV902")])
        let two = goggles(link, isOnly: false)
        #expect(two.knownRefusal != nil && goggles(link).knownRefusal == nil)
        guard case .refused = try two.identify() else { Issue.record("not refused"); return }
        #expect(link.written.isEmpty)
    }
}
