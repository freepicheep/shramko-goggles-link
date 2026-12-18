// The receiver's files on this computer and where they go on the goggles.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

enum Remote {
    static let vendor = "/vendor"
    static let root = "/vendor/natartos"
    static let folders = [root, root + "/mods", root + "/enabled", root + "/apps", root + "/apps/eyepiece"]
    static let bridge = root + "/apps/eyepiece/eyepiece_bridge"
    static let inject = root + "/inject.sh"
    static let temporary = "/data/local/tmp"
    static let injectPID = temporary + "/natartos_inject.pid"

    /// Every file the receiver writes in /data/local/tmp, the watchdog's own last.
    static let receiverFiles = ["eyepiece.lock", "eyepiece.log", "eyepiece_fb.log", "fb_shared", "fb_stop", "fb_override",
                                "fb_write.bin", "natartos.log", "natartos_inject.log", "natartos_restart",
                                "screencap.bin", "screencap.log"]
    static let watchdogFiles = ["pid", "log", "state", "restore", "stop", "alive", "sh"].map { "natartos_watchdog." + $0 }
}

/// The folder goggles-mods/dist with its checksums.
public struct ReceiverFiles: Sendable {
    enum File: String, CaseIterable {
        case loader = "natartos_loader.so"
        case overlay = "hook_overlay.so"
        case menu = "hook_menu.so"
        case eyepiece = "mod_zuim_eyepiece.so"
        case bridge = "eyepiece_bridge"
        case inject = "inject.sh"
        case watchdog = "natartos_watchdog.sh"

        static let mods: [File] = [.overlay, .menu, .eyepiece]
        /// What goes to /vendor. The watchdog does not: it runs before /vendor is written, and a copy there
        /// would be replaced under it and keep /vendor from going read-only again (live 01.12).
        static let forVendor = allCases.filter { $0 != .watchdog }

        var remote: String {
            switch self {
            case .loader, .inject: Remote.root + "/" + rawValue
            case .overlay, .menu, .eyepiece: Remote.root + "/mods/" + rawValue
            case .bridge: Remote.bridge
            case .watchdog: Remote.temporary + "/" + rawValue
            }
        }
    }

    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    func url(_ file: File) -> URL { folder.appendingPathComponent(file.rawValue) }

    /// Files whose contents match SHA256SUMS.txt. Only `ReceiverFiles.verify` makes one, and only a
    /// verified file can be pushed.
    struct Verified {
        fileprivate let hashes: [File: String]
        fileprivate let files: ReceiverFiles

        func hash(_ file: File) -> String { hashes[file]! }
        func url(_ file: File) -> URL { files.url(file) }

        /// Size of everything this program pushes, in KB, each file rounded up.
        var kilobytes: Int {
            hashes.keys.reduce(0) { sum, file in
                let size = (try? FileManager.default.attributesOfItem(atPath: url(file).path)[.size] as? Int) ?? 0
                return sum + (size + 1023) / 1024
            }
        }
    }

    func verify(_ files: [File] = File.allCases) throws(SetupFailure) -> Verified {
        func refuse(_ why: String) -> SetupFailure { SetupFailure(.refused, why + "; nothing was pushed") }
        guard let text = try? String(contentsOf: folder.appendingPathComponent("SHA256SUMS.txt"), encoding: .utf8) else {
            throw refuse("receiver files: SHA256SUMS.txt not readable")
        }
        let listed = Dictionary(text.lines.compactMap { line -> (String, String)? in
            let words = line.words
            return words.count == 2 ? (String(words[1].drop { $0 == "*" }), words[0].lowercased()) : nil
        }, uniquingKeysWith: { $1 })
        var hashes: [File: String] = [:]
        for file in files {
            guard let wanted = listed[file.rawValue] else {
                throw refuse("receiver file \(file.rawValue) is not listed in SHA256SUMS.txt")
            }
            guard let data = try? Data(contentsOf: url(file)) else {
                throw refuse("receiver file \(file.rawValue) is missing")
            }
            let found = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard found == wanted else {
                throw refuse("receiver file \(file.rawValue) does not match SHA256SUMS.txt (damaged or changed)")
            }
            hashes[file] = wanted
        }
        return Verified(hashes: hashes, files: self)
    }
}
