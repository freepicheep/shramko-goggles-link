// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesWindows

/// What the user chose, kept between two starts of the window.
public struct Settings: Equatable, Sendable {
    public static let rates = [100, 50], megabitRange = 5.0...60.0, termsVersion = 1

    /// nil = the main one. The one chosen may be gone.
    public var screen: ScreenID?
    public var fps = 100
    public var megabits = 30.0
    public var sendsPose = true
    /// The notes of which version the user accepted.
    public var acceptedTerms = 0

    public init() {}

    func request(on screen: ScreenID) -> Request {
        var request = Request()
        (request.command, request.screen, request.fps, request.megabits) = (.run, screen, fps, megabits.rounded())
        if !sendsPose { request.posePort = 0 }
        return request
    }
}

extension Settings: Codable {
    private enum CodingKeys: String, CodingKey { case screen, fps, megabits, sendsPose, acceptedTerms }

    /// A file that was changed by hand or comes from another version gives usable settings too.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys) -> T? { try? values.decode(T.self, forKey: key) }
        self.init()
        screen = value(.screen)
        if let fps: Int = value(.fps), Self.rates.contains(fps) { self.fps = fps }
        if let megabits: Double = value(.megabits), Self.megabitRange.contains(megabits) { self.megabits = megabits }
        sendsPose = value(.sendsPose) ?? sendsPose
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
