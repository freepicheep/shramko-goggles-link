// Run journal, cross-platform process creation-time lookup, isolated child environment and atomic adb copy.
// Ported from gui/analog_runner.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#endif

public struct JournalRecord: Equatable, Sendable {
    public let pid: Int32?
    public let createTime: Int64?
    public let verb: String
    public let runDir: String
    public let label: String
    public let started: Double

    public init(pid: Int32?, createTime: Int64?, verb: String, runDir: String, label: String, started: Double) {
        self.pid = pid
        self.createTime = createTime
        self.verb = verb
        self.runDir = runDir
        self.label = label
        self.started = started
    }

    var json: JSONValue {
        .object([
            "pid": pid.map { .int(Int64($0)) } ?? .null,
            "create_time": createTime.map(JSONValue.int) ?? .null,
            "verb": .string(verb),
            "run_dir": .string(runDir),
            "label": .string(label),
            "started": .double(started),
        ])
    }

    init?(json: JSONValue) {
        guard let obj = json.objectValue,
              let verb = obj["verb"]?.stringValue,
              let runDir = obj["run_dir"]?.stringValue,
              let label = obj["label"]?.stringValue else { return nil }
        self.pid = obj["pid"]?.intValue.map { Int32($0) }
        self.createTime = obj["create_time"]?.intValue
        self.verb = verb
        self.runDir = runDir
        self.label = label
        self.started = obj["started"]?.doubleValue ?? 0
    }
}

/// `journal.json` while an analog verb runs: blocks `adb kill-server` and alerts a restarted window.
public final class AnalogJournal: Sendable {
    public static let doneMarker = "runner-done.json"
    public static let spawnGraceSeconds = 120.0

    public let path: URL
    private let startTime: @Sendable (Int32) -> Int64?

    public init(path: URL, startTime: (@Sendable (Int32) -> Int64?)? = nil) {
        self.path = path
        self.startTime = startTime ?? Self.processStartTime
    }

    public func write(_ record: JournalRecord) throws {
        try writeAtomic(data: StrictJSON.encode(record.json, pretty: false, asciiOnly: true), to: path)
    }

    public func read() -> JournalRecord? {
        guard let data = try? Data(contentsOf: path),
              let doc = try? StrictJSON.parse(data, asciiOnly: false) else { return nil }
        return JournalRecord(json: doc)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: path)
    }

    /// Returns the record while its run lives, else nil. Handles pre-spawn grace and PID reuse detection.
    public func live(now: Double = Date().timeIntervalSince1970) -> JournalRecord? {
        guard let rec = read() else { return nil }
        guard let pid = rec.pid else {
            let done = URL(fileURLWithPath: rec.runDir).appendingPathComponent(Self.doneMarker)
            if FileManager.default.fileExists(atPath: done.path) { return nil }
            let age = now - rec.started
            return (age >= 0 && age < Self.spawnGraceSeconds) ? rec : nil
        }
        guard let created = startTime(pid) else { return nil }
        if let expected = rec.createTime, expected != created { return nil }
        return rec
    }

    public static func liveRecord(base: URL? = nil) -> JournalRecord? {
        let dir = base ?? defaultAnalogBase()
        return AnalogJournal(path: dir.appendingPathComponent("journal.json")).live()
    }

    /// Creation time identifying `pid` while it lives (changes if the PID is reused), else nil.
    public static func processStartTime(_ pid: Int32) -> Int64? {
        guard pid > 0 else { return nil }
        #if os(Windows)
        guard let handle = OpenProcess(DWORD(0x1000), false, DWORD(pid)) else { return nil }
        defer { CloseHandle(handle) }
        var code: DWORD = 0
        guard GetExitCodeProcess(handle, &code), code == 259 else { return nil }
        var created = FILETIME(), exited = FILETIME(), kern = FILETIME(), user = FILETIME()
        guard GetProcessTimes(handle, &created, &exited, &kern, &user) else { return nil }
        return Int64((UInt64(created.dwHighDateTime) << 32) | UInt64(created.dwLowDateTime))
        #elseif canImport(Darwin)
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        let rc = mib.withUnsafeMutableBufferPointer { buf in
            sysctl(buf.baseAddress, UInt32(buf.count), &info, &size, nil, 0)
        }
        guard rc == 0, size > 0, info.kp_proc.p_pid == pid else { return nil }
        let tv = info.kp_proc.p_starttime
        return Int64(tv.tv_sec) * 1_000_000 + Int64(tv.tv_usec)
        #else
        guard let text = try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .ascii),
              let close = text.lastIndex(of: ")") else { return nil }
        let fields = text[text.index(after: close)...].split(whereSeparator: \.isWhitespace)
        guard fields.count > 19 else { return nil }
        return Int64(fields[19])
        #endif
    }
}

public enum AnalogEnvironment {
    private static let dropKeys: Set<String> = [
        "PYTHONPATH", "PYTHONHOME", "PYTHONSTARTUP", "PYTHONUSERBASE", "PYTHONINSPECT",
        "PYTHONEXECUTABLE", "PYTHONPLATLIBDIR", "PYTHONSAFEPATH", "PYTHONBREAKPOINT",
        "PYTHONCASEOK", "PYTHONWARNINGS", "_MEIPASS2",
    ]

    /// Clean environment for the child analog CLI: strips user Python overrides and passes `ANALOG_LOCK`.
    public static func childEnvironment(
        lockPath: URL,
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env: [String: String] = [:]
        for (k, v) in base {
            let up = k.uppercased()
            if dropKeys.contains(up) || up.hasPrefix("_PYI_") { continue }
            env[k] = v
        }
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONIOENCODING"] = "utf-8"
        env["PYTHONNOUSERSITE"] = "1"
        env["PYINSTALLER_RESET_ENVIRONMENT"] = "1"
        env["ANALOG_LOCK"] = lockPath.path
        return env
    }

    /// Copies the bundled `adb` (and any `Adb*.dll` beside it) into `<data>/tools/adb-<version>`, updating only
    /// when SHA-256 differs, via atomic temp + replace.
    public static func adbCopy(bundledADB: URL, version: String, dataDirectory: URL? = nil) throws(AnalogRunError) -> URL {
        guard Verdict.adbVersionOK(version) else {
            throw AnalogRunError("adb version \(version) is not a plain version")
        }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: bundledADB.path, isDirectory: &isDir), !isDir.boolValue else {
            throw AnalogRunError("the bundled adb is missing: \(bundledADB.path)")
        }
        let data = dataDirectory ?? defaultAnalogBase().deletingLastPathComponent()
        let dst = data.appendingPathComponent("tools/adb-\(version)")
        do {
            try fm.createDirectory(at: dst, withIntermediateDirectories: true)
            let parent = bundledADB.deletingLastPathComponent()
            let siblings = (try? fm.contentsOfDirectory(atPath: parent.path)) ?? []
            var names = [bundledADB.lastPathComponent]
            names += siblings.filter { name in
                let low = name.lowercased()
                return low.hasPrefix("adb") && low.hasSuffix(".dll")
            }.sorted()
            for name in names {
                let s = parent.appendingPathComponent(name)
                let d = dst.appendingPathComponent(name)
                if fm.fileExists(atPath: d.path),
                   let sh = try? sha256File(s), let dh = try? sha256File(d), sh == dh {
                    continue
                }
                let bytes = try Data(contentsOf: s)
                try writeAtomic(data: bytes, to: d)
                #if !os(Windows)
                if name == bundledADB.lastPathComponent {
                    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.path)
                }
                #endif
            }
            return dst.appendingPathComponent(bundledADB.lastPathComponent)
        } catch {
            throw AnalogRunError("could not copy adb: \(error)")
        }
    }
}

public struct AnalogRunError: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}
