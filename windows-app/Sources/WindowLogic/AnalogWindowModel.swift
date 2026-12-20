// Observable Analog FPV state and actions for the Windows SwiftCrossUI window.
// Wraps GogglesAnalog.AnalogController so the UI target never touches USB, adb, or processes.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesAnalog
import GogglesProtocol
import GogglesUSB
import GogglesWindows
import Observation

/// A button shown in the Analog FPV card of the Windows window.
public struct AnalogButton: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

/// What the Windows window shows and does for Analog FPV on DJI Goggles 3.
@MainActor
@Observable
public final class AnalogWindowModel {
    public static let alphaNotice =
        "Alpha — unofficial and not supported by DJI. Not yet live-verified in this Swift Windows build. When in doubt, switch the goggles off and on."
    public static let consentSummary =
        "I understand this runs unofficial alpha software on DJI Goggles 3 over USB with no warranty."
    public static let projectURL = URL(string: AnalogChannelConstants.repoURL)!
    public static let issuesURL = URL(string: AnalogChannelConstants.repoURL + "/issues")!

    public private(set) var title = "Analog FPV"
    public private(set) var detail = "Connect DJI Goggles 3 by USB and press Check to read their Analog FPV status."
    public private(set) var signedSummary: String?
    public private(set) var errorNote: String?
    public private(set) var isBusy = false
    public private(set) var canCancel = false
    public private(set) var primaryAction: AnalogButton? = AnalogButton(id: "check", title: "Check")
    public private(set) var secondaryActions: [AnalogButton] = []
    public private(set) var pendingConsentAction: String?
    public var consentChecked = false
    /// Set by the UI when an action needs to open an external URL (e.g. GitHub issues/releases).
    public var openExternalURL: ((URL) -> Void)?

    private let baseDirectory: URL?
    private let makeController: @Sendable (@escaping @Sendable (AnalogSnapshot) -> Void) -> AnalogController?
    private var controller: AnalogController?
    private var snapshot: AnalogSnapshot?

    public var pendingConsentTitle: String? {
        guard let pendingConsentAction else { return nil }
        return Self.consentTitle(for: pendingConsentAction)
    }

    /// Non-nil while Analog FPV holds the goggles or a persisted fact blocks showing the PC screen.
    public var pcScreenGate: KeepGateReason? {
        if let controller {
            return controller.pcScreenGate()
        }
        guard let baseDirectory else { return nil }
        return PanelFacts.standalonePCScreenGate(base: baseDirectory)
    }

    public var blocksPCScreen: Bool {
        isBusy || pcScreenGate != nil
    }

    public var pcScreenGateMessage: String? {
        guard let gate = pcScreenGate else { return nil }
        switch gate {
        case .analogBusy:
            return "Analog FPV is currently using the goggles. Wait for it to finish before starting the PC screen."
        case .keep:
            return "Analog FPV is installed on these goggles. Turn off Analog at power-on or remove it first, then power-cycle the goggles."
        case .afterTry:
            return "An Analog FPV Try session is still active. Stop it or switch the goggles off and on first."
        case .powerCycle:
            return "Switch the goggles off and on after the Analog FPV change before showing the PC screen."
        }
    }

    /// Production instance backed by `GogglesAnalog` + platform USB bus.
    public convenience init(
        environment: [String: String],
        program: URL,
        sessionBusy: @escaping @Sendable () -> Bool
    ) {
        let places = Places(environment: environment, program: program)
        let base = PanelFacts.defaultBase(environment: environment)
        let programPath = program.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } ?? "" }
        self.init(baseDirectory: base) { emit in
            guard let adbFirst = places.adb.first else { return nil }
            let adbURL = URL(fileURLWithPath: adbFirst)
            #if os(Windows)
            let bus = WindowsUSB(program: programPath)
            #elseif os(macOS)
            let bus = MacUSB()
            #else
            return nil
            #endif
            return AnalogRuntime.makeController(
                bus: bus,
                adbPath: adbURL,
                builtinChannel: places.builtinAnalogChannel,
                baseDirectory: base,
                sessionBusy: sessionBusy,
                emit: emit
            )
        }
    }

    /// Isolated instance for unit tests that never reads the host's Analog state or USB bus.
    public static func isolatedForTests(
        baseDirectory: URL? = nil,
        makeController: (@Sendable (@escaping @Sendable (AnalogSnapshot) -> Void) -> AnalogController?)? = nil
    ) -> AnalogWindowModel {
        AnalogWindowModel(baseDirectory: baseDirectory, makeController: makeController ?? { _ in nil })
    }

    init(
        baseDirectory: URL?,
        makeController: @escaping @Sendable (@escaping @Sendable (AnalogSnapshot) -> Void) -> AnalogController?
    ) {
        self.baseDirectory = baseDirectory
        self.makeController = makeController
    }

    public func open() {
        runInBackground { $0.open() }
    }

    public func check() {
        runInBackground { $0.check() }
    }

    public func perform(_ actionID: String, onStopPCScreen: () -> Void = {}) {
        switch actionID {
        case "check", "retry":
            check()
        case "stop_pc_screen":
            onStopPCScreen()
        case "install", "start", "update":
            consentChecked = false
            pendingConsentAction = actionID
        case "boot_switch":
            if snapshot?.read?.state == .onAtPowerOn {
                runInBackground { $0.boot(on: false, consent: false) }
            } else {
                consentChecked = false
                pendingConsentAction = "boot_on"
            }
        case "stop":
            runInBackground { $0.stop() }
        case "remove":
            runInBackground { $0.remove() }
        case "usb_off":
            runInBackground { $0.usbOff() }
        case "clean_up":
            runInBackground { $0.cleanUp() }
        case "retry_restore":
            runInBackground { $0.retryRestore() }
        case "tell_firmware", "ask_analog", "report":
            openExternalURL?(Self.issuesURL)
        case "update_program":
            openExternalURL?(Self.projectURL)
        default:
            break
        }
    }

    public func confirmPendingAction() {
        guard consentChecked, let action = pendingConsentAction else { return }
        pendingConsentAction = nil
        consentChecked = false
        switch action {
        case "install":
            runInBackground { $0.install(consent: true) }
        case "start":
            runInBackground { $0.start(consent: true) }
        case "update":
            runInBackground { $0.update(consent: true) }
        case "boot_on":
            runInBackground { $0.boot(on: true, consent: true) }
        default:
            break
        }
    }

    public func dismissConsent() {
        pendingConsentAction = nil
        consentChecked = false
    }

    public func cancel() {
        runInBackground { $0.cancel() }
    }

    public func closeOnQuit(timeout: Double = 5.0) async -> Bool {
        guard let controller else { return true }
        return await Task.detached { controller.closing(timeout: timeout) }.value
    }

    // MARK: - Internals

    private func ensureController() -> AnalogController? {
        if let controller { return controller }
        let created = makeController { [weak self] snap in
            Task { @MainActor [weak self] in
                self?.apply(snap)
            }
        }
        controller = created
        return created
    }

    private func runInBackground(_ work: @escaping @Sendable (AnalogController) -> AnalogAnswer) {
        guard let controller = ensureController() else {
            errorNote = "adb was not found. Put adb.exe from Android's platform-tools next to goggles-link.exe."
            return
        }
        isBusy = true
        errorNote = nil
        Task.detached {
            let answer = work(controller)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let snap = answer.snapshot {
                    self.apply(snap)
                }
                self.isBusy = self.snapshot?.state.isBusy ?? false
                if !answer.ok, let code = answer.code {
                    self.errorNote = Self.codeDetail(code)
                }
            }
        }
    }

    private func apply(_ snap: AnalogSnapshot) {
        snapshot = snap
        isBusy = snap.state.isBusy
        canCancel = snap.state == .downloading || snap.state == .verifying || snap.state == .powerCycle
        let copy = Self.describe(snap)
        title = copy.title
        detail = copy.detail
        let bootOn = snap.read?.state == .onAtPowerOn
        primaryAction = snap.row.primary.map { AnalogButton(id: $0, title: Self.actionLabel($0, bootOn: bootOn)) }
        secondaryActions = snap.row.actions
            .filter { $0 != snap.row.primary }
            .map { AnalogButton(id: $0, title: Self.actionLabel($0, bootOn: bootOn)) }
        if let news = snap.news {
            var parts = ["Signed release \(news.version)"]
            if let headline = news.headline, !headline.isEmpty {
                parts.append(headline)
            }
            signedSummary = parts.joined(separator: " — ")
        } else {
            signedSummary = nil
        }
    }

    // MARK: - Copy tables

    private static func consentTitle(for action: String) -> String {
        switch action {
        case "install": "Confirm Analog FPV installation"
        case "start": "Confirm temporary Analog FPV start"
        case "update": "Confirm Analog FPV update"
        case "boot_on": "Confirm Analog at power-on"
        default: "Confirm Analog FPV action"
        }
    }

    private static func actionLabel(_ id: String, bootOn: Bool) -> String {
        switch id {
        case "check": "Check"
        case "retry": "Try again"
        case "install": "Install"
        case "start": "Try until power off"
        case "stop": "Stop"
        case "update": "Update"
        case "remove": "Remove"
        case "boot_switch": bootOn ? "Turn off at power-on" : "Turn on at power-on"
        case "usb_off": "Switch USB back to stock"
        case "clean_up": "Clean up"
        case "retry_restore": "Retry restore"
        case "stop_pc_screen": "Stop PC screen"
        case "tell_firmware": "Report firmware"
        case "ask_analog": "Ask about Analog FPV"
        case "update_program": "Update Goggles Link"
        case "report": "Report problem"
        default: id
        }
    }

    private static func codeDetail(_ code: String) -> String {
        switch code {
        case "dji_assistant": "Close DJI Assistant 2 before changing Analog FPV on the goggles."
        case "usb_guard": "Switch USB back to stock first."
        case "busy", "cli_busy", "slot_busy": "Another operation is currently using the goggles."
        case "consent": "Please confirm the alpha risk notice first."
        case "cancelled": "Cancelled."
        case "no_adb": "adb could not reach the goggles. Check the cable and try again."
        case "wrong_model": "Analog FPV only supports DJI Goggles 3."
        case "no_goggles": "Connect DJI Goggles 3 over USB and switch them on."
        default: "Did not complete (\(code))."
        }
    }

    private static func describe(_ snap: AnalogSnapshot) -> (title: String, detail: String) {
        if snap.state.isBusy {
            switch snap.state {
            case .checking: return ("Checking goggles…", "Reading USB, signed release list, and goggles state.")
            case .downloading: return ("Downloading Analog FPV…", "Fetching the signed Analog FPV package.")
            case .verifying: return ("Verifying package…", "Checking SHA-256 and package rules before running.")
            case .starting: return ("Starting Analog FPV…", "Starting temporary Analog FPV until power-off.")
            case .writing: return ("Updating goggles…", "Applying the Analog FPV change. Leave the USB cable connected.")
            case .stopping: return ("Stopping Analog FPV…", "Returning the goggles to their own screen.")
            case .powerCycle: return ("Switch the goggles off and on", "Power-cycle the goggles now so the update can continue.")
            default: break
            }
        }
        switch snap.row.row {
        case "pc_screen_on":
            return ("PC screen is active", "Stop the PC screen before checking or changing Analog FPV.")
        case "dji_assistant":
            return ("DJI Assistant 2 is open", "Close DJI Assistant 2 first. Never interrupt a firmware update.")
        case "wrong_model":
            return ("Not DJI Goggles 3", "Analog FPV only supports DJI Goggles 3. Nothing was changed.")
        case "two_goggles":
            return ("Multiple goggles connected", "Connect only one pair of DJI Goggles 3.")
        case "no_goggles":
            return ("No goggles on USB", "Connect DJI Goggles 3 by USB, switch them on, and press Check.")
        case "not_installed_both":
            return ("Ready for Analog FPV", "Install permanently or try temporarily until the goggles power off.")
        case "not_installed_try_only":
            return ("Temporary Try available", "This firmware supports trying Analog FPV until power-off.")
        case "not_installed_untested":
            return ("Untested firmware", "No signed Analog FPV release covers this goggles firmware yet.")
        case "installed_boot_on":
            return ("Analog FPV installed (at power-on)", "Starts automatically when you power on the goggles.")
        case "installed_boot_off":
            return ("Analog FPV installed (manual)", "Installed on the goggles, currently off at power-on.")
        case "installed_update":
            return ("Analog FPV update available", "A newer signed Analog FPV release is available.")
        case "try_running":
            return ("Analog FPV Try is running", "Active until you press Stop or power off the goggles.")
        case "usb_blocked":
            return ("USB held by tinkerglass", "Switch USB back to stock before using the PC screen.")
        case "leftovers":
            return ("Leftover files on goggles", "Clean up leftover Analog FPV files before continuing.")
        case "firmware_changed":
            return ("Goggles firmware changed", "Remove the old Analog FPV install before installing for this firmware.")
        case "other_tinkerglass":
            return ("Another tinkerglass install found", "Remove or turn off the other tinkerglass install first.")
        case "not_restored":
            return ("Previous change did not finish", "Retry restore, or switch the goggles off and on.")
        case "channel_newer":
            return ("Update Goggles Link first", "The signed release list uses a newer format than this build.")
        case "no_channel":
            return ("Release list unavailable", "Could not load the signed Analog FPV release list. Check your internet connection.")
        default:
            return ("Analog FPV", "Connect DJI Goggles 3 by USB and press Check.")
        }
    }
}
