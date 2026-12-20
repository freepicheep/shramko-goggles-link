import Foundation

/// The units backend/gl_receive.py writes to its stdout: each is a 4-byte big-endian length, then that many bytes
/// of H.264 Annex-B exactly as the goggles sent them. A pipe chunk can end anywhere, so bytes are kept until a
/// unit is whole.
public struct UnitFrames: Equatable, Sendable {
    /// No goggles unit comes near this (at most 127 datagrams); a bigger length means the stream is out of step.
    public static let maxUnitBytes = 8 << 20

    private let pending: Data
    /// A length beyond `maxUnitBytes` came: nothing more is read from this stream.
    public let isBroken: Bool

    public init() {
        self.pending = Data()
        self.isBroken = false
    }

    private init(pending: Data, isBroken: Bool) {
        self.pending = pending
        self.isBroken = isBroken
    }

    /// The whole units in `pending + chunk` and the buffer holding what is left.
    public func appending(_ chunk: Data) -> (units: [Data], buffer: UnitFrames) {
        guard !isBroken else { return ([], self) }
        let all = [UInt8](pending + chunk)
        var units: [Data] = []
        var at = 0
        while all.count - at >= 4 {
            let length = Int(all[at]) << 24 | Int(all[at + 1]) << 16 | Int(all[at + 2]) << 8 | Int(all[at + 3])
            guard length <= Self.maxUnitBytes else {
                return (units, UnitFrames(pending: Data(), isBroken: true))
            }
            guard all.count - at - 4 >= length else { break }
            units.append(Data(all[(at + 4)..<(at + 4 + length)]))
            at += 4 + length
        }
        return (units, UnitFrames(pending: Data(all[at...]), isBroken: false))
    }
}

/// H.264 Annex-B bytes taken apart into NAL units, and put together the way CoreMedia samples hold them.
public enum H264Units {
    public static let sequenceParameterSet: UInt8 = 7
    public static let pictureParameterSet: UInt8 = 8
    public static let accessUnitDelimiter: UInt8 = 9

    /// Each NAL unit in Annex-B bytes, from its header byte on (start codes left out).
    public static func nalUnits(_ data: Data) -> [Data] {
        let bytes = [UInt8](data)
        var starts: [(code: Int, payload: Int)] = []
        var index = 0
        while index + 2 < bytes.count {
            if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 {
                let code = index > 0 && bytes[index - 1] == 0 ? index - 1 : index
                starts.append((code, index + 3))
                index += 3
            } else {
                index += 1
            }
        }
        var units: [Data] = []
        for (number, start) in starts.enumerated() {
            let end = number + 1 < starts.count ? starts[number + 1].code : bytes.count
            if end > start.payload {
                units.append(Data(bytes[start.payload..<end]))
            }
        }
        return units
    }

    public static func type(of nal: Data) -> UInt8 {
        (nal.first ?? 0) & 0x1F
    }

    /// Every NAL unit behind a 4-byte big-endian length: the form a CoreMedia sample holds.
    public static func lengthPrefixed(_ nals: [Data]) -> Data {
        var out = Data()
        for nal in nals {
            var length = UInt32(nal.count).bigEndian
            withUnsafeBytes(of: &length) { out.append(contentsOf: $0) }
            out.append(nal)
        }
        return out
    }
}

/// What the receiving helper is doing (gui/recv/session.py PHASES).
public enum ReceivePhase: String, Sendable, Equatable, CaseIterable {
    case idle, preparing, live, stopping, error
    case waitingLink = "waiting_link"
    case waitingPicture = "waiting_picture"

    public var isRunning: Bool {
        switch self {
        case .preparing, .waitingLink, .waitingPicture, .live, .stopping: true
        case .idle, .error: false
        }
    }
}

/// One `receive` line of the helper: the phase and the numbers it measured.
public struct ReceiveStatus: Equatable, Sendable {
    public var phase: ReceivePhase = .idle
    /// 'live', 'no_adapter', 'waiting_picture', 'picture_stopped', 'saved', 'record_failed', 'busy', 'error', ...
    public var message = ""
    public var detail = ""
    public var width: Int?
    public var height: Int?
    public var fps: Double?
    public var mbps: Double?
    /// Units the goggles never got through whole, and units the app was too slow for.
    public var dropped = 0
    public var pipeDropped = 0
    public var recording = false
    public var recordFile = ""
    public var folder = ""

    public init() {}
}

/// A line the receiving helper wrote to its stderr.
public enum ReceiveLine: Equatable, Sendable {
    case status(ReceiveStatus)
    case log(String)
    case exit(Int)
    /// Anything else (a Python traceback, tool noise): shown as plain text.
    case unparsed(String)

    public static let protocolVersion = 1

    public static func parse(line: String) -> ReceiveLine {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["v"] as? Int) == protocolVersion,
              let kind = object["event"] as? String
        else { return .unparsed(line) }
        switch kind {
        case "receive":
            guard let phase = (object["phase"] as? String).flatMap(ReceivePhase.init(rawValue:)) else {
                return .unparsed(line)
            }
            var status = ReceiveStatus()
            status.phase = phase
            status.message = object["message"] as? String ?? ""
            status.detail = object["detail"] as? String ?? ""
            status.width = object["width"] as? Int
            status.height = object["height"] as? Int
            status.fps = (object["fps"] as? NSNumber)?.doubleValue
            status.mbps = (object["mbps"] as? NSNumber)?.doubleValue
            status.dropped = object["dropped"] as? Int ?? 0
            status.pipeDropped = object["pipe_dropped"] as? Int ?? 0
            status.recording = object["recording"] as? Bool ?? false
            status.recordFile = object["record_file"] as? String ?? ""
            status.folder = object["folder"] as? String ?? ""
            return .status(status)
        case "log":
            return .log(object["text"] as? String ?? "")
        case "exit":
            return .exit(object["code"] as? Int ?? 1)
        default:
            return .unparsed(line)
        }
    }
}

extension Toolchain {
    /// The Goggles -> Mac helper (`gl-engine receive`), with the same environment as the sending helper.
    /// nil while the Swift engine is missing.
    public func receiveCommand(arguments: [String], baseEnvironment: [String: String]) -> BackendCommand? {
        guard engine != nil else { return nil }
        var rest = arguments
        var prefix: [String] = []
        if rest.first == "--watch-parent" {
            prefix = ["--watch-parent"]
            rest.removeFirst()
        }
        return command(backendArguments: prefix + ["receive"] + rest, baseEnvironment: baseEnvironment)
    }
}

/// What the "Goggles to Mac" tab asks before the first Start of an app session. Start puts the goggles into service
/// mode (they stay in it until powered off), switches DJI's tile "Share Liveview to Mobile Device via Wi-Fi" on (Stop
/// switches it back off if the app switched it on) and copies the small program ggl_lvrelay to /data/local/tmp on the
/// goggles (Stop deletes it). backend/gl_receive.py refuses to start without `flag` (its CONSENT_FLAG, same string).
public struct ReceiveConsent: Equatable, Sendable {
    public static let flag = "--consent-service-mode"

    /// The user confirmed in this app session; never kept between launches.
    public private(set) var isGiven = false

    public init() {}

    public mutating func give() {
        isGiven = true
    }

    /// The helper's arguments for one Start, or nil while the user has not confirmed.
    public func arguments(folder: String) -> [String]? {
        guard isGiven else { return nil }
        return ["--watch-parent", Self.flag, "--folder", folder]
    }
}
