// Rule L shared lock (`shramko-analog-goggles.lock`): coordinates PC screen runs with the Analog FPV panel
// and `analog_cli.py`, including race-safe takeover of dead owners.
// Ported from orchestrator/tg_coexist.py (`AnalogLock`, `lock_path`, `pid_alive`).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public final class AnalogLock: Sendable {
    public static let lockName = "shramko-analog-goggles.lock"

    private let customPath: URL?
    public let pid: Int32
    private let alive: @Sendable (Int32) -> Bool
    private let now: @Sendable () -> Date
    private let heldState = Locked(false)

    public var isHeld: Bool { heldState.value }

    public init(
        path: URL? = nil,
        pid: Int32 = ProcessInfo.processInfo.processIdentifier,
        alive: (@Sendable (Int32) -> Bool)? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.customPath = path
        self.pid = pid
        self.alive = alive ?? Self.pidAlive
        self.now = now
    }

    /// Resolves the lock path in the analog CLI's order: ANALOG_LOCK, TMP, TEMP, system temporary directory.
    public static func defaultLockPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let env = environment["ANALOG_LOCK"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        let dir = (environment["TMP"].flatMap { $0.isEmpty ? nil : $0 })
            ?? (environment["TEMP"].flatMap { $0.isEmpty ? nil : $0 })
            ?? FileManager.default.temporaryDirectory.path
        return URL(fileURLWithPath: dir).appendingPathComponent(lockName)
    }

    public var path: URL { customPath ?? Self.defaultLockPath() }

    public func token(version: String) -> String { "goggles-link-\(version)" }

    public func ownerLine(version: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return "analog \(token(version: version)) pc-screen, pid \(pid), \(formatter.string(from: now()))"
    }

    private func isMine(_ owner: String?) -> Bool {
        guard let owner else { return false }
        let prefix = "analog goggles-link-"
        guard owner.hasPrefix(prefix) else { return false }
        return owner.prefixMatch(of: #/analog goggles-link-\S+ pc-screen, pid (\d+), /#).map { Int32($0.1) == pid } ?? false
    }

    private func readOwner(in dir: URL? = nil) -> String? {
        let target = (dir ?? path).appendingPathComponent("owner")
        guard let data = try? Data(contentsOf: target) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    private func parseOwnerPID(_ owner: String) -> Int32? {
        let head = String(owner.prefix(90))
        guard let m = head.prefixMatch(of: #/analog \S+ \S+, pid (\d+), /#),
              let parsed = Int32(m.1) else { return nil }
        return parsed
    }

    /// Atomically creates the lock directory (fails if it already exists).
    private func tryMkdir(version: String) throws(CoexistRefusal) -> Bool {
        let p = path
        #if os(Windows)
        let created = p.path.withCString(encodedAs: UTF16.self) { CreateDirectoryW($0, nil) }
        if !created {
            let err = GetLastError()
            if err == DWORD(ERROR_ALREADY_EXISTS) { return false }
            throw CoexistRefusal(code: "B6t")
        }
        #else
        if mkdir(p.path, 0o755) != 0 {
            if errno == EEXIST { return false }
            throw CoexistRefusal(code: "B6t")
        }
        #endif
        let ownerURL = p.appendingPathComponent("owner")
        do {
            try Data((ownerLine(version: version) + "\n").utf8).write(to: ownerURL)
        } catch {
            try? FileManager.default.removeItem(at: ownerURL)
            try? FileManager.default.removeItem(at: p)
            throw CoexistRefusal(code: "B6")
        }
        heldState.value = true
        return true
    }

    /// Moves a dead owner's lock aside, re-verifies its owner line before deleting, and puts it back if it changed.
    private func bury(expectedOwner: String) -> Bool {
        let p = path
        let hex = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased()
        let tomb = p.deletingLastPathComponent().appendingPathComponent("\(p.lastPathComponent).dead-\(pid)-\(hex)")
        let fm = FileManager.default
        do {
            try fm.moveItem(at: p, to: tomb)
        } catch {
            return false
        }
        let current = readOwner(in: tomb)
        if current != expectedOwner {
            try? fm.moveItem(at: tomb, to: p)
            return false
        }
        try? fm.removeItem(at: tomb.appendingPathComponent("owner"))
        try? fm.removeItem(at: tomb)
        return true
    }

    /// Takes lock L or throws `CoexistRefusal` (`B6a`, `B6g`, `B6`, or `B6t`). Re-entrant for this process' own line.
    @discardableResult
    public func take(version: String) throws(CoexistRefusal) -> Bool {
        if try tryMkdir(version: version) { return true }
        for attempt in 0..<2 {
            let owner = readOwner()
            if isMine(owner) {
                heldState.value = true
                return true
            }
            guard let owner, let ownerPID = parseOwnerPID(owner) else {
                throw CoexistRefusal(code: "B6")
            }
            if alive(ownerPID) {
                let words = owner.split(whereSeparator: \.isWhitespace)
                let isGGL = words.count > 1 && words[1].hasPrefix("goggles-link-")
                throw CoexistRefusal(code: isGGL ? "B6g" : "B6a")
            }
            if attempt != 0 { break }
            guard bury(expectedOwner: owner) else {
                throw CoexistRefusal(code: "B6")
            }
            if try tryMkdir(version: version) { return true }
        }
        throw CoexistRefusal(code: "B6")
    }

    /// Frees lock L if this process holds it and its own owner line is still in place.
    public func free() {
        guard heldState.with({ held -> Bool in
            if !held { return false }
            held = false
            return true
        }) else { return }
        if isMine(readOwner()) {
            let fm = FileManager.default
            try? fm.removeItem(at: path.appendingPathComponent("owner"))
            try? fm.removeItem(at: path)
        }
    }

    /// Read-only (no mkdir): true while the lock names a live owner that is not this process, or cannot be read.
    public func otherLive() -> Bool {
        guard FileManager.default.fileExists(atPath: path.path) else { return false }
        guard let owner = readOwner() else { return true }
        if isMine(owner) { return false }
        guard let ownerPID = parseOwnerPID(owner) else { return true }
        return alive(ownerPID)
    }

    /// Package rule: true also for pid <= 0 and for permission/access denied.
    public static func pidAlive(_ pid: Int32) -> Bool {
        if pid <= 0 { return true }
        #if os(Windows)
        guard let handle = OpenProcess(DWORD(0x1000), false, DWORD(pid)) else {
            return GetLastError() == DWORD(ERROR_ACCESS_DENIED)
        }
        defer { CloseHandle(handle) }
        var code: DWORD = 0
        return !GetExitCodeProcess(handle, &code) || code == 259
        #else
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
        #endif
    }
}
