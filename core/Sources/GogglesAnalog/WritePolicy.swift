// Built-in write allowlist, deny list and Startable rules for Analog FPV packages (1.7.1 spec A0, D11, D16, D17).
// Ported from gui/analog_channel.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public enum WritePolicy {
    /// Device/incremental keys where Keep (permanent) is allowed by this program.
    public static let permanentKeys: Set<String> = ["e3t_zv902/38460"]

    public static let runnableKind = "swift"
    public static let runnableKinds: Set<String> = ["swift", "python"]
    public static let runnableProtocol = "menu-cli/1"
    public static let runnableEntryName = "analog-package.json"
    public static let runnableEntryNames: [String: Set<String>] = [
        "swift": ["analog-package.json", "analog-cli", "analog-cli.exe"],
        "python": ["analog_cli.py"],
    ]

    public static let allowedDirs: [String] = [
        "/vendor/tinkerglass",
        "/data/tinkerglass",
        "/data/vendor/tinkerglass",
        "/data/local/tmp",
        "/cache/upgrade_test",
        "/mnt/media_rw/sdcard0/DCIM",
        "/data/shramko-analog",
    ]
    public static let allowedFiles: Set<String> = ["/tmp/odji_rows.shm"]
    public static let gglTmp = "/data/local/tmp"
    /// Lead decision D16: the one Goggles Link file an analog entry may name by exact file path (never as a folder).
    public static let gglTmpAnalog: Set<String> = [gglTmp + "/natartos_watchdog.state"]

    /// Lead decision D17: entries published and signed before D11 that declare the whole /data/local/tmp folder.
    public struct PinnedWholeTmp: Hashable, Sendable {
        public let version: String
        public let zipSHA256: String
        public init(version: String, zipSHA256: String) {
            self.version = version
            self.zipSHA256 = zipSHA256
        }
    }

    public static let gglTmpWholeOK: Set<PinnedWholeTmp> = [
        PinnedWholeTmp(version: "v0.5.1-alpha", zipSHA256: "570d9d16e2cef25622d6fd1a2daa2a6a9259019d3d74838fecda057f327ce741"),
        PinnedWholeTmp(version: "v0.3.1-alpha", zipSHA256: "9198c795008b288470b5d296d4908bb473a560d2c83a6346d66b5bd1bd1200d9"),
    ]

    /// Lead decision D11: Goggles Link's own files in /data/local/tmp (pinned equal to deploy_goggles3 OUR_TMP_FILES).
    public static let gglTmpFiles: Set<String> = [
        "eyepiece.lock", "eyepiece.log", "eyepiece_fb.log", "fb_shared", "fb_stop", "fb_override", "fb_write.bin",
        "natartos.log", "natartos_inject.log", "natartos_restart", "screencap.bin", "screencap.log",
        "natartos_watchdog.pid", "natartos_watchdog.log", "natartos_watchdog.state", "natartos_watchdog.restore",
        "natartos_watchdog.stop", "natartos_watchdog.alive", "natartos_watchdog.sh",
    ]

    /// Review 7m + 181-n3: other files of ours in /data/local/tmp (coexist marker, N3 bridge/scripts/receiver, inject pid).
    public static let gglTmpMore: Set<String> = [
        "natartos_tg_paused", "eyepiece_bridge", "natartos_inject.pid",
        "usb_adb.sh", "stock_usb.sh", "stop_root.sh", "stop_revert.sh", "shramko-n3",
    ]

    public static let gglTmpSuffixes: [String] = [".tmp", ".b64"]
    public static let gglTmpPrefixes: [String] = [".ggl_probe_"]

    public static let deniedDirs: [String] = ["/system", "/dev/block", "/data/local/tmp/shramko-n3"]
    public static let deniedWords: [String] = ["bootloader", "radio", "reboot"]

    // 1.8.1 multi-model (N3 / Goggles 2) strict write policy (review 39, lead 18.12).
    public static let modelWritesRoots: [String] = ["/vendor", "/data"]
    public static let modelWritesDeniedDirs: [String] = [
        "/system", "/dev/block", "/vendor/firmware", "/vendor/etc/init", "/data/adb", gglTmp,
    ]
    public static let modelWritesDeniedWords: [String] = deniedWords + ["modem"]
    public static let modelWritesAllowedDirs: [String] = [
        "/vendor/tinkerglass", "/vendor/shramko-analog", "/data/tinkerglass", "/data/shramko-analog",
    ]
    public static let modelTmpAllowedDirs: [String] = [gglTmp + "/odji"]
    public static let modelBootHookFiles: [String: Set<String>] = ["e3t_zv300": [], "e3t_zv900": []]

    static func under(_ path: String, _ root: String) -> Bool {
        path == root || path.hasPrefix(root + "/")
    }

    static func bare(_ path: String) -> (path: String, isFolder: Bool) {
        if path.count > 1, path.hasSuffix("/") {
            return (String(path.dropLast()), true)
        }
        return (path, false)
    }

    private static func isGglTmpName(_ name: String) -> Bool {
        var candidates: Set<String> = [name]
        for suffix in gglTmpSuffixes where name.hasSuffix(suffix) {
            candidates.insert(String(name.dropLast(suffix.count)))
        }
        if candidates.contains(where: { gglTmpFiles.contains($0) || gglTmpMore.contains($0) }) {
            return true
        }
        return gglTmpPrefixes.contains(where: name.hasPrefix)
    }

    /// True when goggles path `raw` is inside the built-in allowlist and outside the deny list.
    /// A path ending in '/' is a folder: allowed only at or inside an allowed folder, never as a named file.
    public static func writeAllowed(_ raw: String) -> Bool {
        let (path, isFolder) = bare(raw)
        guard path.wholeMatch(of: /(\/[A-Za-z0-9._-]+)+/) != nil else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        if parts.contains(where: { $0 == "." || $0 == ".." }) { return false }
        let low = path.lowercased()
        if deniedDirs.contains(where: { under(low, $0) }) || deniedWords.contains(where: { low.contains($0) }) {
            return false
        }
        if under(path, gglTmp) {
            let last = String(path.split(separator: "/").last ?? "")
            if isGglTmpName(last) && (isFolder || !gglTmpAnalog.contains(path)) {
                return false
            }
        }
        return (!isFolder && allowedFiles.contains(path)) || allowedDirs.contains(where: { under(path, $0) })
    }

    /// An entry's `writes`: declared (not empty) and every path allowed.
    public static func writesOK(_ writes: [String]) -> Bool {
        !writes.isEmpty && writes.allSatisfy(writeAllowed)
    }

    /// D17: false when a version declares the whole /data/local/tmp folder and is not pinned in `gglTmpWholeOK`.
    public static func tmpFolderOK(version: String, zipSHA256: String, writes: [String]) -> Bool {
        let declaresWhole = writes.contains { bare($0).path == gglTmp }
        return !declaresWhole || gglTmpWholeOK.contains(PinnedWholeTmp(version: version, zipSHA256: zipSHA256))
    }

    /// 1.8.1 deny list for non-Goggles-3 models (N3 / Goggles 2): wins over any signed channel record.
    public static func neverWrittenForModel(_ raw: String) -> Bool {
        let low = bare(raw).path.lowercased()
        guard low.wholeMatch(of: /(\/[a-z0-9._-]+)+/) != nil else { return true }
        let parts = low.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        if parts.contains(where: { $0 == "." || $0 == ".." }) { return true }
        if !modelWritesRoots.contains(where: { low.hasPrefix($0 + "/") }) { return true }
        let tmpOK = modelTmpAllowedDirs.contains(where: { under(low, $0) })
        if modelWritesDeniedDirs.contains(where: { d in
            (under(low, d) && !(d == gglTmp && tmpOK)) || under(d, low)
        }) {
            return true
        }
        if low.wholeMatch(of: /\/vendor\/lib[^\/]*(\/modules(\/.*)?)?/) != nil { return true }
        return modelWritesDeniedWords.contains(where: { low.contains($0) })
    }

    /// 1.8.1 allowlist for N3 (`e3t_zv300`) and Goggles 2 (`e3t_zv900`).
    public static func modelWriteAllowed(_ raw: String, model: String) -> Bool {
        guard !neverWrittenForModel(raw) else { return false }
        let (path, isFolder) = bare(raw)
        if modelTmpAllowedDirs.contains(where: { under(path, $0) }) { return true }
        if modelWritesAllowedDirs.contains(where: { under(path, $0) }) { return true }
        if !isFolder, let hooks = modelBootHookFiles[model], hooks.contains(path) { return true }
        return false
    }

    /// False when a run's `result.wrote` names a path outside the entry's declared `writes` or the allowlist.
    /// A run that reports no `wrote` (nil) gives nothing to compare (true).
    public static func wroteAsDeclared(
        writes: [String],
        wrote: [String]?,
        allowed: (String) -> Bool = writeAllowed
    ) -> Bool {
        guard let wrote else { return true }
        let declared = writes.map { bare($0).path }
        return wrote.allSatisfy { path in
            allowed(path) && declared.contains { under(bare(path).path, $0) }
        }
    }

    /// Extracts e.g. `"37.0.3-16887417"` from the `"Version ..."` line of `adb version`.
    public static func parseADBVersion(_ text: String) -> String? {
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if let match = line.wholeMatch(of: /Version ([0-9][0-9A-Za-z.+-]{0,39})[ \t\r]*/) {
                return String(match.1)
            }
        }
        return nil
    }

    /// Why a channel version entry may not run on this program, as short words (empty = it may).
    public static func startProblems(
        version: String,
        zipSHA256: String,
        entryKind: String,
        entryPath: String,
        entryProtocol: String,
        adbVersion: String?,
        entryADBVersion: String?,
        writes: [String],
        needsChannel: Bool
    ) -> [String] {
        var why: [String] = []
        if !(runnableKinds.contains(entryKind) && entryProtocol == runnableProtocol) {
            why.append("protocol")
        } else if ZipArchive.memberProblem(entryPath) != nil
                    || !(runnableEntryNames[entryKind]?.contains(entryPath.split(separator: "/").last.map(String.init) ?? "") ?? false) {
            why.append("entry")
        }
        if adbVersion == nil || adbVersion?.isEmpty == true || entryADBVersion != adbVersion {
            why.append("adb_version")
        }
        if !writesOK(writes) || !tmpFolderOK(version: version, zipSHA256: zipSHA256, writes: writes) {
            why.append("writes")
        }
        if needsChannel {
            why.append("needs_channel")
        }
        return why
    }
}
