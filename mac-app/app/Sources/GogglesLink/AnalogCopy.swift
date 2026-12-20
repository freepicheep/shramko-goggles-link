import GogglesAnalog
import SwiftUI

/// Localized titles, descriptions and action labels for the Analog FPV panel rows.
enum AnalogCopy {
    struct RowText {
        let title: LocalizedStringKey
        let detail: LocalizedStringKey
        let tint: Color?
    }

    static func rowText(for row: String) -> RowText {
        switch row {
        case "none":
            RowText(title: "No goggles on USB",
                    detail: "Connect your DJI Goggles 3 over USB and switch them on, then press Check my goggles.",
                    tint: nil)
        case "two":
            RowText(title: "Two Goggles 3 connected",
                    detail: "Disconnect one pair so only a single DJI Goggles 3 is on USB.",
                    tint: .orange)
        case "goggles3", "goggles3_asks":
            RowText(title: "DJI Goggles 3 detected",
                    detail: "Check your goggles to read their firmware and see what Analog FPV can do on them.",
                    tint: nil)
        case "ready", "ready_older":
            RowText(title: "Ready for Analog FPV",
                    detail: "Your goggles' firmware is supported. Choose Permanent (in the goggles' menu) or Temporary (until power-off).",
                    tint: .green)
        case "running", "running_older":
            RowText(title: "Analog FPV is running",
                    detail: "Temporary mode is active until you stop it or switch the goggles off.",
                    tint: .green)
        case "running_outside":
            RowText(title: "Analog FPV started outside this app",
                    detail: "A Temporary session is running from another tool. Switch the goggles off to end it, then check again.",
                    tint: .orange)
        case "installed":
            RowText(title: "Analog FPV is installed",
                    detail: "Permanent mode is on your goggles. You can toggle start at power-on or remove it here.",
                    tint: .green)
        case "update":
            RowText(title: "Update available",
                    detail: "A newer signed Analog FPV version is available for your goggles' firmware.",
                    tint: Theme.accent)
        case "guard":
            RowText(title: "tinkerglass USB mode is active",
                    detail: "Turn off tinkerglass USB mode so PC screen and Analog FPV can share these goggles safely.",
                    tint: .orange)
        case "pc_screen":
            RowText(title: "PC screen is running",
                    detail: "Stop the PC screen stream first so Analog FPV can talk to the goggles.",
                    tint: .orange)
        case "dji_assistant":
            RowText(title: "DJI Assistant 2 is open",
                    detail: "Quit DJI Assistant 2 first (let any firmware update finish), then check again.",
                    tint: .orange)
        case "lock_held", "run_live":
            RowText(title: "An analog step is already running",
                    detail: "Wait for the current step to finish before starting another one.",
                    tint: .orange)
        case "not_restored":
            RowText(title: "Restore did not finish",
                    detail: "Try the restore again, or switch the goggles off and on and check again.",
                    tint: .orange)
        case "not_restored_other":
            RowText(title: "Previous restore was on other goggles",
                    detail: "Check these goggles to see their own state.",
                    tint: .orange)
        case "unfinished":
            RowText(title: "Previous step did not finish",
                    detail: "Remove the incomplete install to return the goggles to stock.",
                    tint: .orange)
        case "removed":
            RowText(title: "Analog FPV removed",
                    detail: "Switch the goggles off and on so everything in memory resets to stock.",
                    tint: nil)
        case "leftovers":
            RowText(title: "Leftover files found",
                    detail: "Clean up leftover Analog FPV files before starting again.",
                    tint: .orange)
        case "foreign":
            RowText(title: "Another tinkerglass setup is installed",
                    detail: "This app leaves other tinkerglass setups untouched. Manage or remove it in tinkerglass' web app.",
                    tint: .orange)
        case "firmware_changed":
            RowText(title: "Goggles firmware changed",
                    detail: "Remove the older Analog FPV install before using it on the new firmware.",
                    tint: .orange)
        case "installed_withdrawn":
            RowText(title: "Installed version was withdrawn",
                    detail: "Remove this version from the goggles before installing a replacement.",
                    tint: .orange)
        case "older_ours":
            RowText(title: "Earlier Analog FPV version found",
                    detail: "Remove the earlier version first before installing or trying the current one.",
                    tint: .orange)
        case "fw_unknown", "nothing_startable", "older_not_startable":
            RowText(title: "No startable analog package for this firmware",
                    detail: "The signed channel has no runnable package for your goggles' firmware build yet.",
                    tint: nil)
        case "internet_once":
            RowText(title: "Signed list needed once",
                    detail: "Connect to the internet once to fetch the signed Analog FPV channel list, then retry.",
                    tint: .orange)
        case "contract_newer":
            RowText(title: "Newer Goggles Link required",
                    detail: "The signed Analog FPV channel uses a newer format. Update Shramko Goggles Link.",
                    tint: .orange)
        case "adb_other":
            RowText(title: "Another ADB device is connected",
                    detail: "Disconnect phones or other Android devices so only your Goggles 3 are listed by ADB.",
                    tint: .orange)
        case "other_goggles", "model_unread", "other_dji", "no_goggles3", "chosen_not_g3", "chosen_gone":
            RowText(title: "No DJI Goggles 3 ready",
                    detail: "Only DJI Goggles 3 is supported for Analog FPV here. Nothing was changed on other devices.",
                    tint: nil)
        default:
            RowText(title: "Could not read the goggles",
                    detail: "Make sure the goggles are switched on and connected directly, then check again.",
                    tint: .orange)
        }
    }

    static func actionTitle(for action: String, bootIsOn: Bool) -> LocalizedStringKey {
        switch action {
        case "check": "Check my goggles"
        case "install": "Install (Permanent)"
        case "start": "Try until power-off"
        case "stop": "Stop analog"
        case "update": "Update"
        case "remove": "Remove analog"
        case "boot_switch": bootIsOn ? "Turn off start at power-on" : "Turn on start at power-on"
        case "usb_off": "Turn off tinkerglass USB"
        case "clean_up": "Clean up"
        case "retry_restore": "Try restore again"
        case "retry": "Retry"
        case "stop_pc_screen": "Stop PC screen"
        case "tell_firmware": "Check supported firmware"
        case "ask_analog": "View Analog project"
        case "update_program": "Open release page"
        case "report": "Open GitHub issues"
        default: "Check my goggles"
        }
    }

    static func stateLabel(for state: AnalogPanelState) -> LocalizedStringKey? {
        switch state {
        case .checking: "Checking goggles…"
        case .downloading: "Downloading signed package…"
        case .verifying: "Verifying package checksums…"
        case .starting: "Starting Analog FPV…"
        case .writing: "Writing to goggles (do not unplug)…"
        case .stopping: "Stopping Analog FPV…"
        case .powerCycle: "Switch the goggles off and back on to finish the update…"
        default: nil
        }
    }

    static func consentTitle(for action: String) -> LocalizedStringKey {
        switch action {
        case "install": "Install Analog FPV permanently?"
        case "update": "Update Analog FPV?"
        case "boot_on": "Enable Analog FPV at power-on?"
        default: "Start Analog FPV (Temporary)?"
        }
    }
}
