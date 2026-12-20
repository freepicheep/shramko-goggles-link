// The command line. Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// A screen, numbered as Windows' graphics system counts: the graphics card and its output.
public struct ScreenID: Hashable, Codable, Sendable {
    public var adapter, output: Int
    public init(adapter: Int = 0, output: Int = 0) { (self.adapter, self.output) = (adapter, output) }
}

/// What the user typed.
public struct Request: Equatable, Sendable {
    public enum Command: String, Sendable {
        case run, bridge, phone, receive, uninstall, detect, screens, windows
        case restoreUSB = "restore-usb"
        case analog
        case n3Report = "n3-report"
        case report
        case updateCheck = "update-check"
        case help
    }

    public enum PictureFraming: String, CaseIterable, Codable, Sendable {
        case fit, fill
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

    /// For the program that starts this one: what happens comes as JSON lines (`EventLine`), and the end of stdin is the stop.
    static let events = "--events"

    public struct Problem: Error, Equatable { public let text: String }

    static let usage = """
        goggles-link run [options]       show this PC's screen in DJI Goggles 3; Ctrl+C stops
        goggles-link bridge [options]    stream to DJI Goggles Integra / Goggles 2 (Virtual Flight)
        goggles-link phone [options]     stream a paired local-network phone into DJI Goggles 3
        goggles-link receive [options]   receive/record DJI Goggles 3 screen on this PC (beta)
        goggles-link detect              say which goggles are connected; changes nothing
        goggles-link uninstall           take the receiver off the goggles
        goggles-link screens             list this PC's screens and their numbers
        goggles-link windows             list visible top-level windows on this PC
        goggles-link restore-usb         give the goggles' USB link back to DJI Assistant 2, when it does not see them
        goggles-link analog <action>     Analog FPV on DJI Goggles 3 (alpha): status, check, install, try, stop,
                                         update, remove, boot-on, boot-off, usb-off, clean-up, retry-restore
        goggles-link n3-report           read-only DJI Goggles N3 readiness report
        goggles-link report [options]    export a sanitized problem report ZIP
        goggles-link update-check        check the update feed once

          --output N             the screen on the graphics card (0)
          --adapter N            the graphics card the screen is on (0)
          --window TITLE         prefer a single window by title (optional)
          --picture fit|fill     framing mode (fit)
          --zoom 0.5...4.0       picture zoom factor (1.0)
          --pan-x 0...100        horizontal pan percentage (50)
          --pan-y 0...100        vertical pan percentage (50)
          --dim-still MINUTES    dim a motionless screen after N minutes, 0 = never (10)
          --fps 50|60|100        pictures a second at most (100 for Goggles 3, 60 for bridge)
          --mbit 1...60          bitrate in Mbit/s (30 for Goggles 3, 16 for bridge)
          --pose-port N          UDP port of opentrack on this PC for the head pose, 0 = none (4242)
          --goggles2-consent     confirm experimental DJI Goggles 2 Virtual Flight risk
          --phone-bind IP        local-network IPv4 address for phone listener (127.0.0.1)
          --phone-port N         TCP port for phone listener (42425)
          --phone-code CODE      shared pairing code for phone stream
          --phone-fps 10...100   expected phone frame rate (30)
          --output-file PATH     destination ZIP file for `report`
          --folder PATH          recording folder for `receive`
          --record               record incoming H.264/MP4 stream during `receive`
          --consent-service-mode confirm Goggles 3 service-mode relay consent for `receive`
          --n3-firmware VER      check N3 firmware against 1.8.1 safety gate (B-063)
          --accept-risk          confirm alpha Analog FPV risk (required for install, try, update, boot-on)
          --no-update-check      disable update check
        """

    public var command = Command.help
    public var screen = ScreenID()
    public var windowTitle: String? = nil
    public var picture: PictureFraming = .fit
    public var zoom: Double = 1.0
    public var panX: Double = 50.0
    public var panY: Double = 50.0
    public var dimStillMinutes: Double = 10.0
    public var fps = 100, megabits = 30.0
    public var posePort: UInt16 = 4242
    public var goggles2Consent = false
    public var phoneBind = "127.0.0.1"
    public var phonePort: UInt16 = 42425
    public var phoneCode = ""
    public var phoneFPS = 30
    public var outputFile: String? = nil
    public var receiveFolder: String? = nil
    public var receiveRecord = false
    public var consentServiceMode = false
    public var n3Firmware: String? = nil
    public var noUpdateCheck = false
    public var sendsEvents = false
    public var analogAction: AnalogAction?
    public var acceptRisk = false

    public init() {}

    /// What `init(_:)` reads as this request.
    public var arguments: [String] {
        var extra: [String] = []
        switch command {
        case .run:
            extra = ["--output", "\(screen.output)", "--adapter", "\(screen.adapter)", "--fps", "\(fps)",
                     "--mbit", "\(megabits)", "--pose-port", "\(posePort)"]
            if let w = windowTitle, !w.isEmpty { extra += ["--window", w] }
            if picture != .fit { extra += ["--picture", picture.rawValue] }
            if zoom != 1.0 { extra += ["--zoom", "\(zoom)"] }
            if panX != 50.0 { extra += ["--pan-x", "\(panX)"] }
            if panY != 50.0 { extra += ["--pan-y", "\(panY)"] }
            if dimStillMinutes != 10.0 { extra += ["--dim-still", "\(dimStillMinutes)"] }
        case .bridge:
            extra = ["--output", "\(screen.output)", "--adapter", "\(screen.adapter)", "--fps", "\(fps)",
                     "--mbit", "\(megabits)"]
            if goggles2Consent { extra.append("--goggles2-consent") }
        case .phone:
            extra = ["--phone-bind", phoneBind, "--phone-port", "\(phonePort)", "--phone-code", phoneCode,
                     "--phone-fps", "\(phoneFPS)", "--pose-port", "\(posePort)"]
        case .analog:
            extra = (analogAction.map { [$0.rawValue] } ?? []) + (acceptRisk ? ["--accept-risk"] : [])
        case .report:
            if let f = outputFile, !f.isEmpty { extra = ["--output-file", f] }
        case .receive:
            if let f = receiveFolder, !f.isEmpty { extra += ["--folder", f] }
            if receiveRecord { extra.append("--record") }
            if consentServiceMode { extra.append("--consent-service-mode") }
        case .updateCheck:
            if noUpdateCheck { extra = ["--no-update-check"] }
        case .uninstall, .detect, .screens, .windows, .restoreUSB, .n3Report, .help:
            break
        }
        return [command.rawValue] + extra + (sendsEvents ? [Self.events] : [])
    }

    public init(_ arguments: [String]) throws(Problem) {
        var rest = arguments[...]
        guard let word = rest.popFirst(), !["--help", "-h", "/?"].contains(word) else { return }
        guard let command = Command(rawValue: word) else { throw Problem(text: "unknown command: \(word)") }
        self.command = command
        if command == .bridge {
            self.fps = 60
            self.megabits = 16.0
        }
        if command == .analog {
            guard let sub = rest.popFirst(), let action = AnalogAction(rawValue: sub) else {
                let choices = AnalogAction.allCases.map(\.rawValue).joined(separator: ", ")
                throw Problem(text: "analog requires an action: \(choices)")
            }
            self.analogAction = action
        }
        while let name = rest.popFirst() {
            if name == Self.events {
                sendsEvents = true
                continue
            }
            if name == "--no-update-check" {
                noUpdateCheck = true
                continue
            }
            if command == .analog {
                if name == "--accept-risk" {
                    acceptRisk = true
                    continue
                }
                throw Problem(text: "unknown option for analog: \(name)")
            }
            if command == .report {
                if name == "--output-file", let path = rest.popFirst(), !path.isEmpty {
                    outputFile = path
                    continue
                }
                throw Problem(text: "unknown option for report: \(name)")
            }
            if command == .n3Report {
                if name == "--n3-firmware", let fw = rest.popFirst(), !fw.isEmpty {
                    n3Firmware = fw
                    continue
                }
                throw Problem(text: "unknown option for n3-report: \(name)")
            }
            if command == .receive {
                if name == "--record" { receiveRecord = true; continue }
                if name == "--consent-service-mode" { consentServiceMode = true; continue }
                if name == "--folder", let path = rest.popFirst(), !path.isEmpty {
                    receiveFolder = path
                    continue
                }
                throw Problem(text: "unknown option for receive: \(name)")
            }
            guard [.run, .bridge, .phone].contains(command) else {
                throw Problem(text: "\(command.rawValue) takes no options")
            }
            func number(_ range: ClosedRange<Double>, whole: Bool = true) throws(Problem) -> Double {
                let text = rest.popFirst() ?? ""
                guard let value = Double(text), range.contains(value), !whole || value == value.rounded() else {
                    throw Problem(text: "\(name) must be \(Int(range.lowerBound))...\(Int(range.upperBound)), got \"\(text)\"")
                }
                return value
            }
            switch name {
            case "--output": screen.output = Int(try number(0...15))
            case "--adapter": screen.adapter = Int(try number(0...15))
            case "--window":
                let title = rest.popFirst() ?? ""
                guard !title.isEmpty else { throw Problem(text: "--window requires a title") }
                windowTitle = title
            case "--picture":
                let val = rest.popFirst() ?? ""
                guard let p = PictureFraming(rawValue: val) else {
                    throw Problem(text: "--picture must be fit or fill, got \"\(val)\"")
                }
                picture = p
            case "--zoom": zoom = try number(0.5...4.0, whole: false)
            case "--pan-x": panX = try number(0...100, whole: false)
            case "--pan-y": panY = try number(0...100, whole: false)
            case "--dim-still": dimStillMinutes = try number(0...120, whole: false)
            case "--mbit": megabits = try number(1...60, whole: false)
            case "--pose-port": posePort = UInt16(try number(0...65535))
            case "--goggles2-consent": goggles2Consent = true
            case "--phone-bind": phoneBind = rest.popFirst() ?? ""
            case "--phone-port": phonePort = UInt16(try number(1...65535))
            case "--phone-code": phoneCode = rest.popFirst() ?? ""
            case "--phone-fps": phoneFPS = Int(try number(10...100))
            case "--fps":
                let text = rest.popFirst() ?? ""
                let allowed = (command == .bridge) ? [60, 100] : [50, 100]
                guard let fps = Int(text), allowed.contains(fps) else {
                    let list = allowed.map(String.init).joined(separator: " or ")
                    throw Problem(text: "--fps must be \(list), got \"\(text)\"")
                }
                self.fps = fps
            default: throw Problem(text: "unknown option: \(name)")
            }
        }
    }
}
