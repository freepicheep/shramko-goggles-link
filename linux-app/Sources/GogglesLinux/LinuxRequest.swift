// Command-line parser for the Linux Swift CLI (`goggles-link`).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public struct LinuxRequest: Equatable, Sendable {
    public enum Command: String, Sendable {
        case run, bridge, phone, receive, detect, uninstall, analog
        case n3Report = "n3-report"
        case report
        case updateCheck = "update-check"
        case help
    }

    public enum CaptureMode: String, Sendable {
        case auto, x11, pipewire, test
    }

    public enum EncoderChoice: String, Sendable {
        case x264, nvenc, vaapi
    }

    public enum AnalogAction: String, CaseIterable, Sendable {
        case status, check, install, `try`, stop, update, remove
        case bootOn = "boot-on"
        case bootOff = "boot-off"
        case usbOff = "usb-off"
        case cleanUp = "clean-up"
        case retryRestore = "retry-restore"

        public var requiresRiskConsent: Bool {
            switch self {
            case .install, .try, .update, .bootOn: true
            case .status, .check, .stop, .remove, .bootOff, .usbOff, .cleanUp, .retryRestore: false
            }
        }
    }

    public struct Problem: Error, Equatable, Sendable {
        public let text: String
        public init(_ text: String) { self.text = text }
    }

    public static let usage = """
    goggles-link run [options]        stream this PC's screen to DJI Goggles 3 (Ctrl+C stops)
    goggles-link bridge [options]     stream to DJI Goggles Integra / Goggles 2 (Virtual Flight)
    goggles-link phone [options]      stream a paired local-network phone into DJI Goggles 3
    goggles-link receive [options]    receive/record DJI Goggles 3 screen on this PC (beta)
    goggles-link detect               identify connected goggles over USB (read-only)
    goggles-link uninstall            remove receiver files from DJI Goggles 3
    goggles-link analog <action>      Analog FPV on DJI Goggles 3 (alpha)
    goggles-link n3-report            read-only DJI Goggles N3 readiness report
    goggles-link report [options]     generate a sanitized problem report ZIP
    goggles-link update-check         check the update feed once

    Stream options:
      --capture auto|x11|pipewire|test   screen capture backend (auto)
      --encoder x264|nvenc|vaapi         H.264 encoder (x264)
      --display :0.0                     X11 display string (defaults to $DISPLAY or :0.0)
      --fps 50|60|100                    frame rate (60 for bridge, 100 for Goggles 3)
      --mbit 1...60                      bitrate in Mbit/s (30 for Goggles 3, 16 for bridge)
      --pose-port N                      opentrack UDP port, 0 = off (4242)
      --goggles2-consent                 confirm experimental DJI Goggles 2 bridge risk
      --phone-bind IP                    local-network IPv4 address for phone listener (127.0.0.1)
      --phone-port N                     TCP port for phone listener (42425)
      --phone-code CODE                  shared pairing code for phone stream
      --phone-fps 10...100               expected phone frame rate (30)
      --accept-risk                      confirm alpha Analog FPV risk
      --folder PATH                      recording folder for `receive`
      --record                           record incoming H.264/MP4 stream during `receive`
      --consent-service-mode             confirm Goggles 3 service-mode relay consent for `receive`
      --n3-firmware VER                  check N3 firmware against 1.8.1 safety gate (B-063)
      --output-file PATH                 destination path for `report` ZIP
      --no-update-check                  disable update check
    """

    public var command: Command = .help
    public var capture: CaptureMode = .auto
    public var encoder: EncoderChoice = .x264
    public var display: String? = nil
    public var fps: Int? = nil
    public var megabits: Double? = nil
    public var posePort: UInt16 = 4242
    public var goggles2Consent = false
    public var phoneBind = "127.0.0.1"
    public var phonePort: UInt16 = 42425
    public var phoneCode = ""
    public var phoneFPS = 30
    public var analogAction: AnalogAction? = nil
    public var acceptRisk = false
    public var receiveFolder: String? = nil
    public var receiveRecord = false
    public var consentServiceMode = false
    public var n3Firmware: String? = nil
    public var outputFile: String? = nil
    public var noUpdateCheck = false

    public var effectiveFPS: Int {
        fps ?? (command == .bridge ? 60 : 100)
    }

    public var effectiveMegabits: Double {
        megabits ?? (command == .bridge ? 16.0 : 30.0)
    }

    public init() {}

    public init(_ arguments: [String]) throws(Problem) {
        var rest = arguments[...]
        guard let word = rest.popFirst(), !["--help", "-h"].contains(word) else { return }
        guard let cmd = Command(rawValue: word) else { throw Problem("unknown command: \(word)") }
        self.command = cmd
        if cmd == .analog {
            guard let sub = rest.popFirst(), let act = AnalogAction(rawValue: sub) else {
                let choices = AnalogAction.allCases.map(\.rawValue).joined(separator: ", ")
                throw Problem("analog requires an action: \(choices)")
            }
            self.analogAction = act
        }

        while let flag = rest.popFirst() {
            switch flag {
            case "--no-update-check":
                noUpdateCheck = true
            case "--accept-risk":
                acceptRisk = true
            case "--record":
                receiveRecord = true
            case "--consent-service-mode":
                consentServiceMode = true
            case "--folder":
                let val = rest.popFirst() ?? ""
                guard !val.isEmpty else { throw Problem("--folder requires a path") }
                receiveFolder = val
            case "--n3-firmware":
                let val = rest.popFirst() ?? ""
                guard !val.isEmpty else { throw Problem("--n3-firmware requires a version") }
                n3Firmware = val
            case "--goggles2-consent":
                goggles2Consent = true
            case "--capture":
                let val = rest.popFirst() ?? ""
                guard let m = CaptureMode(rawValue: val) else {
                    throw Problem("--capture must be auto, x11, pipewire, or test; got \"\(val)\"")
                }
                capture = m
            case "--encoder":
                let val = rest.popFirst() ?? ""
                guard let e = EncoderChoice(rawValue: val) else {
                    throw Problem("--encoder must be x264, nvenc, or vaapi; got \"\(val)\"")
                }
                encoder = e
            case "--display":
                let val = rest.popFirst() ?? ""
                guard !val.isEmpty else { throw Problem("--display requires a value") }
                display = val
            case "--fps":
                let val = rest.popFirst() ?? ""
                guard let n = Int(val), [50, 60, 100].contains(n) else {
                    throw Problem("--fps must be 50, 60, or 100; got \"\(val)\"")
                }
                fps = n
            case "--mbit":
                let val = rest.popFirst() ?? ""
                guard let n = Double(val), (1.0...60.0).contains(n) else {
                    throw Problem("--mbit must be 1...60; got \"\(val)\"")
                }
                megabits = n
            case "--pose-port":
                let val = rest.popFirst() ?? ""
                guard let n = UInt16(val) else { throw Problem("--pose-port must be 0...65535; got \"\(val)\"") }
                posePort = n
            case "--phone-bind":
                phoneBind = rest.popFirst() ?? ""
            case "--phone-port":
                let val = rest.popFirst() ?? ""
                guard let n = UInt16(val), n > 0 else { throw Problem("--phone-port must be 1...65535; got \"\(val)\"") }
                phonePort = n
            case "--phone-code":
                phoneCode = rest.popFirst() ?? ""
            case "--phone-fps":
                let val = rest.popFirst() ?? ""
                guard let n = Int(val), (10...100).contains(n) else {
                    throw Problem("--phone-fps must be 10...100; got \"\(val)\"")
                }
                phoneFPS = n
            case "--output-file":
                let val = rest.popFirst() ?? ""
                guard !val.isEmpty else { throw Problem("--output-file requires a path") }
                outputFile = val
            default:
                throw Problem("unknown option: \(flag)")
            }
        }
    }
}
