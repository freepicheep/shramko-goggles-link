// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import GogglesSession
import GogglesWindows
import Observation

/// The window's state and actions. The views read it; everything that changes it goes through here.
@MainActor
@Observable
public final class WindowModel {
    typealias Launch = @Sendable (_ arguments: [String], _ line: @escaping @Sendable ([UInt8]) -> Void,
                                  _ ended: @escaping @Sendable (Int32) -> Void) throws(EngineFailure) -> any Engine

    private enum Message: Sendable { case line([UInt8]), ended(Int32) }

    public private(set) var run = RunState()
    public private(set) var screens: [ScreenInfo]
    public private(set) var windows: [WindowInfo]
    public let analog: AnalogWindowModel
    public let support: SupportWindowModel
    public var settings: Settings {
        didSet {
            if settings != oldValue {
                file.write(settings)
                if settings.languageCode != oldValue.languageCode {
                    support.setLanguage(settings.languageCode)
                }
            }
        }
    }

    private let file: SettingsFile
    private let findScreens: @Sendable () -> [ScreenInfo]
    private let findWindows: @Sendable () -> [WindowInfo]
    private let launch: Launch
    private var engine: (any Engine)?
    private let streamBusyFlag: Locked<Bool>
    /// What came from the run and is not shown yet, in its order.
    private let inbox = Locked<[Message]>([])

    /// Runs the goggles-link next to this program, or the one GL_ENGINE names.
    public convenience init() {
        let environment = ProcessInfo.processInfo.environment
        let here = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        #if os(Windows)
        let name = "goggles-link.exe"
        #else
        let name = "goggles-link"
        #endif
        let program = environment["GL_ENGINE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? here.deletingLastPathComponent().appendingPathComponent(name)
        let busyFlag = Locked(false)
        let places = Places(environment: environment, program: here)
        let file = SettingsFile.standard(environment)
        let initialSettings = file.read()
        let analog = AnalogWindowModel(environment: environment, program: here, sessionBusy: { busyFlag.value })
        let support = SupportWindowModel(places: places, preferredLanguage: initialSettings.languageCode)
        self.init(
            file: file,
            findScreens: ScreenInfo.all,
            findWindows: WindowInfo.all,
            analog: analog,
            support: support,
            busyFlag: busyFlag
        ) { arguments, line, ended throws(EngineFailure) in
            try EngineProcess(program: program, arguments: arguments, line: line, ended: ended)
        }
    }

    init(
        file: SettingsFile,
        findScreens: @escaping @Sendable () -> [ScreenInfo],
        findWindows: @escaping @Sendable () -> [WindowInfo] = { [] },
        analog: AnalogWindowModel = .isolatedForTests(),
        support: SupportWindowModel = .isolatedForTests(),
        busyFlag: Locked<Bool> = Locked(false),
        launch: @escaping Launch
    ) {
        (self.file, self.findScreens, self.findWindows, self.analog, self.support, self.streamBusyFlag, self.launch) =
            (file, findScreens, findWindows, analog, support, busyFlag, launch)
        let loaded = file.read()
        settings = loaded
        support.setLanguage(loaded.languageCode)
        screens = findScreens()
        windows = findWindows()
    }

    // MARK: - What the views ask

    public var hasAcceptedTerms: Bool { settings.acceptedTerms >= Settings.termsVersion }

    /// The one the goggles show: the user's choice while it is there, else the main one.
    public var screen: ScreenInfo? {
        screens.first { $0.id == settings.screen } ?? screens.first(where: \.isMain) ?? screens.first
    }

    /// The program of the last run may still be there for a moment after its last word.
    public var canStart: Bool {
        hasAcceptedTerms && engine == nil && !run.isRunning
            && (settings.mode == .bridge || !analog.blocksPCScreen)
    }

    public func t(_ key: String, fallback: String) -> String {
        support.t(key, fallback: fallback)
    }

    // MARK: - Actions

    public func acceptTerms() { settings.acceptedTerms = Settings.termsVersion }

    public func refreshScreens() {
        let found = findScreens()
        if found != screens { screens = found }
    }

    public func refreshWindows() {
        let found = findWindows()
        if found != windows { windows = found }
    }

    public func startStream() {
        refreshScreens()
        start(.stream, settings.request(on: screen?.id ?? ScreenID()))
    }

    public func uninstall() {
        var request = Request()
        request.command = .uninstall
        start(.uninstall, request)
    }

    public func stop() {
        guard run.canStop else { return }
        run.askToStop()
        engine?.stop()
    }

    public func buildReportPreview() {
        let pc = "Screens: \(screens.map(\.name).joined(separator: "; "))"
        let dev = run.device.map { "\($0.model ?? "unknown") \($0.firmware ?? "")" } ?? "none"
        support.buildReportPreview(runLogLines: run.log, pcSummary: pc, gogglesSummary: dev)
    }

    public func exportReportZip() {
        let pc = "Screens: \(screens.map(\.name).joined(separator: "; "))"
        let dev = run.device.map { "\($0.model ?? "unknown") \($0.firmware ?? "")" } ?? "none"
        support.exportReportZip(runLogLines: run.log, pcSummary: pc, gogglesSummary: dev)
    }

    private func start(_ kind: RunState.Kind, _ request: Request) {
        guard canStart else { return }
        run = .started(kind)
        streamBusyFlag.value = true
        var request = request
        request.sendsEvents = true
        do {
            engine = try launch(request.arguments, { [weak self] in self?.post(.line($0)) }, { [weak self] in self?.post(.ended($0)) })
        } catch {
            streamBusyFlag.value = false
            run.take(.problem(SessionProblem(.internal, "goggles-link was not started: \(error.text)")))
            run.end(1)
        }
    }

    private nonisolated func post(_ message: Message) {
        let isFirst = inbox.with { inbox in
            inbox.append(message)
            return inbox.count == 1
        }
        if isFirst { Task { @MainActor in readInbox() } }
    }

    private func readInbox() {
        var new = run
        for message in inbox.with({ inbox in defer { inbox = [] }; return inbox }) {
            switch message {
            case .line(let line):
                if let event = EventLine(line) {
                    new.take(event)
                } else {
                    new.add(String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
                }
            case .ended(let code):
                new.end(code)
                engine = nil
                streamBusyFlag.value = false
            }
        }
        if new != run { run = new }
    }
}
