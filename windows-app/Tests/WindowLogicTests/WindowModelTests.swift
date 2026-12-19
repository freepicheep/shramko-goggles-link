import Foundation
import GogglesProtocol
import GogglesSession
import GogglesStream
import GogglesWindows
import Testing
@testable import WindowLogic

/// goggles-link as a test plays it.
private final class FakeEngine: Engine {
    struct Run: Sendable { let arguments: [String], line: @Sendable ([UInt8]) -> Void, ended: @Sendable (Int32) -> Void }
    let runs = Locked<[Run]>([]), stops = Locked(0)
    var refuses: Bool { get { refusal.value } set { refusal.value = newValue } }
    private let refusal = Locked(false)

    func stop() { stops.with { $0 += 1 } }

    func launch(_ run: Run) throws(EngineFailure) -> any Engine {
        if refuses { throw EngineFailure(text: "not there") }
        runs.with { $0.append(run) }
        return self
    }

    func say(_ lines: EventLine...) {
        for line in lines.flatMap(\.lines) { runs.value.last?.line(Array(line)) }
    }
}

@MainActor
@Suite("What the window does")
struct WindowModelTests {
    private let engine = FakeEngine()
    private let place = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/settings.json")
    private let screens = Locked([ScreenInfo(id: .init(output: 1), number: 2, width: 1920, height: 1080, isMain: false),
                                  ScreenInfo(id: .init(), number: 1, width: 2560, height: 1440, isMain: true)])
    private let numbers = StreamNumbers(sendFPS: 100, shownFPS: 99, latencyP50: 10, latencyP95: 20, line: "")

    private func model() -> WindowModel {
        let (engine, screens) = (engine, screens)
        return WindowModel(file: SettingsFile(place: place), findScreens: { screens.value }) { arguments, line, ended throws(EngineFailure) in
            try engine.launch(.init(arguments: arguments, line: line, ended: ended))
        }
    }

    private func accepted() -> WindowModel {
        let model = model()
        model.acceptTerms()
        return model
    }

    private func settled(_ isSo: () -> Bool) async {
        for _ in 0..<500 { if isSo() { break }; try? await Task.sleep(for: .milliseconds(2)) }
    }

    @Test func nothingBeforeTheNotesAreAccepted() {
        let model = model()
        model.startStream()
        model.uninstall()
        #expect(!model.canStart && engine.runs.value.isEmpty)
        model.acceptTerms()
        #expect(model.canStart && self.model().hasAcceptedTerms)
    }

    @Test func oneStream() async throws {
        let model = accepted()
        (model.settings.fps, model.settings.megabits, model.settings.sendsPose) = (50, 12, false)
        model.startStream()
        model.startStream()         // a second click
        let run = try #require(engine.runs.value.first)
        #expect(engine.runs.value.count == 1 && !model.canStart)
        let request = try Request(run.arguments)
        #expect(request.command == .run && request.sendsEvents && request.screen == .init())
        #expect(request.fps == 50 && request.megabits == 12 && request.posePort == 0)

        engine.say(.event(.device(.init(model: "DJI Goggles 3", firmware: "01.00.1400"))), .event(.state(.streaming)),
                   .event(.numbers(numbers)))
        run.line(Array("* daemon started\r".utf8))
        await settled { model.run.numbers != nil && !model.run.log.isEmpty }
        #expect(model.run.isStreaming && model.run.numbers == numbers && model.run.device?.model == "DJI Goggles 3")
        #expect(model.run.log == ["* daemon started"])

        model.stop()
        model.stop()
        #expect(engine.stops.value == 1 && !model.run.canStop && model.run.phase == .running(.stopping))
        engine.say(.event(.state(.streaming)), .event(.numbers(numbers)), .event(.state(.stopping)), .event(.state(.stopped)), .exit(0))
        await settled { !model.run.isRunning }
        #expect(model.run.phase == .finished && model.run.numbers == nil)
        #expect(!model.canStart)            // its process is still there
        run.ended(0)
        await settled { model.canStart }
        #expect(model.canStart)
    }

    /// Windows asks for administrator rights: the window has to say why.
    @Test func whatTheUserHasToDoIsShownUntilTheNextStep() async {
        let model = accepted()
        model.startStream()
        engine.say(.event(.state(.waitingForUSB)), .event(.warning("click Yes")))
        await settled { model.run.notice != nil }
        #expect(model.run.notice == "click Yes" && model.run.log.last == "WARNING: click Yes")
        engine.say(.event(.state(.enablingService)))
        await settled { model.run.notice == nil }
        #expect(model.run.notice == nil)
        engine.say(.event(.warning("again")), .exit(0))
        await settled { !model.run.isRunning }
        #expect(model.run.notice == nil)
    }

    @Test func problems() async {
        let model = accepted()
        model.startStream()
        engine.say(.problem(.init(.noDriver, "no driver")))
        await settled { !model.run.log.isEmpty }
        #expect(model.run.isRunning)        // the goggles are still being set back
        engine.say(.exit(1))
        engine.runs.value[0].ended(1)
        await settled { model.canStart }
        #expect(model.run.phase == .failed(.init(.noDriver, "no driver")))

        model.startStream()
        #expect(model.run.log.isEmpty && model.run.isRunning)
        engine.runs.value[1].ended(-1_073_741_819)      // it crashed
        await settled { !model.run.isRunning }
        guard case .failed(let problem) = model.run.phase else { Issue.record("not failed"); return }
        #expect(problem.code == .internal && problem.text.contains("-1073741819"))

        engine.refuses = true
        model.startStream()
        guard case .failed(let missing) = model.run.phase else { Issue.record("not failed"); return }
        #expect(missing.text.contains("not there") && model.canStart)
    }

    @Test func aRemovalIsNotInterrupted() async throws {
        let model = accepted()
        model.uninstall()
        #expect(try Request(#require(engine.runs.value.first).arguments).command == .uninstall)
        engine.say(.event(.state(.uninstalling)))
        await settled { model.run.phase == .running(.uninstalling) }
        model.stop()
        #expect(!model.run.canStop && engine.stops.value == 0)
    }

    @Test func theChosenScreen() {
        let model = accepted()
        #expect(model.screen?.number == 1)
        model.settings.screen = .init(output: 1)
        #expect(model.screen?.number == 2 && self.model().screen?.number == 2)
        screens.with { _ = $0.removeFirst() }       // unplugged
        model.refreshScreens()
        #expect(model.screen?.number == 1)
        #expect(model.screen?.name == "Screen 1, 2560 × 1440, main")
    }

    @Test func settingsFromElsewhere() throws {
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"fps": 60, "megabits": 900, "sendsPose": "yes", "acceptedTerms": 1, "new": []}"#.utf8).write(to: place)
        let settings = SettingsFile(place: place).read()
        #expect(settings.fps == 100 && settings.megabits == 30 && settings.sendsPose && settings.acceptedTerms == 1)
        try Data("broken".utf8).write(to: place)
        #expect(SettingsFile(place: place).read() == Settings())
        #expect(SettingsFile.standard([:]).place == nil)
    }

    @Test func theLogHasAnEnd() {
        var run = RunState.started(.stream)
        for number in 0...RunState.mostLines { run.add("\(number)") }
        #expect(run.log.count == RunState.mostLines && run.log.first == "1")
    }

    @Test func analogGateBlocksPCScreenAndConsentIsRequired() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try Data(#"{"keep": true}"#.utf8).write(to: base.appendingPathComponent("panel-state.json"))

        let analog = AnalogWindowModel.isolatedForTests(baseDirectory: base)
        let (engine, screens) = (engine, screens)
        let model = WindowModel(file: SettingsFile(place: place), findScreens: { screens.value }, analog: analog) { arguments, line, ended throws(EngineFailure) in
            try engine.launch(.init(arguments: arguments, line: line, ended: ended))
        }
        model.acceptTerms()
        #expect(analog.pcScreenGate == .keep)
        #expect(analog.pcScreenGateMessage != nil)
        #expect(!model.canStart)
        model.startStream()
        #expect(engine.runs.value.isEmpty)

        analog.perform("install")
        #expect(analog.pendingConsentAction == "install" && analog.pendingConsentTitle != nil)
        analog.confirmPendingAction() // unchecked: stays pending
        #expect(analog.pendingConsentAction == "install")
        analog.dismissConsent()
        #expect(analog.pendingConsentAction == nil && !analog.consentChecked)
    }
}

#if !os(Windows)        // the stand-in for goggles-link is a shell script
@Suite("goggles-link's process")
struct EngineProcessTests {
    private let lines = Locked<[String]>([]), code = Locked<Int32?>(nil)

    private func start(_ script: String, _ arguments: [String] = []) throws -> EngineProcess {
        let program = FileManager.default.temporaryDirectory.appendingPathComponent("engine-\(UUID().uuidString)")
        try "#!/bin/sh\n\(script)".write(to: program, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        let (lines, code) = (lines, code)
        return try EngineProcess(program: program, arguments: arguments,
                                 line: { line in lines.with { $0.append(String(decoding: line, as: UTF8.self)) } },
                                 ended: { code.value = $0 })
    }

    private func waitForEnd() { for _ in 0..<1000 { if code.value != nil { break }; Thread.sleep(forTimeInterval: 0.005) } }

    @Test func stopIsTheEndOfItsInput() throws {
        let engine = try start("echo \"$*\"; cat; echo 'set back'; printf 'no end of line'; exit 3", ["run", "--events"])
        for _ in 0..<1000 { if !lines.value.isEmpty { break }; Thread.sleep(forTimeInterval: 0.005) }
        #expect(lines.value == ["run --events"] && code.value == nil)
        engine.stop()
        waitForEnd()
        #expect(lines.value == ["run --events", "set back", "no end of line"] && code.value == 3)
    }

    @Test func aProgramItLeftBehindHoldsNobodyUp() throws {
        let engine = try start("sleep 20 & echo one")
        waitForEnd()
        #expect(lines.value == ["one"] && code.value == 0)
        withExtendedLifetime(engine) {}
    }

    @Test func missing() {
        #expect(throws: EngineFailure.self) {
            try EngineProcess(program: URL(fileURLWithPath: "/no/such"), arguments: [], line: { _ in }, ended: { _ in })
        }
    }
}
#endif
