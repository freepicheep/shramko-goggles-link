// The command line. Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// A screen, numbered as Windows' graphics system counts: the graphics card and its output.
public struct ScreenID: Hashable, Codable, Sendable {
    public var adapter, output: Int
    public init(adapter: Int = 0, output: Int = 0) { (self.adapter, self.output) = (adapter, output) }
}

/// What the user typed.
public struct Request: Equatable, Sendable {
    public enum Command: String, Sendable { case run, uninstall, detect, screens, restoreUSB = "restore-usb", analog, help }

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
        goggles-link run [options]     show this PC's screen in DJI Goggles 3; Ctrl+C stops
        goggles-link detect            say which goggles are connected; changes nothing
        goggles-link uninstall         take the receiver off the goggles
        goggles-link screens           list this PC's screens and their numbers
        goggles-link restore-usb       give the goggles' USB link back to DJI Assistant 2, when it does not see them
        goggles-link analog <action>   Analog FPV on DJI Goggles 3 (alpha): status, check, install, try, stop,
                                       update, remove, boot-on, boot-off, usb-off, clean-up, retry-restore

          --output N       the screen on the graphics card (0)
          --adapter N      the graphics card the screen is on (0)
          --fps 50|100     pictures a second at most (100)
          --mbit 1...60    bitrate in Mbit/s (30)
          --pose-port N    UDP port of opentrack on this PC for the head pose, 0 = none (4242)
          --accept-risk    confirm alpha Analog FPV risk (required for install, try, update, boot-on)
        """

    public var command = Command.help
    public var screen = ScreenID()
    public var fps = 100, megabits = 30.0
    public var posePort: UInt16 = 4242
    public var sendsEvents = false
    public var analogAction: AnalogAction?
    public var acceptRisk = false

    public init() {}

    /// What `init(_:)` reads as this request.
    public var arguments: [String] {
        let run = ["--output", "\(screen.output)", "--adapter", "\(screen.adapter)", "--fps", "\(fps)", "--mbit", "\(megabits)",
                   "--pose-port", "\(posePort)"]
        let analog = (analogAction.map { [$0.rawValue] } ?? []) + (acceptRisk ? ["--accept-risk"] : [])
        return [command.rawValue]
            + (command == .run ? run : [])
            + (command == .analog ? analog : [])
            + (sendsEvents ? [Self.events] : [])
    }

    public init(_ arguments: [String]) throws(Problem) {
        var rest = arguments[...]
        guard let word = rest.popFirst(), !["--help", "-h", "/?"].contains(word) else { return }
        guard let command = Command(rawValue: word) else { throw Problem(text: "unknown command: \(word)") }
        self.command = command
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
            if command == .analog {
                if name == "--accept-risk" {
                    acceptRisk = true
                    continue
                }
                throw Problem(text: "unknown option for analog: \(name)")
            }
            guard command == .run else { throw Problem(text: "\(command.rawValue) takes no options") }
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
            case "--mbit": megabits = try number(1...60, whole: false)
            case "--pose-port": posePort = UInt16(try number(0...65535))
            case "--fps":
                let text = rest.popFirst() ?? ""
                guard let fps = Int(text), [50, 100].contains(fps) else {
                    throw Problem(text: "--fps must be 50 or 100, got \"\(text)\"")
                }
                self.fps = fps
            default: throw Problem(text: "unknown option: \(name)")
            }
        }
    }
}
