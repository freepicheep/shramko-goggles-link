import Foundation

/// The external pieces a run needs, and where they were found.
public struct Toolchain: Equatable, Sendable {
    public enum Tool: String, Sendable, CaseIterable {
        case python, backend, upstream, pyusb, adb, ffmpeg, libusb
    }

    public let paths: [Tool: String]
    /// `gl-engine`, in an app built without `--python-engine`: it takes the place of Python, its backend, pyusb,
    /// ffmpeg and libusb.
    public let engine: String?

    public init(paths: [Tool: String], engine: String? = nil) {
        self.paths = paths
        self.engine = engine
    }

    public var missing: [Tool] {
        (engine == nil ? Tool.allCases : [.upstream, .adb]).filter { paths[$0] == nil }
    }

    public var isComplete: Bool {
        missing.isEmpty
    }

    /// The process to start for `backendArguments`, or nil while something is missing.
    public func command(backendArguments: [String], baseEnvironment: [String: String]) -> BackendCommand? {
        if let engine { return command(engine: engine, backendArguments, baseEnvironment) }
        guard isComplete, let python = paths[.python], let backend = paths[.backend],
              let upstream = paths[.upstream], let pyusb = paths[.pyusb], let adb = paths[.adb],
              let ffmpeg = paths[.ffmpeg], let libusb = paths[.libusb]
        else { return nil }
        // Only what the backend needs is passed on: no PYTHON* variables that could redirect imports.
        let toolDirectories = [adb, ffmpeg].map { ($0 as NSString).deletingLastPathComponent }
        let environment: [String: String] = [
            "PATH": (toolDirectories + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":"),
            "HOME": baseEnvironment["HOME"] ?? NSHomeDirectory(),
            "TMPDIR": baseEnvironment["TMPDIR"] ?? NSTemporaryDirectory(),
            "LANG": "en_US.UTF-8",
            "PYTHONIOENCODING": "utf-8",
            "GL_UPSTREAM": upstream,
            "GL_PYDEPS": pyusb,
            "GL_LIBUSB": libusb,
            "SHRAMKO_ADB": adb,
            "SHRAMKO_FFMPEG": ffmpeg,
        ]
        // -B: no .pyc files (they would change a signed app bundle); -s: no user site-packages;
        // -u: unbuffered, so events arrive as they happen.
        return BackendCommand(executable: python, arguments: ["-B", "-s", "-u", backend] + backendArguments,
                              environment: environment)
    }

    private func command(engine: String, _ arguments: [String], _ base: [String: String]) -> BackendCommand? {
        guard let upstream = paths[.upstream], let adb = paths[.adb] else { return nil }
        return BackendCommand(executable: engine, arguments: arguments, environment: [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "HOME": base["HOME"] ?? NSHomeDirectory(),
            "TMPDIR": base["TMPDIR"] ?? NSTemporaryDirectory(),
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
        // Next to the app's own program; a build with --python-engine does not have it.
        let engineCandidates = [
            resources.map { "\($0)/../MacOS/gl-engine" },
            executableDirectory.map { "\($0)/gl-engine" },
        ].compactMap { $0 }
        let engine = engineCandidates.first(where: exists)
        // The Python backend needs the sources of the core, the engine only the files for the goggles.
        let upstream = engine == nil
            ? first(bundled: ["upstream"], homebrew: [], marker: "orchestrator/deploy_goggles3.py")
            : first(bundled: ["upstream"], homebrew: [], marker: "goggles-mods/dist/SHA256SUMS.txt")
        let found: [(Toolchain.Tool, String?)] = [
            (.python, first(bundled: ["python/bin/python3"], homebrew: ["bin/python3"])),
            (.backend, first(bundled: ["backend/gl_backend.py"], homebrew: [])),
            (.upstream, upstream),
            (.pyusb, first(bundled: ["pydeps"], homebrew: [], marker: "usb/core.py")),
            (.adb, first(bundled: ["bin/adb"], homebrew: ["bin/adb"])),
            (.ffmpeg, first(bundled: ["bin/ffmpeg"], homebrew: ["bin/ffmpeg"])),
            (.libusb, first(bundled: ["lib/libusb-1.0.dylib"], homebrew: ["lib/libusb-1.0.dylib"])),
        ]
        let paths = found.reduce(into: [Toolchain.Tool: String]()) { result, entry in
            if let path = entry.1 { result[entry.0] = path }
        }
        return Toolchain(paths: paths, engine: engine)
    }

    private func first(bundled: [String], homebrew: [String], marker: String? = nil) -> String? {
        let inBundle = resources.map { root in bundled.map { "\(root)/\($0)" } } ?? []
        let inHomebrew = Self.homebrewPrefixes.flatMap { prefix in homebrew.map { "\(prefix)/\($0)" } }
        return (inBundle + inHomebrew).first { candidate in
            exists(marker.map { "\(candidate)/\($0)" } ?? candidate)
        }
    }
}
