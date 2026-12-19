// Temperature, battery and room on /vendor, from one read-only command.
//
// The limits are a conservative assumption, not a measurement: 50 C counts as normal, +10 C warns, +20 C or
// the goggles' own lowest trip point stops, whichever is lower.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

public struct Health: Equatable, Sendable {
    public enum State: String, Sendable { case ok, warn, stop, unknown }

    public let state: State
    public let why: String
    public let celsius: Double?
    public let batteryPercent: Int?
    public let freeVendorKilobytes: Int?

    static let command = "for z in /sys/class/thermal/thermal_zone*; do "
        + "echo \"TZ $z $(cat $z/temp 2>/dev/null) $(cat $z/type 2>/dev/null)\"; "
        + "for t in $z/trip_point_*_temp; do echo \"TRIP $(cat $t 2>/dev/null)\"; done; done; "
        + "for p in /sys/class/power_supply/*; do "
        + "echo \"PS $p $(cat $p/type 2>/dev/null) $(cat $p/capacity 2>/dev/null)\"; done; df -k /vendor"

    private static func celsius(_ raw: String) -> Double? {
        guard var value = Double(raw) else { return nil }
        if abs(value) >= 1000 { value /= 1000 }             // most drivers say millidegrees
        return (-20.0...150.0).contains(value) ? value : nil
    }

    /// A temperature that cannot be read is `unknown`, never `ok`.
    /// - Parameter lowerLimit: lowers the stop limit (SHRAMKO_HEALTH_STOP_C), never raises it.
    init(_ answer: String, lowerLimit: Double? = nil) {
        var temperatures: [Double] = [], trips: [Double] = [], battery: Int?
        for w in answer.lines.map(\.words) {
            switch w.first {
            case "TZ" where w.count >= 3:
                if let value = Self.celsius(w[2]) { temperatures.append(value) }
            case "TRIP" where w.count >= 2:
                if let value = Self.celsius(w[1]), value >= 40 { trips.append(value) }
            case "PS" where w.count >= 4 && w[2].lowercased() == "battery" && battery == nil:
                battery = Int(w[3]).flatMap { (0...100).contains($0) ? $0 : nil }
            default:
                break
            }
        }
        celsius = temperatures.max()
        batteryPercent = battery
        freeVendorKilobytes = VendorMount.freeKilobytes(in: answer)
        guard let celsius else {
            state = .unknown
            why = "no readable temperature in /sys/class/thermal/thermal_zone*/temp"
            return
        }
        let stop = min(70, trips.min() ?? 70, lowerLimit ?? 70), warn = min(60, stop)
        var state: State = celsius >= stop ? .stop : celsius >= warn ? .warn : .ok
        var notes = ["\(decimal(celsius, places: 1)) C (warn \(decimal(warn, places: 0)), stop \(decimal(stop, places: 0)))"]
        switch battery {
        case nil:
            notes.append("battery not readable")        // Goggles 3 run from an external one
        case let level? where level <= 15:
            if level <= 7 { state = .stop } else if state == .ok { state = .warn }
            notes.append("battery \(level) %")
        default:
            break
        }
        self.state = state
        why = notes.joined(separator: ", ")
    }
}

extension GogglesShell {
    public func readHealth(lowerLimit: Double? = nil) throws(Interrupted) -> Health {
        Health(try run(Health.command, timeout: 2), lowerLimit: lowerLimit)
    }
}
