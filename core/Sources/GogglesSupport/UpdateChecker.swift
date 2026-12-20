// Daily static update feed checker with rollback guard, rollout bucket, ETag cache, and safety banner.
// Ported from orchestrator/update_notice.py. Never talks to USB, adb, or the goggles.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum UpdateConstants {
    public static let feedURLs = [
        "https://andriishramko.github.io/shramko-goggles-link/latest.json",
        "https://cdn.jsdelivr.net/gh/AndriiShramko/shramko-goggles-link@update-feed/latest.json",
    ]
    public static let userAgent = "ShramkoGogglesLink-update-check"
    public static let defaultPage = "https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/"
    public static let helpURLPrefixes = [
        "https://github.com/AndriiShramko/",
        "https://drony-bydgoszcz.flyreelstudio.eu/",
    ]
    public static let maxFeedBytes = 4096
    public static let maxStateBytes = 16384
    public static let maxFixedLines = 5
    public static let maxLineChars = 100
    public static let maxHelpTextChars = 200
    public static let maxURLChars = 200
    public static let maxRecords = 20
    public static let timeoutSeconds = 5.0
    public static let offFlag = "--no-update-check"
    public static let offEnv = "SHRAMKO_NO_UPDATE_CHECK"
}

public struct UpdateHelpNotice: Codable, Equatable, Sendable {
    public let id: String
    public let text: String
    public let url: String
    public let models: [String]?
    public let os: [String]?
    public let below: String?
}

public struct UpdateFeed: Codable, Equatable, Sendable {
    public let schema: Int
    public let serial: Int
    public let latest: String
    public let safety: Bool
    public let fixed: [String]
    public let rolloutPercent: Int
    public let help: UpdateHelpNotice?

    enum CodingKeys: String, CodingKey {
        case schema, serial, latest, safety, fixed, help
        case rolloutPercent = "rollout_percent"
    }
}

public struct UpdateState: Codable, Equatable, Sendable {
    public var bucket: Int
    public var serial: Int
    public var feed: UpdateFeed?
    public var etags: [String: String]
    public var lastOK: Double
    public var lastFail: Double
    public var noticeDay: [String: String]
    public var updatedShown: [String]
    public var helpShown: [String]
    public var model: String?

    enum CodingKeys: String, CodingKey {
        case bucket, serial, feed, etags, model
        case lastOK = "last_ok"
        case lastFail = "last_fail"
        case noticeDay = "notice_day"
        case updatedShown = "updated_shown"
        case helpShown = "help_shown"
    }

    public static func fresh(bucket: Int = Int.random(in: 0..<100)) -> UpdateState {
        UpdateState(
            bucket: max(0, min(99, bucket)),
            serial: 0,
            feed: nil,
            etags: [:],
            lastOK: 0,
            lastFail: 0,
            noticeDay: [:],
            updatedShown: [],
            helpShown: [],
            model: nil
        )
    }
}

public struct UpdateDecision: Equatable, Sendable {
    public let lines: [String]
    public let isSafetyWarning: Bool
    public let latestVersion: String?
}

public struct UpdateFetchResponse: Sendable {
    public let statusCode: Int
    public let body: Data
    public let etag: String?

    public init(statusCode: Int, body: Data, etag: String? = nil) {
        self.statusCode = statusCode
        self.body = body
        self.etag = etag
    }
}

public enum UpdateChecker {
    private static let bannedInText = ["://", "www.", "@"]

    /// Parses `"1.8.0"` -> `(1, 8, 0)` or `nil` for any invalid string.
    public static func versionTuple(_ text: String) -> (Int, Int, Int)? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var nums: [Int] = []
        for p in parts {
            guard (1...3).contains(p.count), p.allSatisfy(\.isASCII), p.allSatisfy(\.isNumber),
                  let n = Int(p) else { return nil }
            nums.append(n)
        }
        return (nums[0], nums[1], nums[2])
    }

    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let a = versionTuple(candidate), let b = versionTuple(current) else { return false }
        return a > b
    }

    static func isPrintableClean(_ value: String) -> Bool {
        for scalar in value.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F { return false }
            let cat = scalar.properties.generalCategory
            if cat == .control || cat == .format || cat == .surrogate || cat == .privateUse || cat == .unassigned {
                return false
            }
        }
        return true
    }

    static func cleanText(_ value: Any?, limit: Int) -> String? {
        guard let s = value as? String else { return nil }
        guard !s.trimmingCharacters(in: .whitespaces).isEmpty, s.count <= limit, isPrintableClean(s) else { return nil }
        let low = s.lowercased()
        for bad in bannedInText where low.contains(bad) { return nil }
        return s
    }

    static func cleanHelpURL(_ value: Any?) -> String? {
        guard let s = value as? String, s.count <= UpdateConstants.maxURLChars, isPrintableClean(s) else { return nil }
        if s.contains(" ") || s.contains("\\") || s.contains("@") { return nil }
        guard UpdateConstants.helpURLPrefixes.contains(where: { s.hasPrefix($0) && s.count > $0.count }) else {
            return nil
        }
        return s
    }

    static func cleanHelpID(_ value: Any?) -> String? {
        guard let s = value as? String, (1...40).contains(s.count) else { return nil }
        let ok = s.unicodeScalars.allSatisfy { u in
            (u.value >= 48 && u.value <= 57) || (u.value >= 65 && u.value <= 90)
                || (u.value >= 97 && u.value <= 122) || u == "." || u == "_" || u == "-"
        }
        return ok ? s : nil
    }

    static func cleanHelp(_ raw: Any?) -> UpdateHelpNotice? {
        guard let dict = raw as? [String: Any],
              let hid = cleanHelpID(dict["id"]),
              let text = cleanText(dict["text"], limit: UpdateConstants.maxHelpTextChars),
              let url = cleanHelpURL(dict["url"]) else { return nil }

        func parseList(_ key: String) -> (ok: Bool, items: [String]?) {
            guard let entry = dict[key] else { return (true, nil) }
            guard let arr = entry as? [Any], !arr.isEmpty, arr.count <= 10 else { return (false, nil) }
            var out: [String] = []
            for item in arr {
                guard let clean = cleanText(item, limit: 40) else { return (false, nil) }
                out.append(clean)
            }
            return (true, out)
        }

        let modelsRes = parseList("models")
        let osRes = parseList("os")
        guard modelsRes.ok && osRes.ok else { return nil }

        var below: String?
        if let rawBelow = dict["below"] {
            guard let s = rawBelow as? String, versionTuple(s) != nil else { return nil }
            below = s
        }
        return UpdateHelpNotice(id: hid, text: text, url: url, models: modelsRes.items, os: osRes.items, below: below)
    }

    private static func strictInt(_ value: Any?) -> Int? {
        guard let num = value as? NSNumber else { return nil }
        #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS)
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        #else
        if type(of: value!) == Bool.self { return nil }
        #endif
        let d = num.doubleValue
        let i = num.intValue
        return Double(i) == d ? i : nil
    }

    private static func strictBool(_ value: Any?) -> Bool? {
        guard let b = value as? Bool else { return nil }
        return b
    }

    /// Validates a parsed JSON object against every rule of the feed schema (all or nothing).
    public static func validateFeed(_ obj: Any, minSerial: Int = 0) -> UpdateFeed? {
        guard let dict = obj as? [String: Any],
              strictInt(dict["schema"]) == 1,
              let serial = strictInt(dict["serial"]), serial > minSerial,
              let latest = dict["latest"] as? String, versionTuple(latest) != nil,
              let rollout = strictInt(dict["rollout_percent"]), (0...100).contains(rollout) else { return nil }
        let safety: Bool
        if let rawSafety = dict["safety"] {
            guard let b = strictBool(rawSafety) else { return nil }
            safety = b
        } else {
            safety = false
        }
        if let rawDate = dict["date"] {
            guard cleanText(rawDate, limit: 20) != nil else { return nil }
        }
        guard let rawFixed = dict["fixed"] as? [Any],
              (1...UpdateConstants.maxFixedLines).contains(rawFixed.count) else { return nil }
        var fixed: [String] = []
        for item in rawFixed {
            guard let line = cleanText(item, limit: UpdateConstants.maxLineChars) else { return nil }
            fixed.append(line)
        }
        var help: UpdateHelpNotice?
        if let rawHelp = dict["help"], !(rawHelp is NSNull) {
            guard let parsed = cleanHelp(rawHelp) else { return nil }
            help = parsed
        }
        return UpdateFeed(
            schema: 1,
            serial: serial,
            latest: latest,
            safety: safety,
            fixed: fixed,
            rolloutPercent: rollout,
            help: help
        )
    }

    /// Parses raw UTF-8 JSON bytes (<= 4 KB) with rollback protection (`serial > state.serial`).
    public static func parseFeed(_ raw: Data, state: UpdateState) -> UpdateFeed? {
        guard raw.count <= UpdateConstants.maxFeedBytes,
              let obj = try? JSONSerialization.jsonObject(with: raw) else { return nil }
        return validateFeed(obj, minSerial: state.serial)
    }

    public static func defaultStateURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        let base: URL
        if let local = environment["LOCALAPPDATA"], !local.isEmpty {
            base = URL(fileURLWithPath: local)
        } else {
            base = FileManager.default.homeDirectoryForCurrentUser
        }
        return base.appendingPathComponent("ShramkoGogglesLink", isDirectory: true)
            .appendingPathComponent("update-check.json")
    }

    public static func loadState(from url: URL) -> UpdateState {
        guard let data = try? Data(contentsOf: url),
              data.count <= UpdateConstants.maxStateBytes,
              var decoded = try? JSONDecoder().decode(UpdateState.self, from: data) else {
            return .fresh()
        }
        decoded.bucket = max(0, min(99, decoded.bucket))
        decoded.serial = max(0, decoded.serial)
        if let f = decoded.feed {
            let reEncoded = (try? JSONEncoder().encode(f))
            let obj = reEncoded.flatMap { try? JSONSerialization.jsonObject(with: $0) }
            decoded.feed = obj.flatMap { validateFeed($0, minSerial: 0) }
        }
        decoded.updatedShown = Array(decoded.updatedShown.suffix(UpdateConstants.maxRecords))
        decoded.helpShown = Array(decoded.helpShown.suffix(UpdateConstants.maxRecords))
        return decoded
    }

    public static func saveState(_ state: UpdateState, to url: URL) throws {
        var trimmed = state
        trimmed.updatedShown = Array(trimmed.updatedShown.suffix(UpdateConstants.maxRecords))
        trimmed.helpShown = Array(trimmed.helpShown.suffix(UpdateConstants.maxRecords))
        if trimmed.noticeDay.count > UpdateConstants.maxRecords {
            let keptKeys = Array(trimmed.noticeDay.keys.sorted().suffix(UpdateConstants.maxRecords))
            trimmed.noticeDay = Dictionary(uniqueKeysWithValues: keptKeys.compactMap { k in
                trimmed.noticeDay[k].map { (k, $0) }
            })
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(trimmed)
        try SupportAtomicFile.write(data, to: url)
    }

    public static func checkDue(state: UpdateState, now: Double = Date().timeIntervalSince1970) -> Bool {
        let day = 24.0 * 3600.0
        let failBackoff = 6.0 * 3600.0
        if state.lastOK > now + day || state.lastFail > now + day { return true }
        if state.lastOK > 0 && now - state.lastOK < day { return false }
        if state.lastFail > 0 && now - state.lastFail < failBackoff { return false }
        return true
    }

    public static func currentOSLabel() -> String {
        #if os(Windows)
        return "windows"
        #elseif os(macOS)
        return "mac"
        #elseif os(Linux)
        return "linux"
        #else
        return "unknown"
        #endif
    }

    public static func isSwitchedOff(
        arguments: [String] = CommandLine.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        arguments.contains(UpdateConstants.offFlag)
            || environment[UpdateConstants.offEnv]?.trimmingCharacters(in: .whitespacesAndNewlines) == "1"
    }

    private static func helpMatches(_ help: UpdateHelpNotice, version: String, osName: String, model: String?) -> Bool {
        if let below = help.below, !isNewer(below, than: version) { return false }
        if let osList = help.os, !osList.contains(where: { $0.lowercased() == osName.lowercased() }) { return false }
        if let models = help.models {
            guard let model, models.contains(where: { $0.lowercased() == model.lowercased() }) else { return false }
        }
        return true
    }

    /// Computes lines to display at startup from a cached feed and mutates `state` accordingly.
    public static func decide(
        feed: UpdateFeed?,
        state: inout UpdateState,
        version: String,
        osName: String = currentOSLabel(),
        page: String = UpdateConstants.defaultPage,
        now: Double = Date().timeIntervalSince1970
    ) -> UpdateDecision {
        guard let feed, versionTuple(version) != nil else {
            return UpdateDecision(lines: [], isSafetyWarning: false, latestVersion: nil)
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let today = formatter.string(from: Date(timeIntervalSince1970: now))
        let fixedBlock = feed.fixed.map { "  - \($0)" }.joined(separator: "\n")

        var lines: [String] = []
        var isSafety = false

        if isNewer(feed.latest, than: version) {
            if state.bucket < feed.rolloutPercent {
                if feed.safety {
                    isSafety = true
                    lines += [
                        "Version \(feed.latest) fixes a goggles-safety problem (you have \(version)). Please install it before you use the goggles with this program again: \(page)",
                        "What was fixed:",
                    ] + fixedBlock.split(separator: "\n").map(String.init)
                } else if state.noticeDay[feed.latest] != today {
                    lines += [
                        "A newer version, \(feed.latest), is out (you have \(version)). What was fixed:",
                    ] + fixedBlock.split(separator: "\n").map(String.init) + [
                        "Download it when convenient: \(page)",
                    ]
                    state.noticeDay[feed.latest] = today
                }
            }
        } else if feed.latest == version && !state.updatedShown.contains(version) {
            lines += ["Updated to \(version). What was fixed:"]
                + fixedBlock.split(separator: "\n").map(String.init)
            state.updatedShown.append(version)
        }

        if let help = feed.help {
            let key = "\(help.id)|\(version)"
            if !state.helpShown.contains(key) && helpMatches(help, version: version, osName: osName, model: state.model) {
                lines.append("\(help.text) \(help.url)")
                state.helpShown.append(key)
            }
        }

        return UpdateDecision(lines: lines, isSafetyWarning: isSafety, latestVersion: feed.latest)
    }

    /// Performs one bounded update feed refresh using `fetch` (default: `URLSession` with 5s timeout).
    @discardableResult
    public static func checkOnce(
        urls: [String] = UpdateConstants.feedURLs,
        stateURL: URL = defaultStateURL(),
        force: Bool = false,
        now: Double = Date().timeIntervalSince1970,
        fetch: ((String, String?) throws -> UpdateFetchResponse)? = nil,
        log: (String) -> Void = { _ in }
    ) -> String {
        var state = loadState(from: stateURL)
        if !force && !checkDue(state: state, now: now) {
            return "not-due"
        }
        let fetcher = fetch ?? defaultHTTPFetch
        var reasons: [String] = []
        for url in urls {
            do {
                let resp = try fetcher(url, state.etags[url])
                if resp.statusCode == 304 {
                    state.lastOK = now
                    try? saveState(state, to: stateURL)
                    return "not-modified"
                }
                guard resp.statusCode == 200 else {
                    reasons.append("HTTP \(resp.statusCode)")
                    continue
                }
                if let feed = parseFeed(resp.body, state: state) {
                    state.feed = feed
                    state.serial = max(state.serial, feed.serial)
                    if let etag = resp.etag, etag.count <= 200 {
                        state.etags[url] = etag
                    }
                    state.lastOK = now
                    try? saveState(state, to: stateURL)
                    return "updated"
                } else {
                    reasons.append("invalid-or-older-feed")
                }
            } catch {
                reasons.append("\(error)")
            }
        }
        state.lastFail = now
        try? saveState(state, to: stateURL)
        log("update check: failed (\(reasons.joined(separator: "; "))); cache kept")
        return "failed"
    }

    private static func defaultHTTPFetch(urlString: String, etag: String?) throws -> UpdateFetchResponse {
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "UpdateChecker", code: 1, userInfo: [NSLocalizedDescriptionKey: "invalid URL"])
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: UpdateConstants.timeoutSeconds)
        request.setValue(UpdateConstants.userAgent, forHTTPHeaderField: "User-Agent")
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let sem = DispatchSemaphore(value: 0)
        let box = SendableResultBox()
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            box.store(data: data, response: response, error: error)
            sem.signal()
        }
        task.resume()
        if sem.wait(timeout: .now() + UpdateConstants.timeoutSeconds + 1.0) == .timedOut {
            task.cancel()
            throw NSError(domain: "UpdateChecker", code: 2, userInfo: [NSLocalizedDescriptionKey: "timed out"])
        }
        return try box.take()
    }
}

private final class SendableResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<UpdateFetchResponse, Error> = .failure(
        NSError(domain: "UpdateChecker", code: 3, userInfo: [NSLocalizedDescriptionKey: "no response"])
    )

    func store(data: Data?, response: URLResponse?, error: Error?) {
        lock.withLock {
            if let error {
                result = .failure(error)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                result = .failure(NSError(domain: "UpdateChecker", code: 4, userInfo: [NSLocalizedDescriptionKey: "non-HTTP response"]))
                return
            }
            let body = data ?? Data()
            if body.count > UpdateConstants.maxFeedBytes {
                result = .failure(NSError(domain: "UpdateChecker", code: 5, userInfo: [NSLocalizedDescriptionKey: "feed exceeds 4 KB"]))
                return
            }
            let etag = http.value(forHTTPHeaderField: "ETag")
            result = .success(UpdateFetchResponse(statusCode: http.statusCode, body: body, etag: etag))
        }
    }

    func take() throws -> UpdateFetchResponse {
        try lock.withLock { try result.get() }
    }
}

// MARK: - Cross-Platform Atomic File Replacement

enum SupportAtomicFile {
    static func write(_ data: Data, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        try data.write(to: tmp)
        do {
            #if os(Windows)
            let ok: Bool = tmp.withUnsafeFileSystemRepresentation { src in
                url.withUnsafeFileSystemRepresentation { dst in
                    guard let src, let dst else { return false }
                    let sW = Array(String(cString: src).utf16) + [0]
                    let dW = Array(String(cString: dst).utf16) + [0]
                    return MoveFileExW(sW, dW, DWORD(MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH))
                }
            }
            guard ok else {
                throw NSError(domain: "SupportAtomicFile", code: 1, userInfo: [NSLocalizedDescriptionKey: "MoveFileExW failed"])
            }
            #else
            let rc: Int32 = tmp.withUnsafeFileSystemRepresentation { src in
                url.withUnsafeFileSystemRepresentation { dst in
                    guard let src, let dst else { return -1 }
                    return rename(src, dst)
                }
            }
            if rc != 0 {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            #endif
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
    }
}
