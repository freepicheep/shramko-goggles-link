// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

extension Session.Options {
    /// The SHRAMKO_ options of the Python for one device, the SELinux search, the receiver's timing log and the
    /// temperature limit.
    public init(environment: [String: String], home: URL) {
        func text(_ name: String) -> String? {
            let text = environment[name]?.trimmingCharacters(in: .whitespaces) ?? ""
            return text.isEmpty ? nil : text
        }
        self.init()
        gogglesName = text("SHRAMKO_GOGGLES")
        healthLimit = text("SHRAMKO_HEALTH_STOP_C").flatMap(Double.init)
        receiver.alwaysSearches = environment["SHRAMKO_SELINUX_SCAN"]?.isEmpty == false
        receiver.logsMetrics = environment["SHRAMKO_RX_METRICS"] == "1"
        receiver.analogWasSeen = { AnalogPanel.sawAnalog(home: home) }
    }
}

public enum AnalogPanel {
    /// Whether the Analog FPV panel of this computer ever saw the analog on goggles. A file that cannot be read
    /// counts as yes.
    public static func sawAnalog(home: URL) -> Bool {
        let state = home.appendingPathComponent("ShramkoGogglesLink/analog/panel-state.json")
        let data: Data
        do {
            data = try Data(contentsOf: state)
        } catch CocoaError.fileReadNoSuchFile {
            return false
        } catch {
            return true
        }
        guard let facts = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return true }
        return ["analog_seen", "keep", "try_up", "power_cycle_unknown", "keep_goggles", "power_cycle_goggles"].contains { name in
            switch facts[name] {
            case nil, is NSNull: false
            case let number as NSNumber: number != 0
            case let text as String: !text.isEmpty
            case let list as [Any]: !list.isEmpty
            case let map as [String: Any]: !map.isEmpty
            default: true
            }
        }
    }
}
