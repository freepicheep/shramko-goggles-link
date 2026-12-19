import Foundation
import GogglesStream
import Testing
@testable import GogglesSession

@Suite("What a run tells the window")
struct EventLineTests {
    private static let numbers = StreamNumbers(sendFPS: 99.5, shownFPS: 98, latencyP50: 12.25, latencyP95: 20, line: "fps 99.5")

    @Test(arguments: SessionState.allCases.map { .event(.state($0)) } + [
        .event(.log("[2/6] push")), .event(.warning("hot: 80 °C \"now\"")), .event(.device(.init(isConnected: false))),
        .event(.device(.init(isInServiceMode: true))), .event(.device(.init(model: "DJI Goggles 3", firmware: "01.00.1400", deviceID: "a/b"))),
        .event(.numbers(numbers)), .event(.picture(capture: "screen", encoder: "x", fps: 100, shown: 3)),
        .problem(.init(.gogglesLost, "gone")), .exit(0), .exit(130),
    ] as [EventLine])
    func readsWhatItWrote(line: EventLine) throws {
        let written = try #require(line.lines.first)
        #expect(line.lines.count == 1 && !written.contains(UInt8(ascii: "\n")))
        #expect(EventLine(written) == line)
    }

    @Test func textOfSeveralLines() {
        let lines = EventLine.event(.log("one\n\ntwo")).lines
        #expect(lines.compactMap { EventLine($0) } == [.event(.log("one")), .event(.log("")), .event(.log("two"))])
    }

    @Test(arguments: ["", "* daemon started successfully", "{}", #"{"v":2,"event":"exit","code":0}"#, #"{"v":1,"event":"new"}"#,
                      #"{"v":1,"event":"state","state":"flying"}"#, #"{"v":1,"event":"exit","code":"0"}"#,
                      #"{"v":1,"event":"stats","send_fps":true}"#])
    func noEvent(line: String) { #expect(EventLine(Array(line.utf8)) == nil) }

    @Test func journal() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = folder.appendingPathComponent("a/ü.log")
        Journal(place).write("one".utf8)
        Journal(place).write("two".utf8)
        let lines = try String(contentsOf: place, encoding: .utf8).split(separator: "\n")
        #expect(lines.map { $0.dropFirst(24) } == ["one", "two"])
        #expect(lines.allSatisfy { $0.prefixMatch(of: #/\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3} /#) != nil })

        try Data(count: 3 << 20).write(to: place)
        Journal(place).write("new".utf8)
        #expect(try Data(contentsOf: place).count == 28)
        #expect(try Data(contentsOf: folder.appendingPathComponent("a/ü.1.log")).count == 3 << 20)
    }
}
