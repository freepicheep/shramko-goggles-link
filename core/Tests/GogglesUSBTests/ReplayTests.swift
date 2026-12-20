import Foundation
import GogglesProtocol
import Testing
@testable import GogglesUSB

/// What the Python did with the same goggles (tests/swift_core/golden_usb.py), and what they answered.
final class Tape: SessionClock, @unchecked Sendable {
    enum Cell: Decodable, Equatable {
        case number(Double), text(String)
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            self = if let n = try? c.decode(Double.self) { .number(n) } else { .text(try c.decode(String.self)) }
        }
    }

    struct Recording: Decodable {
        let known: Bool
        let steps, result: [String]
        let interfaces: [Int]
        let ops: [[Cell]]
    }

    var now = 100.0
    private(set) var rest: ArraySlice<[Cell]>
    private(set) var firstDifference: String?

    init(_ ops: [[Cell]]) { rest = ops[...] }

    /// The next recorded step must be this one; returns the recorded answer behind it.
    func expect(_ step: [Cell]) -> String {
        guard let next = rest.popFirst(), Array(next.prefix(step.count)) == step else {
            firstDifference = firstDifference ?? "did \(step)"
            return "gone"
        }
        if case .text(let answer)? = next.dropFirst(step.count).first { return answer }
        return ""
    }

    func sleep(_ seconds: Double) {
        _ = expect([.text("sleep"), .number(seconds)])
        now += seconds
    }
}

private final class TapeLink: BulkLink {
    let endpoints = Duml.endpoints[0]
    let interface: Int
    private let tape: Tape

    init(_ tape: Tape, interface: Int) {
        self.tape = tape
        self.interface = interface
    }

    private func step(_ name: String, _ more: Tape.Cell...) -> String {
        tape.expect([.text(name), .number(Double(interface))] + more)
    }

    func open() throws(USBError) {
        if step("open") == "busy" { throw .busy("in use") }
    }

    func close() { _ = step("close") }

    func write(_ packet: [UInt8], timeoutMilliseconds: Int) throws(USBError) {
        let hex = packet.map { String(format: "%02x", $0) }.joined()
        switch step("write", .text(hex), .number(Double(timeoutMilliseconds))) {
        case "gone": throw .gone("x")
        case "timeout": throw .writeTimedOut
        default: return
        }
    }

    func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] {
        let answer = step("read", .number(Double(timeoutMilliseconds)))
        if answer == "gone" { throw .gone("x") }
        if answer.isEmpty { tape.now += Double(timeoutMilliseconds) / 1000 }
        return stride(from: 0, to: answer.count, by: 2).map {
            let start = answer.index(answer.startIndex, offsetBy: $0)
            return UInt8(answer[start..<answer.index(start, offsetBy: 2)], radix: 16)!
        }
    }
}

private let interfaces = [USBInterface(number: 4, class: 0xFF, subclass: 0xFF, protocol: 0, endpoints: [4, 0x85])]

@Suite("The USB traffic is the Python's, packet for packet")
struct USBReplayTests {
    static let recordings: [String: Tape.Recording] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden/usb.json")
        return try! JSONDecoder().decode([String: Tape.Recording].self, from: Data(contentsOf: url))
    }()

    @Test(arguments: recordings.keys.sorted())
    func replay(name: String) throws {
        let recording = try #require(Self.recordings[name])
        let tape = Tape(recording.ops)
        let device = USBDeviceDescription(productName: recording.known ? "Goggles3-X" : "", location: "1-1",
                                          release: 0x0100, interfaces: interfaces)
        let goggles = GogglesConnection(device: device, links: recording.interfaces.map { TapeLink(tape, interface: $0) },
                                        clock: tape)
        let result = try recording.steps.map { step in
            do {
                guard step == "detect" else {
                    return try goggles.enableServiceMode { _ in } ? "switched" : "not switched"
                }
                return switch try goggles.identify() {
                case .goggles3(let answer): "\(answer.deviceID) \(answer.firmware ?? "")"
                case .silent: "silent"
                case .refused(let name, _): "refused " + (GogglesModel.allCases.first { $0.name == name }?.rawValue ?? name)
                }
            } catch USBError.busy {
                return "busy"
            }
        }
        #expect(tape.firstDifference == nil)
        #expect(tape.rest.isEmpty, "the Python went on: \(tape.rest.first ?? [])")
        #expect(result == recording.result)
    }
}

@Suite("Which device is talked to at all")
struct SelectionTests {
    private func device(_ name: String, at location: String = "1-1", _ extra: [USBInterface] = []) -> USBDeviceDescription {
        USBDeviceDescription(productName: name, location: location, release: 0x0100, interfaces: interfaces + extra)
    }

    private struct NeverUsed: SessionClock {
        var now: Double { 0 }
        func sleep(_: Double) throws(Interrupted) { Issue.record("waited") }
    }

    private final class Untouchable: BulkLink {
        let endpoints = Duml.endpoints[0]
        let interface = 4
        func open() throws(USBError) { Issue.record("opened") }
        func close() {}
        func write(_: [UInt8], timeoutMilliseconds: Int) throws(USBError) { Issue.record("wrote") }
        func read(timeoutMilliseconds: Int) throws(USBError) -> [UInt8] { Issue.record("read"); return [] }
    }

    @Test func goggles3Win() throws {
        let all = [device("Integra-1"), device("mystery"), device("Goggles3-1")]
        #expect(try all.chooseGoggles().productName == "Goggles3-1")
        #expect(try Array(all.prefix(2)).chooseGoggles().productName == "mystery")
        #expect(try Array(all.prefix(1)).chooseGoggles().productName == "Integra-1")
        #expect(throws: SelectionError.notConnected) { try [USBDeviceDescription]().chooseGoggles() }
    }

    @Test func twoGoggles3AreNeverGuessedAt() throws {
        let two = [device("Goggles3-1", at: "1-1"), device("Goggles3-2", at: "1-2")]
        #expect(throws: SelectionError.twoGoggles(["Goggles3-1 at 1-1", "Goggles3-2 at 1-2"])) { try two.chooseGoggles() }
        #expect(try two.chooseGoggles(named: "goggles3-2").location == "1-2")
        #expect(throws: SelectionError.notConnected) { try two.chooseGoggles(named: "other") }
    }

    @Test("Another model by its name is not even opened", arguments: ["Integra-1", "Goggles2-1", "Goggles N3-1"])
    func otherModels(name: String) throws {
        let goggles = GogglesConnection(device: device(name), links: [Untouchable()], clock: NeverUsed())
        guard case .refused = try goggles.identify() else { Issue.record("not refused"); return }
        #expect(try !goggles.enableServiceMode { _ in })
    }

    @Test func descriptors() {
        let adb = USBInterface(number: 2, class: 0xFF, subclass: 0x42, protocol: 1, endpoints: [])
        #expect(device("Goggles3-1", [adb]).isInServiceMode)
        #expect(!device("Goggles3-1").isInServiceMode)
        #expect(USBDeviceDescription(productName: "", location: "", release: 0x0540, interfaces: []).runsTinkerglass)
        #expect(!device("Goggles3-1").runsTinkerglass)
    }
}
