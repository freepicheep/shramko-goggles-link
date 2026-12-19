// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesStream

/// What a run tells the window that started it: one JSON object a line, in the words of mac-app/backend/gl_events.py.
public enum EventLine: Equatable, Sendable {
    private static let version = 1

    case event(SessionEvent)
    case problem(SessionProblem)
    /// The last line of a run.
    case exit(Int32)

    /// A text of several lines becomes several events.
    public var lines: [Data] {
        switch self {
        case .event(.log(let text)): Self.log(text, level: "info")
        case .event(.warning(let text)): Self.log(text, level: "warn")
        case .event(let event): Self.json(event).map { [$0] } ?? []
        case .problem(let problem): [Self.json("error", ["code": problem.code.rawValue, "text": problem.text])].compactMap { $0 }
        case .exit(let code): [Self.json("exit", ["code": code])].compactMap { $0 }
        }
    }

    private static func log(_ text: String, level: String) -> [Data] {
        text.split(separator: "\n", omittingEmptySubsequences: false).compactMap { json("log", ["level": level, "text": String($0)]) }
    }

    private static func json(_ event: SessionEvent) -> Data? {
        switch event {
        case .state(let state): json("state", ["state": state.rawValue])
        case .log, .warning: nil        // above
        case .device(let device) where !device.isConnected: json("device", ["connected": false])
        case .device(let device):
            json("device", ["model": device.model, "firmware": device.firmware, "device_id": device.deviceID,
                            "service_mode": device.isInServiceMode])
        case .numbers(let numbers):
            json("stats", ["text": numbers.line, "send_fps": numbers.sendFPS, "shown_fps": numbers.shownFPS,
                           "lat_p50_ms": numbers.latencyP50, "lat_p95_ms": numbers.latencyP95])
        case .picture(let capture, let encoder, let fps, let shown):
            json("picture", ["capture": capture, "encoder": encoder, "fps": fps, "shown": shown])
        }
    }

    private static func json(_ event: String, _ fields: [String: (any Sendable)?]) -> Data? {
        var record: [String: Any] = fields.compactMapValues { $0 }
        (record["v"], record["event"]) = (version, event)
        return try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: - Reading

    /// nil for a line that is no event, say what adb wrote: for the log, never to act on.
    public init?(_ line: some Sequence<UInt8>) {
        guard let record = try? JSONDecoder().decode(Record.self, from: Data(line)) else { return nil }
        self = record.line
    }

    private struct Record: Decodable {
        private enum Key: String, CodingKey {
            case v, event, state, level, text, code, connected, model, firmware, capture, encoder, fps, shown
            case deviceID = "device_id", isInServiceMode = "service_mode", sendFPS = "send_fps", shownFPS = "shown_fps"
            case latencyP50 = "lat_p50_ms", latencyP95 = "lat_p95_ms"
        }

        let line: EventLine

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            func value<T: Decodable>(_ key: Key) throws -> T { try values.decode(T.self, forKey: key) }
            func optional<T: Decodable>(_ key: Key) throws -> T? { try values.decodeIfPresent(T.self, forKey: key) }
            func unknown(_ key: Key) -> DecodingError { .dataCorruptedError(forKey: key, in: values, debugDescription: "unknown") }

            guard try value(.v) == EventLine.version else { throw unknown(.v) }
            switch try value(.event) as String {
            case "state":
                guard let state = SessionState(rawValue: try value(.state)) else { throw unknown(.state) }
                line = .event(.state(state))
            case "log":
                let text: String = try value(.text)
                line = .event(try optional(.level) == "warn" ? .warning(text) : .log(text))
            case "device":
                line = .event(.device(ConnectedDevice(
                    isConnected: try optional(.connected) ?? true, isInServiceMode: try optional(.isInServiceMode),
                    model: try optional(.model), firmware: try optional(.firmware), deviceID: try optional(.deviceID))))
            case "stats":
                line = .event(.numbers(StreamNumbers(
                    sendFPS: try value(.sendFPS), shownFPS: try value(.shownFPS), latencyP50: try value(.latencyP50),
                    latencyP95: try value(.latencyP95), line: try optional(.text) ?? "")))
            case "picture":
                line = .event(.picture(capture: try value(.capture), encoder: try value(.encoder), fps: try value(.fps),
                                       shown: try optional(.shown) ?? 0))
            case "error":
                line = .problem(SessionProblem(SessionProblem.Code(rawValue: try value(.code)) ?? .internal, try value(.text)))
            case "exit": line = .exit(try value(.code))
            default: throw unknown(.event)
            }
        }
    }
}
