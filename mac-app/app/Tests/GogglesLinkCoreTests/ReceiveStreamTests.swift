import Foundation
import Testing

@testable import GogglesLinkCore

@Suite("Empfang: Brille auf den Mac")
struct ReceiveStreamTests {
    private func framed(_ unit: [UInt8]) -> Data {
        let length = UInt32(unit.count)
        return Data([UInt8(length >> 24), UInt8((length >> 16) & 0xFF), UInt8((length >> 8) & 0xFF),
                     UInt8(length & 0xFF)] + unit)
    }

    @Test("Einheiten kommen ganz an, auch wenn die Pipe sie zerteilt")
    func unitsSurviveAnySplit() {
        let first: [UInt8] = [0, 0, 0, 1, 0x67, 1, 2, 3]
        let second: [UInt8] = [0, 0, 0, 1, 0x41, 9]
        let stream = framed(first) + framed(second)
        for cut in 0...stream.count {
            var buffer = UnitFrames()
            var units: [Data] = []
            for chunk in [stream.prefix(cut), stream.suffix(stream.count - cut)] {
                let result = buffer.appending(Data(chunk))
                units += result.units
                buffer = result.buffer
            }
            #expect(units == [Data(first), Data(second)], "cut at \(cut)")
        }
    }

    @Test("Eine unmögliche Länge hält den Strom an")
    func impossibleLengthStops() {
        let result = UnitFrames().appending(Data([0x7F, 0xFF, 0xFF, 0xFF, 1, 2, 3]))

        #expect(result.units.isEmpty)
        #expect(result.buffer.isBroken)
        #expect(result.buffer.appending(framed([1])).units.isEmpty)
    }

    @Test("NAL-Einheiten mit Startcodes aus drei und vier Bytes")
    func splitsNalUnits() {
        let data = Data([0, 0, 0, 1, 0x67, 0xAA, 0, 0, 1, 0x68, 0xBB, 0, 0, 0, 1, 0x65, 0x88, 0x01])
        let units = H264Units.nalUnits(data)

        #expect(units == [Data([0x67, 0xAA]), Data([0x68, 0xBB]), Data([0x65, 0x88, 0x01])])
        #expect(units.map(H264Units.type(of:)) == [7, 8, 5])
    }

    @Test("Längenpräfix statt Startcode, Bytes unverändert")
    func lengthPrefixed() {
        let out = H264Units.lengthPrefixed([Data([0x65, 0x88]), Data([0x06])])

        #expect(out == Data([0, 0, 0, 2, 0x65, 0x88, 0, 0, 0, 1, 0x06]))
    }

    @Test("Statuszeile liefert Phase, Größe, Bildrate und Mbit/s")
    func parsesStatus() throws {
        let line = #"{"v":1,"event":"receive","phase":"live","message":"live","detail":"","recording":true,"#
            + #""record_file":"/Users/x/Movies/Goggles Link/a.h264","folder":"/Users/x/Movies/Goggles Link","#
            + #""via":"usb","usb_problem":"","pipe_dropped":2,"width":1920,"height":1080,"fps":59.94,"mbps":12.5,"#
            + #""pictures":300,"dropped":1,"seconds":5.0}"#

        guard case .status(let status) = ReceiveLine.parse(line: line) else {
            Issue.record("not a status line")
            return
        }
        #expect(status.phase == .live)
        #expect(status.width == 1920 && status.height == 1080)
        #expect(status.fps == 59.94 && status.mbps == 12.5)
        #expect(status.recording && status.recordFile.hasSuffix("a.h264"))
        #expect(status.dropped == 1 && status.pipeDropped == 2)
    }

    @Test("Ohne Messwerte bleiben die Zahlen leer")
    func statusWithoutNumbers() {
        let line = #"{"v":1,"event":"receive","phase":"waiting_link","message":"no_adapter","detail":"","#
            + #""width":null,"height":null,"fps":null,"mbps":null}"#

        guard case .status(let status) = ReceiveLine.parse(line: line) else {
            Issue.record("not a status line")
            return
        }
        #expect(status.phase == .waitingLink && status.message == "no_adapter")
        #expect(status.width == nil && status.fps == nil && status.mbps == nil)
    }

    @Test("Jede Phase des Python-Empfängers wird erkannt",
          arguments: ["idle", "preparing", "waiting_link", "waiting_picture", "live", "stopping", "error"])
    func parsesEveryPhase(raw: String) {
        let parsed = ReceiveLine.parse(line: #"{"v":1,"event":"receive","phase":"\#(raw)"}"#)

        guard case .status(let status) = parsed else {
            Issue.record("phase \(raw) not recognised")
            return
        }
        #expect(status.phase.rawValue == raw)
    }

    @Test("Ende, Protokoll und fremde Zeilen")
    func otherLines() {
        #expect(ReceiveLine.parse(line: #"{"v":1,"event":"exit","code":3}"#) == .exit(3))
        #expect(ReceiveLine.parse(line: #"{"v":1,"event":"log","level":"info","text":"hi"}"#) == .log("hi"))
        #expect(ReceiveLine.parse(line: "Traceback (most recent call last):") == .unparsed("Traceback (most recent call last):"))
    }

    @Test("Der Empfänger startet mit derselben Swift-Engine wie der Sender")
    func receiveCommand() throws {
        let toolchain = Toolchain(paths: [
            .upstream: "/App/Resources/upstream",
            .adb: "/App/Resources/bin/adb",
        ], engine: "/App/MacOS/gl-engine")

        let command = try #require(toolchain.receiveCommand(arguments: ["--watch-parent", "--record"],
                                                             baseEnvironment: [:]))

        #expect(command.executable == "/App/MacOS/gl-engine")
        #expect(command.arguments == ["--watch-parent", "receive", "--record"])
        #expect(command.environment["SHRAMKO_ADB"] == "/App/Resources/bin/adb")
        #expect(Toolchain(paths: [:]).receiveCommand(arguments: [], baseEnvironment: [:]) == nil)
    }

    @Test("Ohne Zustimmung kein Start; mit Zustimmung trägt der Befehl die Flagge")
    func receiveConsent() {
        var consent = ReceiveConsent()
        #expect(!consent.isGiven)
        #expect(consent.arguments(folder: "/Users/x/Movies/Goggles Link") == nil)
        consent.give()
        #expect(consent.isGiven)
        #expect(consent.arguments(folder: "/Users/x/Movies/Goggles Link")
                == ["--watch-parent", "--consent-service-mode", "--folder", "/Users/x/Movies/Goggles Link"])
        #expect(ReceiveConsent.flag == "--consent-service-mode")
    }
}
