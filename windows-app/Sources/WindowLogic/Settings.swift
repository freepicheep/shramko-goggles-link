// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesWindows

/// Which streaming path the user chose in the window.
public enum StreamMode: String, CaseIterable, Codable, Sendable, CustomStringConvertible {
    case goggles3 = "goggles3"
    case bridge = "bridge"
    case phone = "phone"

    public var description: String {
        switch self {
        case .goggles3: "DJI Goggles 3 (USB + Head Tracking)"
        case .bridge: "DJI Goggles Integra / Goggles 2 (Virtual Flight)"
        case .phone: "Phone Stream (Local Network -> Goggles 3)"
        }
    }
}

/// What the user chose, kept between two starts of the window.
public struct Settings: Equatable, Sendable {
    public static let rates = [100, 50], bridgeRates = [60, 100], megabitRange = 5.0...60.0, termsVersion = 1
    public static let zoomRange = 0.5...4.0, panRange = 0.0...100.0, dimRange = 0.0...60.0

    /// nil = the main one. The one chosen may be gone.
    public var screen: ScreenID?
    public var windowTitle: String? = nil
    public var mode: StreamMode = .goggles3
    public var fps = 100
    public var megabits = 30.0
    public var sendsPose = true
    public var picture: Request.PictureFraming = .fit
    public var zoom = 1.0
    public var panX = 50.0
    public var panY = 50.0
    public var dimStillMinutes = 10.0
    public var goggles2Consent = false
    public var phoneBind = "127.0.0.1"
    public var phonePort: UInt16 = 42425
    public var phoneCode = ""
    public var phoneFPS = 30
    public var languageCode = "en"
    /// The notes of which version the user accepted.
    public var acceptedTerms = 0

    public init() {}

    func request(on screen: ScreenID) -> Request {
        var request = Request()
        switch mode {
        case .goggles3:
            (request.command, request.screen, request.fps, request.megabits) = (.run, screen, fps, megabits.rounded())
            if !sendsPose { request.posePort = 0 }
            request.windowTitle = windowTitle
            request.picture = picture
            request.zoom = zoom
            request.panX = panX
            request.panY = panY
            request.dimStillMinutes = dimStillMinutes
        case .bridge:
            request.command = .bridge
            request.screen = screen
            request.fps = Self.bridgeRates.contains(fps) ? fps : 60
            request.megabits = min(40.0, max(8.0, megabits.rounded()))
            request.goggles2Consent = goggles2Consent
        case .phone:
            request.command = .phone
            request.phoneBind = phoneBind
            request.phonePort = phonePort
            request.phoneCode = phoneCode
            request.phoneFPS = phoneFPS
            if !sendsPose { request.posePort = 0 }
        }
        return request
    }
}

extension Settings: Codable {
    private enum CodingKeys: String, CodingKey {
        case screen, windowTitle, mode, fps, megabits, sendsPose, picture, zoom, panX, panY
        case dimStillMinutes, goggles2Consent, phoneBind, phonePort, phoneCode, phoneFPS
        case languageCode, acceptedTerms
    }

    /// A file that was changed by hand or comes from another version gives usable settings too.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys) -> T? { try? values.decode(T.self, forKey: key) }
        self.init()
        screen = value(.screen)
        windowTitle = value(.windowTitle)
        if let m: StreamMode = value(.mode) { mode = m }
        let allowedRates = (mode == .bridge) ? Self.bridgeRates : Self.rates
        if let fps: Int = value(.fps), allowedRates.contains(fps) { self.fps = fps }
        if let megabits: Double = value(.megabits), Self.megabitRange.contains(megabits) { self.megabits = megabits }
        sendsPose = value(.sendsPose) ?? sendsPose
        picture = value(.picture) ?? picture
        if let z: Double = value(.zoom), Self.zoomRange.contains(z) { zoom = z }
        if let px: Double = value(.panX), Self.panRange.contains(px) { panX = px }
        if let py: Double = value(.panY), Self.panRange.contains(py) { panY = py }
        if let d: Double = value(.dimStillMinutes), Self.dimRange.contains(d) { dimStillMinutes = d }
        goggles2Consent = value(.goggles2Consent) ?? goggles2Consent
        if let pb: String = value(.phoneBind), !pb.isEmpty { phoneBind = pb }
        if let pp: UInt16 = value(.phonePort), pp > 0 { phonePort = pp }
        phoneCode = value(.phoneCode) ?? phoneCode
        if let pf: Int = value(.phoneFPS), (10...100).contains(pf) { phoneFPS = pf }
        if let lc: String = value(.languageCode), !lc.isEmpty { languageCode = lc }
        acceptedTerms = value(.acceptedTerms) ?? acceptedTerms
    }
}

/// The settings' file. One that cannot be written only means that the choices are not remembered.
struct SettingsFile: Sendable {
    let place: URL?

    /// Next to the settings of the released app, which this program leaves alone.
    static func standard(_ environment: [String: String]) -> SettingsFile {
        let folder = environment["APPDATA"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        return SettingsFile(place: folder?.appendingPathComponent("ShramkoGogglesLink/swift-window.json"))
    }

    func read() -> Settings {
        guard let place, let data = try? Data(contentsOf: place) else { return Settings() }
        return (try? JSONDecoder().decode(Settings.self, from: data)) ?? Settings()
    }

    func write(_ settings: Settings) {
        guard let place, let data = try? JSONEncoder().encode(settings) else { return }
        try? FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: place, options: .atomic)
    }
}
