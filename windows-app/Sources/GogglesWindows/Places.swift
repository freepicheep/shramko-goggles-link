// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// Where the files are that this program needs: named by the environment, next to the program, or in the checkout it was
/// built in. Never in the folder the user happens to be in.
struct Places {
    static let helperName = "sgl-capture-win.exe"

    let environment: [String: String]
    /// The folder of the program, then each one above it.
    private let folders: [URL]

    init(environment: [String: String], program: URL) {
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
    var adb: [String] {
        let onPath = (environment.first { $0.key.uppercased() == "PATH" }?.value ?? "").split(separator: ";")
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent("adb.exe") }
        return [named("SHRAMKO_ADB")].compactMap { $0 }
            + ([folders[0].appendingPathComponent("adb.exe")] + onPath).filter(isFile).map(\.path)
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
}
