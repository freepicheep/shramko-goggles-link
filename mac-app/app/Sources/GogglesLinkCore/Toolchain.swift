import Foundation

/// The external pieces a run needs, and where they were found.
public struct Toolchain: Equatable, Sendable {
    public enum Tool: String, Sendable, CaseIterable {
        case engine, upstream, adb
    }

    public let paths: [Tool: String]
    /// `gl-engine` (built from `swift-core/`): runs the goggles session without Python, ffmpeg, or libusb.
    public var engine: String? { paths[.engine] }

    public init(paths: [Tool: String], engine: String? = nil) {
        var merged = paths
        if let engine, merged[.engine] == nil { merged[.engine] = engine }
        self.paths = merged
    }

    public var missing: [Tool] {
        Tool.allCases.filter { paths[$0] == nil }
    }

    public var isComplete: Bool {
        missing.isEmpty
    }

    /// The process to start for `backendArguments`, or nil while something is missing.
    public func command(backendArguments: [String], baseEnvironment: [String: String]) -> BackendCommand? {
        guard let engine = paths[.engine], let upstream = paths[.upstream], let adb = paths[.adb] else {
            return nil
        }
        return BackendCommand(executable: engine, arguments: backendArguments, environment: [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": baseEnvironment["HOME"] ?? NSHomeDirectory(),
            "TMPDIR": baseEnvironment["TMPDIR"] ?? NSTemporaryDirectory(),
            "LANG": "en_US.UTF-8",
            "GL_UPSTREAM": upstream,
            "SHRAMKO_ADB": adb,
        ])
    }
}

public struct BackendCommand: Equatable, Sendable {
    public let executable: String
    public let arguments: [String]
    public let environment: [String: String]

    public init(executable: String, arguments: [String], environment: [String: String]) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
    }
}

/// Finds the tools: inside the app bundle first, then in Homebrew's places.
public struct ToolLocator: Sendable {
    public static let homebrewPrefixes = ["/opt/homebrew", "/usr/local"]   // Apple Silicon, Intel

    private let resources: String?
    private let executableDirectory: String?
    private let exists: @Sendable (String) -> Bool

    /// - Parameters:
    ///   - resources: the app bundle's Resources folder (or the project folder in a development run).
    ///   - executableDirectory: folder of the running binary; checked for `gl-engine` when not bundled.
    ///   - exists: file check, replaced in tests.
    public init(resources: String?,
                executableDirectory: String? = nil,
                exists: @escaping @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) {
        self.resources = resources
        self.executableDirectory = executableDirectory
        self.exists = exists
    }

    public func locate() -> Toolchain {
        let engineCandidates = [
            resources.map { "\($0)/../MacOS/gl-engine" },
            executableDirectory.map { "\($0)/gl-engine" },
        ].compactMap { $0 }
        let engine = engineCandidates.first(where: exists)
        let upstream = first(bundled: ["upstream"], homebrew: [], marker: "goggles-mods/dist/SHA256SUMS.txt")
        let found: [(Toolchain.Tool, String?)] = [
            (.engine, engine),
            (.upstream, upstream),
            (.adb, first(bundled: ["bin/adb"], homebrew: ["bin/adb"])),
        ]
        let paths = found.reduce(into: [Toolchain.Tool: String]()) { result, entry in
            if let path = entry.1 { result[entry.0] = path }
        }
        return Toolchain(paths: paths)
    }

    private func first(bundled: [String], homebrew: [String], marker: String? = nil) -> String? {
        let inBundle = resources.map { root in bundled.map { "\(root)/\($0)" } } ?? []
        let inHomebrew = Self.homebrewPrefixes.flatMap { prefix in homebrew.map { "\(prefix)/\($0)" } }
        return (inBundle + inHomebrew).first { candidate in
            exists(marker.map { "\(candidate)/\($0)" } ?? candidate)
        }
    }
}
