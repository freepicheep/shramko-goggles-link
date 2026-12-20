import Foundation
import GogglesLinkCore
import GogglesProtocol
import GogglesSession
import GogglesStream
import GogglesView
import Testing
@testable import GogglesEngine

@Suite("Arguments, events and files")
struct CommandLineTests {
    private func stream(_ arguments: String) throws -> Request.Stream {
        guard case .run(let stream) = try Request(arguments.split(separator: " ").map(String.init)).command else {
            throw Request.Problem(text: "not a run")
        }
        return stream
    }

    /// Everything the app can ask for is understood.
    @Test(arguments: StreamSettings.Source.allCases, StreamSettings.Preset.allCases)
    func whatTheAppSends(source: StreamSettings.Source, preset: StreamSettings.Preset) throws {
        for encoder in StreamSettings.Encoder.allCases {
            for rate in StreamSettings.FrameRate.allCases {
                let settings = StreamSettings(source: source, displayIndex: 1, zoom: 1.5, frameRate: rate, preset: preset,
                                              encoder: encoder, megabits: 25, picture: .fill, panX: 0.25, windowID: 77,
                                              showsFrameRate: true, film: "/a b.mp4", filmAngle: 80, website: .deovr, isFixedInSpace: true,
                                              spaceSize: 60, spaceCurve: 0.5)
                let request = try Request(["--watch-parent"] + settings.backendArguments(captureHelper: "/x/gl-engine"))
                guard case .run(let stream) = request.command else { throw Request.Problem(text: "not a run") }
                #expect(request.watchesParent && stream.megabits == 25)
                #expect(stream.fps == (rate == .automatic ? 100 : rate.rawValue))
                #expect(stream.target == [.test: nil, .film: nil, .web: nil, .desktop: .display(1), .window: .window(77)][source]!)
                #expect(stream.framing.zoom == 1.5)
                #expect(stream.showsFrameRate == settings.showsScreen)
                #expect(stream.film == (source == .film ? .init(path: "/a b.mp4", degreesAcross: 80) : nil))
                #expect(stream.website?.degreesAcross == (source == .web ? 80 : nil))
                #expect(stream.website?.start.host() == (source == .web ? "deovr.com" : nil))
                #expect(stream.space == (settings.showsScreen ? SpaceScreen(size: 60, curve: 0.5) : nil))
                if settings.showsScreen { #expect(stream.framing.picture == .fill && stream.framing.panX == 0.25) }
                #expect(stream.notes.isEmpty == (encoder != .x264 || source == .window))
            }
        }
    }

    /// The app's choices and the engine's limits are written down twice.
    @Test func sameLimits() {
        #expect(StreamSettings.filmAngleRange == FilmProjection.angles && StreamSettings.defaultFilmAngle == FilmProjection.usualAngle)
        #expect(StreamSettings.spaceSizeRange == SpaceScreen.sizes && StreamSettings.spaceCurveRange == SpaceScreen.curves)
        #expect(SpaceScreen(size: StreamSettings.defaultSpaceSize, curve: StreamSettings.defaultSpaceCurve) == SpaceScreen())
        let asked: [HeadRequest] = [.recenter, .play, .pause, .skip(-10), .angle(70), .size(55)]
        let heard: [HeadCommand] = [.recenter, .play, .pause, .skip(-10), .angle(70), .size(55)]
        #expect(asked.map { HeadCommand(line: $0.line) } == heard)
    }

    @Test func defaultsAndLimits() throws {
        #expect(try stream("run") == Request.Stream(target: .display(0)))
        #expect(try stream("run -- --preset quality").megabits == 50)
        #expect(try stream("run --source film --film /a.mp4") == Request.Stream(film: .init(path: "/a.mp4", degreesAcross: 60)))
        #expect(try stream("run --source film --film /a.mp4 --film-angle 90").film?.degreesAcross == 90)
        #expect(try stream("run --space") == Request.Stream(target: .display(0), space: SpaceScreen()))
        #expect(try stream("run --space --window 7 --space-size 70 --space-curve 0").space == SpaceScreen(size: 70, curve: 0))
        let capped = try stream("run --source test -- --mbit 80")
        #expect(capped.megabits == 60 && capped.notes.count == 1)
    }

    @Test(arguments: ["", "fly", "detect now", "run --source camera", "run -- --fps 60", "run -- --fps", "run -- --zoom nan",
                      "run --picture stretch", "run --source web", "run --source web --web ftp://a.b", "run --source film", "run --source film --film /a.mp4 --film-angle 5", "run --space --source test",
                      "run --space --space-size 500", "run --window 0", "run -- --display -1", "run --display 1", "run -- --window 5"])
    func refused(arguments: String) {
        #expect(throws: Request.Problem.self) { try Request(arguments.split(separator: " ").map(String.init)) }
    }

    /// Every event the engine can write is one the app knows.
    @Test func theAppUnderstandsEveryEvent() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pipe = Pipe(), journal = folder.appendingPathComponent("a/session.log")
        let output = Output(listener: pipe.fileHandleForWriting.fileDescriptor, journal: journal)
        for state in SessionState.allCases { output.report(.state(state)) }
        for code in SessionProblem.Code.allCases { output.problem(SessionProblem(code, "Ärger \"\(code)\"")) }
        output.report(.log("one\ntwo"))
        output.report(.warning("/dev/mem"))
        output.report(.device(ConnectedDevice(isConnected: false)))
        output.report(.device(ConnectedDevice(model: "DJI Goggles 3", firmware: "01.00.1600", deviceID: "x")))
        output.report(.picture(capture: "test", encoder: "e", fps: 100, shown: 30))
        output.exit(3)
        try pipe.fileHandleForWriting.close()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let lines = text.split(separator: "\n").map(String.init)
        let events = lines.map(BackendEvent.parse)
        let states = SessionState.allCases.compactMap { BackendState(rawValue: $0.rawValue) }
        #expect(states.count == SessionState.allCases.count)
        #expect(events == states.map(BackendEvent.state)
                + SessionProblem.Code.allCases.map { .error(code: $0.rawValue, text: "Ärger \"\($0)\"") }
                + [.log(.info, "one"), .log(.info, "two"), .log(.warn, "/dev/mem"),
                   .device(DeviceInfo(connected: false, model: nil, firmware: nil)),
                   .device(DeviceInfo(model: "DJI Goggles 3", firmware: "01.00.1600")),
                   .picture(PictureInfo(capture: "test", encoder: "e", fps: 100)), .exit(code: 3)])
        for code in SessionProblem.Code.allCases where code != .internal {
            #expect(Guidance.help(forErrorCode: code.rawValue) != Guidance.help(forErrorCode: "internal"))
        }
        // The journal has the same lines, each with the time in front.
        let journaled = try String(contentsOf: journal, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(journaled.map { String($0.dropFirst(24)) } == lines)
        #expect(journaled.allSatisfy { $0.prefixMatch(of: #/\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3} /#) != nil })
    }

    @Test func theAppGoingAwayDoesNotMatter() {
        signal(SIGPIPE, SIG_IGN)
        let pipe = Pipe()
        let output = Output(listener: pipe.fileHandleForWriting.fileDescriptor, journal: nil)
        try? pipe.fileHandleForReading.close()
        output.log("nobody reads this")
        output.log("nor this")
    }

    @Test func journalPlace() {
        #expect(Output.journal(["GL_JOURNAL": " OFF "]) == nil)
        #expect(Output.journal(["GL_JOURNAL": "/x/y"])?.path == "/x/y")
        #expect(Output.journal([:])?.path.hasSuffix("/Library/Logs/Goggles Link/session.log") == true)
        #expect(Output.journal(["HOME": "/x"])?.path == "/x/Library/Logs/Goggles Link/session.log")
    }

    @Test func oneCopyPerMac() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var first = InstanceLock(["TMPDIR": folder.path])
        #expect(first != nil && InstanceLock(["TMPDIR": folder.path]) == nil)
        first = nil
        #expect(InstanceLock(["TMPDIR": folder.path]) != nil)
    }

    @Test(arguments: [(nil, false), ("{}", false), (#"{"analog_seen":false,"keep":null,"try_up":""}"#, false),
                      (#"{"analog_seen":true}"#, true), (#"{"keep_goggles":{"a":1}}"#, true), ("[]", true), ("{", true)])
    func analogWasSeen(content: String?, expected: Bool) throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = home.appendingPathComponent("ShramkoGogglesLink/analog")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        try content?.write(to: folder.appendingPathComponent("panel-state.json"), atomically: true, encoding: .utf8)
        #expect(AnalogPanel.sawAnalog(home: home) == expected)
    }
}
