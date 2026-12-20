import AppKit
import Foundation
import GogglesAnalog
import GogglesLinkCore
import GogglesUSB
import Observation

/// Observable MainActor wrapper around `GogglesAnalog.AnalogController` for the Mac SwiftUI panel.
@MainActor
@Observable
final class AnalogModel {
    private(set) var snapshot: AnalogSnapshot?
    private(set) var isWorking = false
    private(set) var lastCode: String?
    /// Action waiting for explicit risk consent before running on the goggles.
    var pendingConsentAction: String?
    var consentChecked = false

    private let makeController: @Sendable (@escaping @Sendable (AnalogSnapshot) -> Void) -> AnalogController?
    private var controller: AnalogController?

    /// Preview / snapshot-test instance: never touches USB, adb or the network.
    static var preview: AnalogModel {
        let model = AnalogModel(makeController: { _ in nil })
        var facts = RowFacts()
        facts.usb = "none"
        facts.channelPresent = true
        model.snapshot = AnalogSnapshot(
            state: .idle, stillWorking: false, step: nil, lastCode: nil, last: nil,
            row: RowChoice.chooseRow(facts), news: nil, read: nil, goggles: nil
        )
        return model
    }

    init(
        adbPath: @escaping @Sendable () -> URL?,
        builtinChannel: URL?,
        sessionBusy: @escaping @Sendable () -> Bool
    ) {
        self.makeController = { emit in
            guard let adb = adbPath() else { return nil }
            return AnalogRuntime.makeController(
                bus: MacUSB(),
                adbPath: adb,
                builtinChannel: builtinChannel,
                sessionBusy: sessionBusy,
                openURL: { urlString in
                    guard let url = URL(string: urlString) else { return false }
                    return NSWorkspace.shared.open(url)
                },
                emit: emit
            )
        }
    }

    init(makeController: @escaping @Sendable (@escaping @Sendable (AnalogSnapshot) -> Void) -> AnalogController?) {
        self.makeController = makeController
    }

    /// True while the panel holds the goggles or a persisted Analog FPV fact blocks starting the PC screen.
    var pcScreenGate: KeepGateReason? {
        if let controller {
            return controller.pcScreenGate()
        }
        return PanelFacts.standalonePCScreenGate()
    }

    var isBusy: Bool {
        isWorking || (snapshot?.state.isBusy ?? false)
    }

    var canCancel: Bool {
        guard let st = snapshot?.state else { return false }
        return st == .downloading || st == .verifying || st == .powerCycle
    }

    var bootIsOnAtPowerOn: Bool {
        snapshot?.read?.state == .onAtPowerOn
    }

    private func ensureController() -> AnalogController? {
        if let controller { return controller }
        let created = makeController { [weak self] snap in
            Task { @MainActor [weak self] in
                self?.snapshot = snap
            }
        }
        controller = created
        return created
    }

    func open() {
        runInBackground { controller in
            controller.open()
        }
    }

    func check() {
        runInBackground { controller in
            controller.check()
        }
    }

    func perform(_ action: String, onStopPCScreen: () -> Void = {}) {
        switch action {
        case "check", "retry":
            check()
        case "stop_pc_screen":
            onStopPCScreen()
        case "install", "start", "update":
            consentChecked = false
            pendingConsentAction = action
        case "boot_switch":
            if bootIsOnAtPowerOn {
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
        case "tell_firmware", "ask_analog":
            openLink(ProjectLink.analogTasks.url)
        case "update_program":
            openLink(ProjectLink.analogProject.url)
        case "report":
            openLink(ProjectLink.analogTasks.url)
        default:
            break
        }
    }

    func confirmPendingAction() {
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

    func dismissConsent() {
        pendingConsentAction = nil
        consentChecked = false
    }

    func cancel() {
        runInBackground { $0.cancel() }
    }

    func openMore() {
        guard let controller = ensureController() else {
            openLink(ProjectLink.analogProject.url)
            return
        }
        Task.detached {
            _ = controller.more()
        }
    }

    /// Called when the app quits: stops a Try if running and waits for write verbs to finish safely.
    func closeOnQuit(timeout: Double = 5.0) async -> Bool {
        guard let controller else { return true }
        return await Task.detached { controller.closing(timeout: timeout) }.value
    }

    private func openLink(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private func runInBackground(_ work: @escaping @Sendable (AnalogController) -> AnalogAnswer) {
        guard let controller = ensureController() else {
            lastCode = "adb_missing"
            return
        }
        isWorking = true
        lastCode = nil
        Task.detached {
            let answer = work(controller)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isWorking = false
                if let snap = answer.snapshot {
                    self.snapshot = snap
                }
                self.lastCode = answer.ok ? nil : answer.code
            }
        }
    }
}
