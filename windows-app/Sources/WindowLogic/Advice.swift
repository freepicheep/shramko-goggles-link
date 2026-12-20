// What the window says about each step and problem. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesSession

public struct Advice: Equatable, Sendable {
    public let title: String
    public let text: String?

    init(_ title: String, _ text: String? = nil) { (self.title, self.text) = (title, text) }

    public init(for run: RunState) {
        self = switch run.phase {
        case .idle: Self.idle
        case .running(let state): Self.step(state)
        case .finished where run.kind == .uninstall:
            Advice("The receiver is off the goggles", "Switch the goggles off and on to leave service mode.")
        case .finished:
            Advice("Stopped", "The goggles are back on their own screen. Service mode stays on until you switch them off.")
        case .failed(let problem): Self.problem(problem.code)
        }
    }

    private static let idle = Advice("Ready", "Connect DJI Goggles 3 to this PC by USB, switch them on, then press Connect.")

    private static func step(_ state: SessionState) -> Advice {
        switch state {
        case .starting: Advice("Starting…")
        case .waitingForUSB:
            Advice("Waiting for the goggles on the USB port…", "Plug in the cable first, then switch the goggles on. If they were "
                   + "already on: switch them off and on again with the cable plugged in.")
        case .usbBusy:
            Advice("Another program is using the goggles", "Close DJI Assistant 2 and everything else that talks to the goggles. "
                   + "This goes on by itself then.")
        case .gogglesSilent:
            Advice("The goggles are connected but do not answer yet", "They may still be starting. If this lasts, they are most "
                   + "likely switched off and only charging: switch them on.")
        case .enablingService: Advice("Switching on the goggles' service mode…")
        case .waitingForADB: Advice("Waiting for the connection to the goggles…")
        case .deploying:
            Advice("Setting up the receiver in the goggles…", "Takes about 20 seconds. Do not press the goggles' buttons meanwhile.")
        case .startingStream: Advice("Starting the picture…")
        case .streaming: Advice("The picture is in the goggles")
        case .stopping:
            Advice("Stopping…", "The goggles go back to their own screen. Wait 5 to 15 seconds and leave the cable in.")
        case .stopped: Advice("Stopping…")
        case .uninstalling: Advice("Removing the receiver from the goggles…", "Leave the cable in.")
        case .done: Advice("The receiver is off the goggles")
        }
    }

    private static func problem(_ code: SessionProblem.Code) -> Advice {
        switch code {
        case .secondCopy:
            Advice("Goggles Link is already running", "Only one program may talk to the goggles. Close the other one, also the "
                   + "released Shramko Goggles Link.")
        case .adbMissing:
            Advice("adb is missing", "Put adb.exe from Android's platform-tools next to this program.")
        case .noDriver:
            Advice("The USB driver was not set up", "The goggles need it once on each PC. Connect again and click Yes when Windows asks.")
        case .assistantOpen:
            Advice("DJI Assistant 2 is open", "Nothing was sent to the goggles. If it is updating firmware, let that finish first: "
                   + "cutting it off can leave the goggles unusable. Then close it and connect again.")
        case .notGoggles3:
            Advice("These are not DJI Goggles 3", "This program only works with DJI Goggles 3. Nothing was changed on the device.")
        case .twoGoggles: Advice("Several goggles are connected", "Connect only one pair.")
        case .serviceModeFailed:
            Advice("Service mode was not reached", "Switch the goggles off and on with the cable plugged in, then connect again.")
        case .adbNeverOnline:
            Advice("No connection to the goggles", "They changed their mode but do not answer. Plug the cable straight into the PC, "
                   + "switch the goggles off and on, and connect again.")
        case .deploySafetyStop:
            Advice("Stopped for safety", "A check on the goggles failed, and it is not tried again. Switch the goggles off and on "
                   + "now: that resets them.")
        case .deployFailed:
            Advice("Setting up the goggles failed", "Switch the goggles off and on, then connect again. If it happens again, the log "
                   + "helps us find out why.")
        case .deployRefused:
            Advice("The goggles refused the receiver", "Nothing was installed. Switch the goggles off and on before the next try.")
        case .gogglesLost:
            Advice("The connection to the goggles ended", "Check the cable, switch the goggles on, and connect again.")
        case .pictureStopped:
            Advice("The goggles stopped showing the picture", "They return to their own screen; if they do not, switch them off and "
                   + "on. Then connect again.")
        case .tinkerglass:
            Advice("These goggles run tinkerglass", "Two receivers must not run on the same goggles. Turn off “Start automatically at "
                   + "power-on” in tinkerglass, then switch the goggles off and on.")
        case .usbBusy: Advice("Another program is using the goggles", "Close DJI Assistant 2, or restart the PC, then connect again.")
        case .gogglesSilent:
            Advice("The goggles do not answer", "Most likely they are switched off and only charging. Switch them on and connect again.")
        case .encodeFailed:
            Advice("This PC's screen cannot be captured", "Choose another screen. The picture needs a graphics card that can encode "
                   + "H.264, with a current driver.")
        case .windowClosed: Advice("The window you chose was closed", "Choose another one and connect again.")
        case .uninstallFailed:
            Advice("The receiver was not removed", "Switch the goggles off and on, then try to remove it again.")
        case .badOptions, .filmRefused, .internal:
            Advice("Something went wrong", "The log says more. If the goggles do not show their own screen, switch them off and on.")
        }
    }
}

/// What the user has to know before anything is sent to the goggles.
public enum Terms {
    public static let title = "Before you start"
    public static let intro = "Goggles Link shows this PC's screen in DJI Goggles 3 over USB. For that it changes the goggles:"
    public static let points = [
        "It switches on the manufacturer's service mode (adb with root rights). That stays on until the goggles are switched off.",
        "While the picture runs, a protection of the goggles (SELinux) is relaxed. Stop puts it back.",
        "A small receiver program is copied to /vendor/natartos on the goggles. It stays there, starts only through this program, and "
            + "can be removed again here.",
        "This is unofficial and not supported by DJI. It may affect your warranty. Use it at your own risk: there is no warranty "
            + "(AGPL-3.0).",
        "This Windows version has not been tried with real goggles yet.",
    ]
    public static let end = "When in doubt, switch the goggles off and on again."
}

public enum Project {
    public static let page = URL(string: "https://github.com/AndriiShramko/shramko-goggles-link")!
}
