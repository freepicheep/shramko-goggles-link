// Find the goggles on USB, read who they are, switch temporary service mode on.
//
// Ported from orchestrator/goggles_usb.py; handshake and enable flow from grom-labs/toolya
// cli/src/usb.rs (AGPL-3.0). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import GogglesProtocol

/// Why no goggles can be used right now.
public enum SelectionError: Error, Equatable, Sendable {
    case notConnected
    case twoGoggles([String])
}

extension [USBDeviceDescription] {
    /// The one device to talk to. Chosen by what it calls itself, never by its serial number: Goggles 3
    /// and Integra report the same one. Two Goggles 3 are refused, never guessed at.
    /// - Parameter name: part of the USB name, when the user chose a device.
    public func chooseGoggles(named name: String? = nil) throws(SelectionError) -> USBDeviceDescription {
        let candidates = filter { name.map($0.productName.lowercased().contains) ?? true }
        let goggles3 = candidates.filter { $0.verdict == .goggles3 }
        if goggles3.count > 1, name == nil {
            throw .twoGoggles(goggles3.map { "\($0.productName) at \($0.location)" })
        }
        guard let chosen = goggles3.first ?? candidates.first(where: { $0.verdict == .unknown }) ?? candidates.first
        else { throw .notConnected }
        return chosen
    }
}

/// What the goggles said about themselves.
public struct GogglesAnswer: Equatable, Sendable {
    public let model: GogglesModel
    public let deviceID: String
    public let firmware: String?

    public init(model: GogglesModel, deviceID: String, firmware: String?) {
        self.model = model
        self.deviceID = deviceID
        self.firmware = firmware
    }
}

public enum Identification: Equatable, Sendable {
    case goggles3(GogglesAnswer)
    /// Connected, but no answer: still starting, or switched off and only charging.
    case silent
    /// Not Goggles 3. Nothing but the identity request was ever sent.
    case refused(name: String, why: String)
}

/// One DJI device and its links, best first.
public final class GogglesConnection {
    private final class Candidate {
        let link: any BulkLink
        var model: GogglesModel?
        var wasAsked = false

        init(_ link: any BulkLink, model: GogglesModel?) {
            self.link = link
            self.model = model
        }
    }

    /// A link that answered the handshake as Goggles 3 and is still open. Only this can switch service
    /// mode on, and only `withVerifiedGoggles3` makes one (device-safety rule 2).
    struct VerifiedGoggles3 {
        fileprivate let link: any BulkLink
        let answer: GogglesAnswer

        fileprivate init(link: any BulkLink, answer: GogglesAnswer) {
            self.link = link
            self.answer = answer
        }
    }

    public let device: USBDeviceDescription
    /// Neither the name nor the interfaces say whether these are Goggles 3 or an Integra. They are asked every time a link is
    /// opened, before anything else, and only their own exact answer counts.
    public let asksForModel: Bool
    private let candidates: [Candidate]
    private let clock: any SessionClock

    private enum Timing {
        static let drainReads = 15, drain = 200
        static let reply = 300
        static let write = 500
        static let openingGap = 0.05, pieceGap = 0.06
        static let lateReplies = 20
        static let identityReplies = 4
        static let beforeSwitch = 0.2
        static let switchReply = 150, switchWait = 5.0
    }

    /// - Parameter isOnly: no other DJI device is connected.
    public init(device: USBDeviceDescription, links: [any BulkLink], isOnly: Bool = false, clock: any SessionClock) {
        self.device = device
        asksForModel = isOnly && device.mayBeGoggles3OrIntegra
        self.clock = clock
        let known: GogglesModel? = device.verdict == .goggles3 ? .goggles3 : nil
        candidates = links.map { Candidate($0, model: known) }
    }

    /// Opens the chosen device of a bus. Sends nothing.
    public convenience init(on bus: some USBBus, named name: String? = nil, clock: any SessionClock) throws {
        let devices = try bus.devices(), device = try devices.chooseGoggles(named: name)
        var links: [any BulkLink] = []
        for endpoints in Duml.endpoints {
            for interface in device.interfaces.sorted(by: { $0.number < $1.number })
            where interface.endpoints.isSuperset(of: [endpoints.out, endpoints.in]) {
                links.append(try bus.link(to: device, interface: interface.number, endpoints: endpoints))
            }
        }
        self.init(device: device, links: links, isOnly: devices.count == 1, clock: clock)
    }

    // MARK: - Public

    /// False when the system does not list the interface the goggles answer on.
    public var hasLink: Bool { !candidates.isEmpty }

    /// Asks the goggles who they are. Changes nothing on them.
    public func identify() throws -> Identification {
        if let knownRefusal { return knownRefusal }
        if asksForModel {
            do { return try askForModel() } catch USBError.noDriver { return unreadable("Nothing was sent to them") }
        }
        return try askAllLinks() ?? .silent
    }

    /// Such a device is not waited for: silent ones would be asked again and again, and they may be an Integra.
    private func askForModel() throws -> Identification {
        if let answer = try askAllLinks() { return answer }
        return unreadable(candidates.contains { $0.model == .goggles3 }
            ? "They answered as Goggles 3, but not to the handshake that was sent next" : "Only the question for their model was sent to them")
    }

    private func unreadable(_ sent: String) -> Identification {
        .refused(name: device.productName, why: "Their USB name and interfaces do not say whether they are Goggles 3 or Goggles Integra, "
                 + "and their model could not be read. \(sent). Goggles 3 that were switched on by charging can show on USB like this: "
                 + "switch them on with the power button and start again.")
    }

    /// nil when nobody answered.
    private func askAllLinks() throws -> Identification? {
        var refusal: Identification?
        let found = try eachOpenLink { candidate -> GogglesAnswer? in
            switch try verify(candidate) {
            case .goggles3(let verified): return verified.answer
            case .other(let name, let why): refusal = .refused(name: name, why: why)
            case .silent: break
            }
            return nil
        }
        return found.map(Identification.goggles3) ?? refusal
    }

    /// Switches temporary service mode on (undone by a restart of the goggles). True when the goggles
    /// left the bus to come back with it. Asks who they are again first, on the link it then uses.
    public func enableServiceMode(log: (String) -> Void) throws -> Bool {
        guard knownRefusal == nil else { return false }
        return try eachOpenLink { candidate -> Bool? in
            let name = "interface \(candidate.link.interface)"
            switch try verify(candidate) {
            case .goggles3(let goggles):
                log("handshake ok (\(name)) device \(goggles.answer.deviceID) fw \(goggles.answer.firmware ?? "unknown")")
                return try switchToServiceMode(goggles, log: log)
            case .other(let other, _):
                log("\(name): not DJI Goggles 3 (\(other)) - service mode refused")
            case .silent:
                log("\(name): no answer to the handshake")
            }
            return nil
        } ?? false
    }

    // MARK: - Steps

    /// What is known without asking: another model.
    public var knownRefusal: Identification? {
        guard !asksForModel, case .other(let model) = device.verdict else { return nil }
        return Self.refused(model, shownAs: device.productName)
    }

    private static func refused(_ model: GogglesModel?, shownAs id: String) -> Identification {
        if let model, let why = model.refusal { return .refused(name: model.name, why: why) }
        let shown = id.isEmpty ? "no identity" : id
        return .refused(name: "unknown device (\(shown))",
                        why: "This program does not know device \(shown), so nothing is sent to it.")
    }

    private enum Verification {
        case goggles3(VerifiedGoggles3)
        case other(name: String, why: String)
        case silent
    }

    private func verify(_ candidate: Candidate) throws -> Verification {
        let link = candidate.link
        do {
            try drain(link)
            guard let model = try model(of: candidate) else { return .silent }
            guard model == .goggles3 else { return .other(name: model.name, why: model.refusal ?? "") }
            let reply = try shakeHands(link)
            guard reply.contains(Duml.handshakeEnd), let found = Duml.describe(handshakeReply: reply) else { return .silent }
            // The handshake names the device too, and it must not disagree.
            guard let id = found.id, GogglesModel(identifiedIn: id) == .goggles3 else {
                let shown = found.id ?? "no identity"
                return .other(name: "unknown device (\(shown))", why: "its handshake names \(shown), not Goggles 3")
            }
            return .goggles3(VerifiedGoggles3(
                link: link, answer: GogglesAnswer(model: .goggles3, deviceID: id, firmware: found.firmware)))
        } catch USBError.gone, USBError.writeTimedOut {
            return .silent
        }
    }

    /// Tries `body` on every link that can be opened until one gives a value. When another program holds
    /// all of them, or no driver is there, that is the error.
    private func eachOpenLink<T>(_ body: (Candidate) throws -> T?) throws -> T? {
        var problem: USBError?, opened = false
        for candidate in candidates {
            do {
                try candidate.link.open()
            } catch {
                switch error {
                case .busy, .noDriver: problem = error
                case .gone, .writeTimedOut, .unusable, .assistantRuns: break
                }
                continue
            }
            opened = true
            defer { candidate.link.close() }
            if let value = try body(candidate) { return value }
        }
        if !opened, let problem { throw problem }
        return nil
    }

    private func drain(_ link: any BulkLink) throws {
        for _ in 0..<Timing.drainReads where try link.read(timeoutMilliseconds: Timing.drain).isEmpty { return }
    }

    /// A device whose name says nothing, or a link that may be another device's, gets exactly one identity request, and nothing
    /// else before its answer.
    private func model(of candidate: Candidate) throws -> GogglesModel? {
        if !asksForModel, candidate.wasAsked || (candidate.model != nil && candidate.link.isProven) { return candidate.model }
        candidate.wasAsked = true
        candidate.model = nil
        try candidate.link.write(Duml.identityRequest(), timeoutMilliseconds: Timing.write)
        var reply: [UInt8] = []
        for _ in 0..<Timing.identityReplies where candidate.model == nil {
            let data = try candidate.link.read(timeoutMilliseconds: Timing.reply)
            if data.isEmpty { break }
            reply += data
            candidate.model = Duml.model(inIdentityReply: reply)
            if asksForModel, candidate.model == .goggles3, !Duml.saysGoggles3(identityReply: reply) { candidate.model = nil }
        }
        return candidate.model
    }

    private func shakeHands(_ link: any BulkLink) throws -> [UInt8] {
        var reply: [UInt8] = []
        func isComplete() throws -> Bool {
            reply += try link.read(timeoutMilliseconds: Timing.reply)
            return reply.contains(Duml.handshakeEnd)
        }
        for (i, packet) in Duml.handshake.enumerated() {
            do {
                try link.write(packet, timeoutMilliseconds: Timing.write)
            } catch USBError.gone, USBError.writeTimedOut {
                break
            }
            try clock.sleep(i < Duml.handshakeOpeningCount ? Timing.openingGap : Timing.pieceGap)
            if try isComplete() { return reply }
        }
        for _ in 0..<Timing.lateReplies where try isComplete() { break }
        return reply
    }

    private func switchToServiceMode(_ goggles: VerifiedGoggles3, log: (String) -> Void) throws -> Bool {
        let done = "service mode enabled by cmd_id 0x64"
        try clock.sleep(Timing.beforeSwitch)
        do {
            try drain(goggles.link)
        } catch USBError.gone {
            return true
        }
        log("enabling service mode (cmd_id 0x64)...")
        do {
            try goggles.link.write(Duml.serviceModeRequest(), timeoutMilliseconds: Timing.write)
            let deadline = clock.now + Timing.switchWait
            while clock.now < deadline { _ = try goggles.link.read(timeoutMilliseconds: Timing.switchReply) }
        } catch USBError.gone {
            log(done)
            return true
        } catch USBError.writeTimedOut {
            log("cmd_id 0x64 was not sent (USB write timed out)")
        }
        log("cmd_id 0x64 did not switch")
        return false
    }
}
