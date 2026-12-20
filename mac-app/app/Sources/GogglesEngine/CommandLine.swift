import Foundation
import GogglesLinkCore
import GogglesView

/// What the app asks for: the arguments of backend/gl_backend.py.
struct Request: Equatable {
    enum Command: Equatable {
        case run(Stream), bridge(Bridge), receive(Receive), uninstall, detect
        var name: String {
            switch self {
            case .run: "run"
            case .bridge: "bridge"
            case .receive: "receive"
            case .uninstall: "uninstall"
            case .detect: "detect"
            }
        }
    }

    struct Receive: Equatable {
        var folder: String = ""
        var record: Bool = false
        var consentServiceMode: Bool = false
        var relay: String = ""
        var ffmpeg: String = ""
    }

    struct Bridge: Equatable {
        var display: Int = 0
        var fps: Int = 60
        var megabits: Double = 16.0
        var goggles2Consent: Bool = false
    }

    struct Phone: Equatable {
        var bindAddress: String = "127.0.0.1"
        var port: UInt16 = 42425
        var pairingCode: String
        var expectedFPS: Int = 30
    }

    struct Film: Equatable {
        var path: String
        var degreesAcross = FilmProjection.usualAngle
    }

    /// A website with 360° films, in a window of the engine.
    struct Website: Equatable {
        var start: URL
        var degreesAcross = FilmProjection.usualAngle
    }

    struct Stream: Equatable {
        /// nil = the test picture, or a film.
        var target: CaptureOptions.Target?
        var film: Film?
        var website: Website?
        var phone: Phone?
        /// The screen stays where it is while the head turns.
        var space: SpaceScreen?
        var framing = StreamSettings()
        var showsFrameRate = false
        var fps = 100, megabits = 30.0
        /// For the log: what was asked for and is done otherwise.
        var notes: [String] = []
    }

    struct Problem: Error, Equatable { let text: String }

    var command: Command
    /// Stop cleanly when the program that started this one is gone.
    var watchesParent = false

    init(_ arguments: [String]) throws(Problem) {
        var rest = arguments[...]
        if rest.first == "--watch-parent" {
            watchesParent = true
            rest.removeFirst()
        }
        switch rest.popFirst() {
        case "run": command = .run(try Self.stream(rest))
        case "bridge": command = .bridge(try Self.bridge(rest))
        case "receive": command = .receive(try Self.receive(rest))
        case "uninstall" where rest.isEmpty: command = .uninstall
        case "detect" where rest.isEmpty: command = .detect
        default: throw Problem(text: "usage: gl-engine [--watch-parent] run|bridge|receive|uninstall|detect")
        }
    }

    private static func receive(_ arguments: ArraySlice<String>) throws(Problem) -> Receive {
        var out = Receive()
        var rest = arguments
        while let flag = rest.popFirst() {
            switch flag {
            case "--record":
                out.record = true
            case "--consent-service-mode":
                out.consentServiceMode = true
            case "--folder":
                guard let v = rest.popFirst(), !v.isEmpty else { throw Problem(text: "--folder needs a path") }
                out.folder = v
            case "--relay":
                guard let v = rest.popFirst(), !v.isEmpty else { throw Problem(text: "--relay needs a path") }
                out.relay = v
            case "--ffmpeg":
                guard let v = rest.popFirst(), !v.isEmpty else { throw Problem(text: "--ffmpeg needs a path") }
                out.ffmpeg = v
            default:
                throw Problem(text: "unknown receive option: \(flag)")
            }
        }
        return out
    }

    private static let largestBitrate = 60.0
    private static let pictureOptions: Set = ["--source", "--picture", "--pan-x", "--pan-y", "--capture-helper", "--window",
                                                   "--film", "--film-angle", "--web", "--space-size", "--space-curve",
                                                   "--phone-bind", "--phone-port", "--phone-code", "--phone-fps"]
    private static let senderOptions: Set = ["--display", "--zoom", "--fps", "--preset", "--encoder", "--mbit"]

    private static func bridge(_ arguments: ArraySlice<String>) throws(Problem) -> Bridge {
        var out = Bridge()
        var rest = arguments
        while let flag = rest.popFirst() {
            switch flag {
            case "--goggles2-consent":
                out.goggles2Consent = true
            case "--display":
                guard let v = rest.popFirst(), let n = Int(v), (0...15).contains(n) else {
                    throw Problem(text: "--display must be 0...15")
                }
                out.display = n
            case "--fps":
                guard let v = rest.popFirst(), let n = Int(v), [60, 100].contains(n) else {
                    throw Problem(text: "--fps must be 60 or 100 for bridge")
                }
                out.fps = n
            case "--mbit":
                guard let v = rest.popFirst(), let n = Double(v), (8.0...40.0).contains(n) else {
                    throw Problem(text: "--mbit must be 8...40 for bridge")
                }
                out.megabits = n
            default:
                throw Problem(text: "unknown bridge option: \(flag)")
            }
        }
        return out
    }

    /// `--show-fps`, `--space` and the picture options, then `--`, then the sender's.
    private static func stream(_ arguments: ArraySlice<String>) throws(Problem) -> Stream {
        let split = arguments.firstIndex(of: "--") ?? arguments.endIndex
        let isFlag = { (word: String) in word == "--show-fps" || word == "--space" }
        let picture = try values(arguments[..<split].filter { !isFlag($0) }, pictureOptions)
        let sender = try values(Array(arguments[split...].dropFirst()), senderOptions)

        var stream = Stream()
        stream.showsFrameRate = arguments[..<split].contains("--show-fps")
        stream.framing = StreamSettings(
            zoom: try number(sender, "--zoom", in: StreamSettings.zoomRange) ?? 1,
            picture: try choice(picture, "--picture") ?? .fit,
            panX: try number(picture, "--pan-x", in: StreamSettings.panRange) ?? StreamSettings.panCentre,
            panY: try number(picture, "--pan-y", in: StreamSettings.panRange) ?? StreamSettings.panCentre)

        switch picture["--source"] ?? "desktop" {
        case "test": break
        case "film":
            guard let path = picture["--film"], !path.isEmpty else { throw Problem(text: "--source film needs --film and a file") }
            stream.film = Film(path: path, degreesAcross: try angle(picture))
        case "web":
            guard let start = picture["--web"].flatMap(WebAddress.start) else {
                throw Problem(text: "--source web needs --web with youtube, deovr, simulator or a web address")
            }
            stream.website = Website(start: start, degreesAcross: try angle(picture))
        case "phone":
            guard let code = picture["--phone-code"], !code.isEmpty else {
                throw Problem(text: "--source phone needs --phone-code")
            }
            let port = UInt16(try number(picture, "--phone-port", in: 1...65535) ?? 42425)
            let pfps = Int(try number(picture, "--phone-fps", in: 10...100) ?? 30)
            stream.phone = Phone(bindAddress: picture["--phone-bind"] ?? "127.0.0.1", port: port, pairingCode: code, expectedFPS: pfps)
        case "desktop":
            if let id = try number(picture, "--window", in: 1...Double(UInt32.max)) {
                stream.target = .window(UInt32(id))
            } else {
                stream.target = .display(Int(try number(sender, "--display", in: 0...15) ?? 0))
            }
        default: throw Problem(text: "--source must be desktop, film, web, phone or test")
        }
        if arguments[..<split].contains("--space") {
            guard stream.target != nil else { throw Problem(text: "--space needs --source desktop") }
            let usual = SpaceScreen()
            stream.space = SpaceScreen(size: try number(picture, "--space-size", in: SpaceScreen.sizes) ?? usual.size,
                                       curve: try number(picture, "--space-curve", in: SpaceScreen.curves) ?? usual.curve)
        }

        switch try choice(sender, "--preset") ?? StreamSettings.Preset.automatic {
        case .automatic, .latency, .fps: (stream.fps, stream.megabits) = (100, 30)
        case .quality: (stream.fps, stream.megabits) = (100, 50)
        }
        if let text = sender["--fps"] {
            guard let rate = Int(text).flatMap(StreamSettings.FrameRate.init), rate != .automatic else {
                throw Problem(text: "--fps must be 50 or 100, got \(text)")
            }
            stream.fps = rate.rawValue
        }
        if let asked = try number(sender, "--mbit", in: 1...200) {
            stream.megabits = min(asked, largestBitrate)
            if asked > largestBitrate { stream.notes.append("Bitrate: \(Int(largestBitrate)) Mbit/s is the most this program sends.") }
        }
        if try choice(sender, "--encoder") == StreamSettings.Encoder.x264 {
            stream.notes.append("This version encodes with Apple's encoder only; libx264 is not in it.")
        }
        return stream
    }

    private static func angle(_ picture: [String: String]) throws(Problem) -> Double {
        try number(picture, "--film-angle", in: FilmProjection.angles) ?? FilmProjection.usualAngle
    }

    private static func values(_ arguments: [String], _ known: Set<String>) throws(Problem) -> [String: String] {
        var values: [String: String] = [:]
        var rest = arguments[...]
        while let name = rest.popFirst() {
            guard known.contains(name), let value = rest.popFirst() else {
                throw Problem(text: "unknown or incomplete option: \(name)")
            }
            values[name] = value
        }
        return values
    }

    private static func choice<T: RawRepresentable & CaseIterable>(_ values: [String: String], _ name: String) throws(Problem) -> T?
    where T.RawValue == String {
        guard let text = values[name] else { return nil }
        guard let value = T(rawValue: text) else {
            throw Problem(text: "\(name) must be one of \(T.allCases.map(\.rawValue).joined(separator: ", ")), got \(text)")
        }
        return value
    }

    private static func number(_ values: [String: String], _ name: String,
                               in range: ClosedRange<Double>) throws(Problem) -> Double? {
        guard let text = values[name] else { return nil }
        guard let value = Double(text), range.contains(value) else {
            throw Problem(text: "\(name) must be \(range.lowerBound.formatted(.plain))...\(range.upperBound.formatted(.plain)), got \(text)")
        }
        return value
    }
}

private extension FormatStyle where Self == FloatingPointFormatStyle<Double> {
    /// The same on every Mac, whatever its language.
    static var plain: Self { .init(locale: Locale(identifier: "en_US_POSIX")).grouping(.never) }
}
