// CLI execution of `goggles-link analog <action>` and the PC-screen gate text.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesAnalog
import GogglesDeploy
import GogglesSession
import GogglesUSB

enum AnalogCommand {
    static func gateMessage(for reason: KeepGateReason) -> String {
        switch reason {
        case .analogBusy:
            "Analog FPV is currently using the goggles. Wait for it to finish, then try again."
        case .keep:
            "Analog FPV is installed on these goggles. Turn off Analog at power-on or remove it first, then power-cycle the goggles."
        case .afterTry:
            "An Analog FPV Try session is still active. Stop it or switch the goggles off and on first."
        case .powerCycle:
            "Switch the goggles off and on after the Analog FPV change before showing the PC screen."
        }
    }

    static func run<Bus: USBBus & Sendable>(
        action: Request.AnalogAction,
        acceptRisk: Bool,
        places: Places,
        bus: Bus,
        reporter: Reporter
    ) throws {
        let base = PanelFacts.defaultBase(environment: places.environment)
        if action == .status {
            let gate = PanelFacts.standalonePCScreenGate(base: base)
            if let gate {
                reporter.say("Analog FPV gate: \(gate.rawValue)")
                reporter.say(gateMessage(for: gate))
            } else {
                reporter.say("Analog FPV gate: clear (PC screen is allowed).")
            }
            return
        }

        if action.requiresRiskConsent && !acceptRisk {
            throw Request.Problem(
                text: "analog \(action.rawValue) modifies DJI Goggles 3 (alpha). Re-run with --accept-risk to confirm."
            )
        }

        let adbPath: URL
        if let first = places.adb.first {
            let candidate = URL(fileURLWithPath: first)
            adbPath = candidate
        } else {
            throw SessionProblem(
                .adbMissing,
                "adb was not found. Put adb.exe from Android's platform-tools on PATH, or its full path in SHRAMKO_ADB."
            )
        }

        let controller = AnalogRuntime.makeController(
            bus: bus,
            adbPath: adbPath,
            builtinChannel: places.builtinAnalogChannel,
            baseDirectory: base,
            emit: { snap in
                if let step = snap.step {
                    reporter.log("Analog FPV: \(snap.state.rawValue) (\(step))")
                }
            }
        )

        let answer: AnalogAnswer = switch action {
        case .status:
            controller.open()
        case .check:
            controller.check()
        case .install:
            controller.install(consent: true)
        case .try:
            controller.start(consent: true)
        case .stop:
            controller.stop()
        case .update:
            controller.update(consent: true)
        case .remove:
            controller.remove()
        case .bootOn:
            controller.boot(on: true, consent: true)
        case .bootOff:
            controller.boot(on: false, consent: false)
        case .usbOff:
            controller.usbOff()
        case .cleanUp:
            controller.cleanUp()
        case .retryRestore:
            controller.retryRestore()
        }

        if let snap = answer.snapshot {
            reporter.say("State: \(snap.state.rawValue)")
            reporter.say("Row: \(snap.row.row)")
            if let news = snap.news {
                let source = news.source?.rawValue ?? "signed"
                reporter.say("Signed release: \(news.version) (\(source))")
            }
            if let read = snap.read, let deviceState = read.state {
                reporter.say("Goggles: \(deviceState.rawValue)")
            }
            if let code = snap.lastCode {
                reporter.say("Detail: \(code)")
            }
        }
        if !answer.ok {
            let reason = answer.code ?? "failed"
            throw SessionProblem(.deployFailed, "Analog FPV \(action.rawValue) did not complete (\(reason)).")
        }
    }
}
