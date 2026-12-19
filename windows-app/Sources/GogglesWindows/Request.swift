// Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// What the user typed.
struct Request: Equatable {
    enum Command: String { case run, uninstall, detect, help }

    /// A screen, numbered as Windows' graphics system counts: the graphics card and its output.
    struct Screen: Equatable { var adapter = 0, output = 0 }

    struct Problem: Error, Equatable { let text: String }

    static let usage = """
        goggles-link run [options]     show this PC's screen in DJI Goggles 3; Ctrl+C stops
        goggles-link detect            say which goggles are connected; changes nothing
        goggles-link uninstall         take the receiver off the goggles

          --output N       the screen on the graphics card (0)
          --adapter N      the graphics card the screen is on (0)
          --fps 50|100     pictures a second at most (100)
          --mbit 1...60    bitrate in Mbit/s (30)
          --pose-port N    UDP port of opentrack on this PC for the head pose, 0 = none (4242)
        """

    var command = Command.help
    var screen = Screen()
    var fps = 100, megabits = 30.0
    var posePort: UInt16 = 4242

    init(_ arguments: [String]) throws(Problem) {
        var rest = arguments[...]
        guard let word = rest.popFirst(), !["--help", "-h", "/?"].contains(word) else { return }
        guard let command = Command(rawValue: word) else { throw Problem(text: "unknown command: \(word)") }
        self.command = command
        while let name = rest.popFirst() {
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
