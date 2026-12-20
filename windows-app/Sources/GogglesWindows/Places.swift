// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// Where the files are that this program needs: named by the environment, next to the program, or in the checkout it was
/// built in. Never in the folder the user happens to be in.
public struct Places: Sendable {
    static let helperName = "sgl-capture-win.exe"

    public let environment: [String: String]
    /// The folder of the program, then each one above it.
    private let folders: [URL]

    public init(environment: [String: String], program: URL) {
        self.environment = environment
        var folders = [program.deletingLastPathComponent()]
        for _ in 0..<8 { folders.append(folders[folders.count - 1].deletingLastPathComponent()) }
        self.folders = folders
    }

    private func named(_ variable: String) -> String? {
        environment[variable].flatMap { $0.isEmpty ? nil : $0 }
    }

    private func isFile(_ url: URL) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && !isFolder.boolValue
    }

    /// adb programs to try, best first.
    public var adb: [String] {
        #if os(Windows)
        let sep: Character = ";"
        let exe = "adb.exe"
        let local = [folders[0].appendingPathComponent("adb.exe")]
        #else
        let sep: Character = ":"
        let exe = "adb"
        let local = [folders[0].appendingPathComponent("adb"), folders[0].appendingPathComponent("adb.exe")]
        #endif
        let onPath = (environment.first { $0.key.uppercased() == "PATH" }?.value ?? "").split(separator: sep)
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent(exe) }
        return [named("SHRAMKO_ADB")].compactMap { $0 } + (local + onPath).filter(isFile).map(\.path)
    }

    var helper: URL? {
        if let chosen = named("SHRAMKO_NATIVE_HELPER") { return URL(fileURLWithPath: chosen) }
        return ([folders[0]] + folders.map { $0.appendingPathComponent("windows-native") })
            .map { $0.appendingPathComponent(Self.helperName) }.first(where: isFile)
    }

    /// The folder with the receiver's files. They are checked against their checksums before anything is sent.
    var receiver: URL? {
        ([named("GL_UPSTREAM").map { URL(fileURLWithPath: $0) }].compactMap { $0 } + folders)
            .map { $0.appendingPathComponent("goggles-mods/dist") }
            .first { isFile($0.appendingPathComponent("SHA256SUMS.txt")) }
    }

    /// Bundled signed Analog FPV channel file shipped with the program or in `assets/` of the checkout.
    public var builtinAnalogChannel: URL? {
        func hasSignedPair(_ url: URL) -> Bool {
            isFile(url) && isFile(URL(fileURLWithPath: url.path + ".sig"))
        }
        if let chosen = named("SHRAMKO_ANALOG_CHANNEL") {
            let url = URL(fileURLWithPath: chosen)
            if hasSignedPair(url) { return url }
        }
        let candidates = [folders[0].appendingPathComponent("analog_channel_builtin.json")]
            + folders.map { $0.appendingPathComponent("assets/analog_channel_builtin.json") }
        return candidates.first(where: hasSignedPair)
    }

    public var assetsFolder: URL? {
        let candidates = [folders[0].appendingPathComponent("assets", isDirectory: true)]
            + folders.map { $0.appendingPathComponent("assets", isDirectory: true) }
        return candidates.first { isFile($0.appendingPathComponent("community.json")) }
    }

    public var i18nFolder: URL? {
        guard let assets = assetsFolder else { return nil }
        let dir = assets.appendingPathComponent("i18n", isDirectory: true)
        return isFile(dir.appendingPathComponent("en.json")) ? dir : nil
    }

    public var communityJSON: URL? {
        assetsFolder?.appendingPathComponent("community.json")
    }

    public var version: String {
        for folder in folders {
            let url = folder.appendingPathComponent("VERSION")
            if isFile(url), let text = try? String(contentsOf: url, encoding: .utf8) {
                let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { return clean }
            }
        }
        return "1.8.0"
    }
}
