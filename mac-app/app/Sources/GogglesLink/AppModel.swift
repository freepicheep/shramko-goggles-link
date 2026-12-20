import Foundation
import GogglesAnalog
import GogglesLinkCore
import GogglesProtocol
import Observation
import os

/// The app's state and actions. Views read it; everything that changes it goes through here.
@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    private static let settingsKey = "streamSettings.v1"
    private static let termsKey = "acceptedTermsVersion"
    private static let termsVersion = 1
    private static let guideKey = "hasSeenConnectGuide"
    private static let environmentPoll: Duration = .seconds(2)
    private static let logger = Logger(subsystem: "app.goggleslink.mac", category: "session")

    private(set) var snapshot = SessionSnapshot()
    private(set) var toolchain: Toolchain
    private(set) var djiDeviceOnUSB = false
    private(set) var screenRecordingAllowed = false
    private(set) var displays: [DisplayInfo] = []
    private(set) var windows: [WindowInfo] = []
    private(set) var hasAcceptedTerms: Bool
    /// The tutorial on plugging in the goggles: open at the first start and when asked for.
    private(set) var showsConnectGuide: Bool
    private(set) var settings: StreamSettings
    /// Where the chosen window is, while the source is one window.
    private(set) var windowPresence: WindowPresence = .onScreen
    /// The people who built this; nil when the app has no list.
    private(set) var community: Community?
    /// The sheet that is open over the window.
    var sheet: WindowSheet?
    /// Native Swift Analog FPV panel controller.
    let analog: AnalogModel
    /// Native Swift Goggles -> Mac live receiver (1.8.1 beta).
    let receiver = ReceiveModel()
    /// Consent card shown once per app session before starting Goggles -> Mac.
    private var receiveConsent = ReceiveConsent()
    var needsReceiveConsent: Bool { !receiveConsent.isGiven }

    private let defaults: UserDefaults
    private let locator: ToolLocator
    private let streamRunningFlag: Locked<Bool>
    private let adbPathBox: Locked<String?>
    private var backend: BackendProcess?
    private var poller: Task<Void, Never>?
    private var hasAskedForScreenRecording = false
    /// Held while a stream runs: macOS must not slow the app down because its window is not in front.
    private var streamActivity: (any NSObjectProtocol)?
    private static let runsAsApp = Bundle.main.bundlePath.hasSuffix(".app")

    init(defaults: UserDefaults = .standard, community: Community? = nil) {
        self.defaults = defaults
        let resources = Self.resourcesRoot()
        let execDir = Bundle.main.executableURL?.deletingLastPathComponent().path
        self.locator = ToolLocator(resources: resources, executableDirectory: execDir)
        let initialToolchain = locator.locate()
        self.toolchain = initialToolchain
        self.hasAcceptedTerms = defaults.integer(forKey: Self.termsKey) >= Self.termsVersion
        self.showsConnectGuide = !defaults.bool(forKey: Self.guideKey)
        self.settings = Self.loadSettings(from: defaults)
        self.community = community ?? Self.bundledCommunity()
        let runningFlag = Locked(false)
        self.streamRunningFlag = runningFlag
        let adbPathBox = Locked<String?>(initialToolchain.paths[.adb])
        self.adbPathBox = adbPathBox
        self.analog = AnalogModel(
            adbPath: { adbPathBox.value.map(URL.init(fileURLWithPath:)) },
            builtinChannel: Self.bundledAnalogChannel(),
            sessionBusy: { runningFlag.value }
        )
        refreshEnvironment()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.environmentPoll)
                self?.refreshEnvironment()
            }
        }
    }

    // MARK: - What the views ask

    /// No helper is there. Its `exit` event comes a moment before its process ends: a start in between would lose
    /// the new helper when the old one's end arrives, and Stop would do nothing.
    private var isIdle: Bool { !snapshot.isRunning && backend == nil }

    var isSending: Bool { !isIdle }

    var canStartReceiving: Bool {
        hasAcceptedTerms && toolchain.engine != nil && isIdle && !receiver.isRunning && !analog.isBusy
    }

    var canStart: Bool {
        hasAcceptedTerms && toolchain.isComplete && isIdle && !receiver.isRunning
            && analog.pcScreenGate == nil
            && (!settings.needsScreenRecording || screenRecordingAllowed)
            && (!settings.followsHead || canFollowHead)
            && (settings.source != .film || hasFilm)
            && (settings.source != .window || chosenWindow != nil)
    }

    var needsScreenRecordingPermission: Bool {
        settings.needsScreenRecording && !screenRecordingAllowed
    }

    /// The window the settings name, while it is open.
    var chosenWindow: WindowInfo? {
        windows.first { $0.id == settings.windowID }
    }

    /// The chosen window is open, but minimised or hidden: the goggles would see black.
    var isChosenWindowAway: Bool {
        settings.source == .window && windowPresence == .away
    }

    var peopleTitle: String {
        guard let count = community?.people.count, count > 0 else {
            return String(localized: "The people who built this")
        }
        return String(localized: "\(count) people built this")
    }

    /// Windows can only be shown by the app's own capture helper.
    var canShowWindows: Bool { Self.captureHelper != nil }

    /// Films, websites and a screen fixed in space are drawn by the engine only.
    var canFollowHead: Bool { toolchain.engine != nil }

    /// The chosen film is still where it was.
    var hasFilm: Bool { !settings.film.isEmpty && FileManager.default.fileExists(atPath: settings.film) }

    // MARK: - Actions

    func acceptTerms() {
        defaults.set(Self.termsVersion, forKey: Self.termsKey)
        hasAcceptedTerms = true
    }

    func openConnectGuide() {
        showsConnectGuide = true
    }

    func closeConnectGuide() {
        defaults.set(true, forKey: Self.guideKey)
        showsConnectGuide = false
    }

    /// Opens a sheet, unless the first-start notes or the tutorial are in front.
    func open(_ sheet: WindowSheet) {
        guard hasAcceptedTerms, !showsConnectGuide else { return }
        self.sheet = sheet
        if sheet == .people { refreshCommunity() }
        if sheet == .analog { analog.open() }
    }

    /// The Mac sees the goggles on USB (or is already talking to them).
    var isGogglesConnected: Bool {
        djiDeviceOnUSB || snapshot.device != nil || snapshot.isStreaming
    }

    func update(_ newSettings: StreamSettings) {
        guard newSettings != settings else { return }
        settings = newSettings
        refreshWindowPresence()
        do {
            defaults.set(try JSONEncoder().encode(newSettings), forKey: Self.settingsKey)
        } catch {
            Self.logger.error("settings not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    func startStream() {
        guard canStart else { return }
        launch(kind: .stream, arguments: settings.backendArguments(captureHelper: Self.captureHelper))
    }

    func confirmReceiving() {
        receiveConsent.give()
        startReceiving()
    }

    func startReceiving() {
        guard canStartReceiving,
              let args = receiveConsent.arguments(folder: ReceiveModel.folder),
              let command = toolchain.receiveCommand(
                  arguments: args,
                  baseEnvironment: ProcessInfo.processInfo.environment
              ) else { return }
        receiver.start(command: command)
    }

    func uninstallReceiver() {
        guard hasAcceptedTerms, toolchain.isComplete, isIdle else { return }
        launch(kind: .uninstall, arguments: ["uninstall"])
    }

    func stop() {
        backend?.requestStop()
    }

    func send(_ request: HeadRequest) {
        backend?.send(request.line)
    }

    func requestScreenRecording() {
        SystemProbes.requestScreenRecording()
        refreshEnvironment()
    }

    /// Brings up macOS's own permission dialog by itself, once per launch, as soon as the notes are
    /// accepted. macOS shows that dialog only the first time; after that the card in the window
    /// leads to System Settings. Only in the real app: a test run must not open system dialogs.
    func askForScreenRecordingIfNeeded() {
        guard hasAcceptedTerms, needsScreenRecordingPermission, !hasAskedForScreenRecording,
              Self.runsAsApp else { return }
        hasAskedForScreenRecording = true
        requestScreenRecording()
    }

    func refreshEnvironment() {
        let found = locator.locate()
        if found != toolchain {
            toolchain = found
            adbPathBox.value = found.paths[.adb]
        }
        let usb = SystemProbes.djiDeviceOnUSB()
        if usb != djiDeviceOnUSB { djiDeviceOnUSB = usb }
        let allowed = SystemProbes.screenRecordingAllowed()
        if allowed != screenRecordingAllowed { screenRecordingAllowed = allowed }
        let current = SystemProbes.displays()
        if current != displays { displays = current }
        let open = Self.captureHelper == nil ? [] : SystemProbes.windows()
        if open != windows { windows = open }
        refreshWindowPresence()
    }

    private func refreshWindowPresence() {
        let presence = settings.source == .window
            ? SystemProbes.presence(ofWindow: settings.windowID) : .onScreen
        if presence != windowPresence { windowPresence = presence }
    }

    /// The published list of people, when it is newer than the one in the app. Not in a test run.
    private func refreshCommunity() {
        guard Self.runsAsApp else { return }
        Task { [weak self] in
            guard let published = await CommunityFeed.load(), let self else { return }
            let newest = self.community?.orNewer(published) ?? published
            if newest != self.community { self.community = newest }
        }
    }

    // MARK: - Backend

    private func launch(kind: SessionKind, arguments: [String]) {
        guard let command = toolchain.command(backendArguments: ["--watch-parent"] + arguments,
                                              baseEnvironment: ProcessInfo.processInfo.environment)
        else { return }
        snapshot = SessionSnapshot.started(kind)
        let process = BackendProcess(
            command: command,
            onEvent: { [weak self] event in self?.receive(event) },
            onEnd: { [weak self] code in self?.backendEnded(exitCode: code) })
        do {
            try process.start()
            backend = process
            streamRunningFlag.value = true
            if kind == .stream {
                streamActivity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical],
                                                                       reason: "Streaming to the goggles")
            }
        } catch {
            Self.logger.error("backend not started: \(String(describing: error), privacy: .public)")
            let text = String(localized: "The helper program could not be started.")
            snapshot = snapshot
                .applying(.error(code: "internal", text: text))
                .ended(exitCode: 1)
        }
    }

    private func receive(_ event: BackendEvent) {
        snapshot = snapshot.applying(event)
    }

    private func backendEnded(exitCode: Int) {
        snapshot = snapshot.ended(exitCode: exitCode)
        backend = nil
        streamRunningFlag.value = false
        if let streamActivity {
            ProcessInfo.processInfo.endActivity(streamActivity)
        }
        streamActivity = nil
    }

    // MARK: - Storage and paths

    private static func loadSettings(from defaults: UserDefaults) -> StreamSettings {
        guard let data = defaults.data(forKey: settingsKey),
              let stored = try? JSONDecoder().decode(StreamSettings.self, from: data)
        else { return StreamSettings() }
        return stored
    }

    /// The list scripts/build_app.sh copies into the app; in a development run, the repository's own.
    private static func bundledCommunity() -> Community? {
        guard let resources = resourcesRoot() else { return nil }
        let folder = URL(fileURLWithPath: resources)
        for path in ["community.json", "../assets/community.json"] {
            if let data = try? Data(contentsOf: folder.appendingPathComponent(path)),
               let community = Community.parse(data) {
                return community
            }
        }
        return nil
    }

    private static func bundledAnalogChannel() -> URL? {
        guard let resources = resourcesRoot() else { return nil }
        let folder = URL(fileURLWithPath: resources)
        for path in ["analog_channel_builtin.json", "../assets/analog_channel_builtin.json"] {
            let candidate = folder.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: candidate.path),
               FileManager.default.fileExists(atPath: candidate.path + ".sig") {
                return candidate
            }
        }
        return nil
    }

    /// The capture helper next to the app's own program (scripts/build_app.sh puts it there), or the engine,
    /// which captures by itself; nil in a development run, where ffmpeg grabs the screen.
    private static let captureHelper: String? = {
        guard runsAsApp, let program = Bundle.main.executableURL else { return nil }
        return ["gl-capture", "gl-engine"]
            .map { program.deletingLastPathComponent().appendingPathComponent($0).path }
            .first(where: FileManager.default.isExecutableFile)
    }()

    /// The app bundle's Resources; in a development run (`swift run`) the project folder named
    /// by GL_DEV_ROOT.
    private static func resourcesRoot() -> String? {
        if runsAsApp {
            return Bundle.main.resourcePath
        }
        return ProcessInfo.processInfo.environment["GL_DEV_ROOT"]
    }
}
