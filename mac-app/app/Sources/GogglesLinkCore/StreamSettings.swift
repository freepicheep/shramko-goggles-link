import Foundation

/// What the user chose for the stream. Stored as JSON in the app's preferences.
public struct StreamSettings: Equatable, Sendable, Codable {
    public enum Source: String, Sendable, Codable, CaseIterable {
        /// A whole screen.
        case desktop
        /// One window (only with the app's own capture helper).
        case window
        /// A 360° film; the goggles show the part in front of the head (only with the engine).
        case film
        /// A website with 360° films, in a window of the engine.
        case web
        case test
    }

    /// Where the engine's web window begins; its address bar leads anywhere else.
    public enum Website: String, Sendable, Codable, CaseIterable {
        case youtube, deovr, simulator
    }

    /// The goggles' panel runs at about 100 Hz: only 50 and 100 divide it evenly (upstream ALLOWED_FPS).
    public enum FrameRate: Int, Sendable, Codable, CaseIterable {
        case automatic = 0, fps50 = 50, fps100 = 100
    }

    public enum Preset: String, Sendable, Codable, CaseIterable {
        case automatic, latency, fps, quality
    }

    public enum Encoder: String, Sendable, Codable, CaseIterable {
        case automatic
        case videoToolbox = "h264_videotoolbox"
        case x264 = "libx264"
    }

    /// How a screen that is not 16:9 gets into the 16:9 goggles (backend: gl_picture.py).
    public enum Picture: String, Sendable, Codable, CaseIterable {
        /// The whole screen, with bars where the shapes differ.
        case fit
        /// A 16:9 part of the screen fills the goggles.
        case fill
    }

    public static let zoomRange: ClosedRange<Double> = 1.0...3.0
    public static let bitrateRange: ClosedRange<Int> = 5...80
    public static let defaultBitrate = 40
    /// Position of the shown part: 0 = left / top, 1 = right / bottom.
    public static let panRange: ClosedRange<Double> = 0.0...1.0
    public static let panCentre = 0.5
    /// Degrees: how much of a film is seen, and how wide the screen fixed in space is.
    public static let filmAngleRange: ClosedRange<Double> = 30...110
    public static let spaceSizeRange: ClosedRange<Double> = 10...120
    /// 0 = flat, 1 = a cylinder around the viewer.
    public static let spaceCurveRange: ClosedRange<Double> = 0...1
    public static let defaultFilmAngle = 60.0, defaultSpaceSize = 52.0, defaultSpaceCurve = 0.1

    public let source: Source
    public let displayIndex: Int
    public let zoom: Double
    public let frameRate: FrameRate
    public let preset: Preset
    public let encoder: Encoder
    public let megabits: Int
    public let picture: Picture
    public let panX: Double
    public let panY: Double
    /// The window to show while the source is `.window`; 0 = none chosen. Window ids only live
    /// as long as the window, so a stored one is usually stale after a restart.
    public let windowID: UInt32
    /// Write the rate of sent pictures into the corner of the goggles' picture.
    public let showsFrameRate: Bool
    /// Path of the film while the source is `.film`.
    public let film: String
    public let filmAngle: Double
    public let website: Website
    /// The screen stays where it is while the head turns (only with the engine).
    public let isFixedInSpace: Bool
    public let spaceSize: Double
    public let spaceCurve: Double

    public init(source: Source = .desktop, displayIndex: Int = 0, zoom: Double = 1.0,
                frameRate: FrameRate = .automatic, preset: Preset = .automatic,
                encoder: Encoder = .automatic, megabits: Int = StreamSettings.defaultBitrate,
                picture: Picture = .fit, panX: Double = StreamSettings.panCentre,
                panY: Double = StreamSettings.panCentre, windowID: UInt32 = 0,
                showsFrameRate: Bool = false, film: String = "", filmAngle: Double = StreamSettings.defaultFilmAngle,
                website: Website = .youtube, isFixedInSpace: Bool = false, spaceSize: Double = StreamSettings.defaultSpaceSize,
                spaceCurve: Double = StreamSettings.defaultSpaceCurve) {
        self.source = source
        self.windowID = windowID
        self.showsFrameRate = showsFrameRate
        self.displayIndex = max(0, displayIndex)
        self.zoom = min(max(zoom, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        self.frameRate = frameRate
        self.preset = preset
        self.encoder = encoder
        self.megabits = min(max(megabits, Self.bitrateRange.lowerBound), Self.bitrateRange.upperBound)
        self.picture = picture
        self.panX = Self.clampedPan(panX)
        self.panY = Self.clampedPan(panY)
        self.film = film
        self.filmAngle = Self.clamped(filmAngle, Self.filmAngleRange, or: Self.defaultFilmAngle)
        self.website = website
        self.isFixedInSpace = isFixedInSpace
        self.spaceSize = Self.clamped(spaceSize, Self.spaceSizeRange, or: Self.defaultSpaceSize)
        self.spaceCurve = Self.clamped(spaceCurve, Self.spaceCurveRange, or: Self.defaultSpaceCurve)
    }

    /// Stored values pass through `init` again, so a hand-edited or outdated file cannot bring
    /// values outside the ranges.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(source: (try? c.decode(Source.self, forKey: .source)) ?? .desktop,
                  displayIndex: (try? c.decode(Int.self, forKey: .displayIndex)) ?? 0,
                  zoom: (try? c.decode(Double.self, forKey: .zoom)) ?? 1.0,
                  frameRate: (try? c.decode(FrameRate.self, forKey: .frameRate)) ?? .automatic,
                  preset: (try? c.decode(Preset.self, forKey: .preset)) ?? .automatic,
                  encoder: (try? c.decode(Encoder.self, forKey: .encoder)) ?? .automatic,
                  megabits: (try? c.decode(Int.self, forKey: .megabits)) ?? Self.defaultBitrate,
                  picture: (try? c.decode(Picture.self, forKey: .picture)) ?? .fit,
                  panX: (try? c.decode(Double.self, forKey: .panX)) ?? Self.panCentre,
                  panY: (try? c.decode(Double.self, forKey: .panY)) ?? Self.panCentre,
                  windowID: (try? c.decode(UInt32.self, forKey: .windowID)) ?? 0,
                  showsFrameRate: (try? c.decode(Bool.self, forKey: .showsFrameRate)) ?? false,
                  film: (try? c.decode(String.self, forKey: .film)) ?? "",
                  filmAngle: (try? c.decode(Double.self, forKey: .filmAngle)) ?? Self.defaultFilmAngle,
                  website: (try? c.decode(Website.self, forKey: .website)) ?? .youtube,
                  isFixedInSpace: (try? c.decode(Bool.self, forKey: .isFixedInSpace)) ?? false,
                  spaceSize: (try? c.decode(Double.self, forKey: .spaceSize)) ?? Self.defaultSpaceSize,
                  spaceCurve: (try? c.decode(Double.self, forKey: .spaceCurve)) ?? Self.defaultSpaceCurve)
    }

    private static func clampedPan(_ value: Double) -> Double { clamped(value, panRange, or: panCentre) }

    private static func clamped(_ value: Double, _ range: ClosedRange<Double>, or usual: Double) -> Double {
        guard !value.isNaN else { return usual }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// Something of this Mac is shown as it is.
    public var showsScreen: Bool { source == .desktop || source == .window }

    /// macOS must allow it: the web window is captured too.
    public var needsScreenRecording: Bool { showsScreen || source == .web }

    /// A 360° film, from a file or a website.
    public var showsFilm: Bool { source == .film || (source == .web && website != .simulator) }

    /// The picture turns with the head.
    public var followsHead: Bool { source == .film || source == .web || (showsScreen && isFixedInSpace) }

    private static func plain(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    // MARK: - Arguments

    /// Options for the upstream sender (everything after `--` of `gl_backend.py run`).
    /// Only what differs from the sender's own defaults is passed, so its automatic choices stay on.
    public var senderArguments: [String] {
        let display = source == .desktop ? ["--display", String(displayIndex)] : []
        let zoomed = zoom > 1.0 ? ["--zoom", Self.plain(zoom, decimals: 2)] : []
        let rate = frameRate != .automatic ? ["--fps", String(frameRate.rawValue)] : []
        let tuning = preset != .automatic ? ["--preset", preset.rawValue] : []
        // One window is always captured and encoded by the app's own helper (Apple's encoder).
        let chosenEncoder = encoder != .automatic && source != .window ? ["--encoder", encoder.rawValue] : []
        let bitrate = megabits != Self.defaultBitrate ? ["--mbit", String(megabits)] : []
        return display + zoomed + rate + tuning + chosenEncoder + bitrate
    }

    /// Options of the backend itself for the shown part. Empty for its default (whole screen, centred)
    /// and for the test picture, which already is 16:9.
    public var pictureArguments: [String] {
        let isDefault = picture == .fit && panX == Self.panCentre && panY == Self.panCentre
        guard showsScreen, !isDefault else { return [] }
        return ["--picture", picture.rawValue,
                "--pan-x", Self.plain(panX, decimals: 3), "--pan-y", Self.plain(panY, decimals: 3)]
    }

    /// What only the engine understands; empty without a film, a website or a screen fixed in space.
    private var headArguments: [String] {
        guard followsHead else { return [] }
        let angle = ["--film-angle", Self.plain(filmAngle, decimals: 1)]
        switch source {
        case .film: return ["--film", film] + angle
        case .web: return ["--web", website.rawValue] + angle
        default: return ["--space", "--space-size", Self.plain(spaceSize, decimals: 1), "--space-curve", Self.plain(spaceCurve, decimals: 2)]
        }
    }

    /// Arguments of the backend process for a stream with these settings, grabbed by ffmpeg.
    public var backendArguments: [String] {
        backendArguments(captureHelper: nil)
    }

    /// Arguments of the backend process for a stream with these settings.
    /// - Parameter captureHelper: path of the app's own capture helper, or nil to let ffmpeg grab
    ///   the screen. A window needs the helper; the backend refuses one without it.
    public func backendArguments(captureHelper: String?) -> [String] {
        // To the sender a window is a screen grab too: the helper swaps what is grabbed.
        let senderSource = source == .window ? Source.desktop : source
        let helper = captureHelper.map { ["--capture-helper", $0] } ?? []
        let window = source == .window ? ["--window", String(windowID)] : []
        let rate = showsFrameRate && captureHelper != nil && showsScreen ? ["--show-fps"] : []
        return ["run", "--source", senderSource.rawValue] + helper + window + rate + pictureArguments + headArguments
            + ["--"] + senderArguments
    }

    // MARK: - Copies

    private func copy(source: Source? = nil, displayIndex: Int? = nil, zoom: Double? = nil,
                      frameRate: FrameRate? = nil, preset: Preset? = nil, encoder: Encoder? = nil,
                      megabits: Int? = nil, picture: Picture? = nil, panX: Double? = nil,
                      panY: Double? = nil, windowID: UInt32? = nil,
                      showsFrameRate: Bool? = nil, film: String? = nil, filmAngle: Double? = nil, website: Website? = nil,
                      isFixedInSpace: Bool? = nil, spaceSize: Double? = nil, spaceCurve: Double? = nil) -> StreamSettings {
        StreamSettings(source: source ?? self.source, displayIndex: displayIndex ?? self.displayIndex,
                       zoom: zoom ?? self.zoom, frameRate: frameRate ?? self.frameRate,
                       preset: preset ?? self.preset, encoder: encoder ?? self.encoder,
                       megabits: megabits ?? self.megabits, picture: picture ?? self.picture,
                       panX: panX ?? self.panX, panY: panY ?? self.panY,
                       windowID: windowID ?? self.windowID,
                       showsFrameRate: showsFrameRate ?? self.showsFrameRate,
                       film: film ?? self.film, filmAngle: filmAngle ?? self.filmAngle, website: website ?? self.website,
                       isFixedInSpace: isFixedInSpace ?? self.isFixedInSpace,
                       spaceSize: spaceSize ?? self.spaceSize, spaceCurve: spaceCurve ?? self.spaceCurve)
    }

    /// Shows this film (and switches the source to it).
    public func with(film: String) -> StreamSettings { copy(source: .film, film: film) }
    /// Shows this website (and switches the source to it).
    public func with(website: Website) -> StreamSettings { copy(source: .web, website: website) }
    public func with(filmAngle: Double) -> StreamSettings { copy(filmAngle: filmAngle) }
    public func with(isFixedInSpace: Bool) -> StreamSettings { copy(isFixedInSpace: isFixedInSpace) }
    public func with(spaceSize: Double) -> StreamSettings { copy(spaceSize: spaceSize) }
    public func with(spaceCurve: Double) -> StreamSettings { copy(spaceCurve: spaceCurve) }

    public func with(showsFrameRate: Bool) -> StreamSettings { copy(showsFrameRate: showsFrameRate) }

    /// Shows this window (and switches the source to it).
    public func with(windowID: UInt32) -> StreamSettings { copy(source: .window, windowID: windowID) }

    public func with(source: Source) -> StreamSettings { copy(source: source) }
    public func with(displayIndex: Int) -> StreamSettings { copy(displayIndex: displayIndex) }
    public func with(zoom: Double) -> StreamSettings { copy(zoom: zoom) }
    public func with(frameRate: FrameRate) -> StreamSettings { copy(frameRate: frameRate) }
    public func with(preset: Preset) -> StreamSettings { copy(preset: preset) }
    public func with(encoder: Encoder) -> StreamSettings { copy(encoder: encoder) }
    public func with(megabits: Int) -> StreamSettings { copy(megabits: megabits) }
    public func with(picture: Picture) -> StreamSettings { copy(picture: picture) }
    public func with(panX: Double) -> StreamSettings { copy(panX: panX) }
    public func with(panY: Double) -> StreamSettings { copy(panY: panY) }
}
