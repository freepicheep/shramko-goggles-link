// Privacy-first problem report sanitizer, preview generator (SHA-256), and stored-ZIP exporter.
// Ported from orchestrator/feedback.py. Nothing leaves this PC without explicit user review.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum ReportGroup: Int, CaseIterable, Hashable, Codable, Sendable {
    case runLog = 1
    case pcHardware = 2
    case gogglesState = 3
    case foregroundApp = 4
    case userNote = 5

    public var title: String {
        switch self {
        case .runLog: "Run log and picture timeline"
        case .pcHardware: "PC: OS, graphics, monitors, USB"
        case .gogglesState: "Goggles: model, firmware, state at the end"
        case .foregroundApp: "Program in front when the picture stopped"
        case .userNote: "A note or an e-mail"
        }
    }

    /// Groups 1-3 are technical and masked; groups 4 and 5 are NEVER pre-ticked.
    public static let defaultTicked: Set<ReportGroup> = [.runLog, .pcHardware, .gogglesState]
}

/// Per-report salted sanitizer: masks usernames, hostnames, IPs, MACs, emails, paths, and unknown GUIDs.
/// The salt lives only in memory for this report and is never stored or transmitted.
public struct ReportSanitizer: Sendable {
    public static let stopWords: Set<String> = [
        "user", "users", "admin", "administrator", "owner", "goggles", "goggles3", "stream", "streaming",
        "mark", "marks", "receiver", "bridge", "watchdog", "windows", "system", "service", "default",
        "guest", "public", "test", "home", "local", "desktop", "laptop", "pc", "computer", "nvidia",
        "intel", "amd", "radeon", "geforce", "video", "picture", "screen", "display", "monitor",
        "shramko", "link", "problem", "error", "report", "dji",
    ]

    public static let allowedGUIDs: Set<String> = [
        "{5C1B7A0E-3B6D-4E0A-9C55-6A7B0D2E9F31}",
        "{F72FE0D4-CBCB-407D-8814-9ED673D0DD6B}",
        "{88BAE032-5A81-49F0-BC3D-A4FF138216D6}",
    ]

    private let salt: [UInt8]
    private let username: String?
    private let hostname: String?
    private let extraSecrets: [String]

    public init(
        username: String? = NSUserName(),
        hostname: String? = ProcessInfo.processInfo.hostName,
        extraSecrets: [String] = [],
        salt: [UInt8]? = nil
    ) {
        self.salt = salt ?? (0..<16).map { _ in UInt8.random(in: 0...255) }
        self.username = username
        self.hostname = hostname
        self.extraSecrets = extraSecrets
    }

    /// Deterministic salted 8-hex-char tag for this report instance.
    public func tag(_ value: String, prefix: String = "id") -> String {
        var input = Data(salt)
        input.append(Data(value.utf8))
        let digest = SHA256.hash(data: input)
        let hex = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        return "<\(prefix)-\(hex)>"
    }

    public func sanitize(_ raw: String) -> String {
        var text = raw

        // 1. Explicit secrets (e.g. device serials)
        for secret in extraSecrets where secret.count >= 4 {
            text = text.replacingOccurrences(of: secret, with: tag(secret, prefix: "sec"))
        }

        // 2. Home / Users paths (macOS /Users/<name>, Linux /home/<name>, Windows C:\Users\<name>)
        text = replaceRegex(text, pattern: #"(/Users/|/home/|(?i)[A-Z]:\\Users\\)([^/\\\s"':]+)"#) { m in
            guard m.count >= 3 else { return m[0] }
            return "\(m[1])\(tag(m[2], prefix: "user"))"
        }

        // 3. E-mail addresses
        text = replaceRegex(text, pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#) { m in
            tag(m[0].lowercased(), prefix: "email")
        }

        // 4. MAC addresses
        text = replaceRegex(text, pattern: #"\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b"#) { m in
            tag(m[0].lowercased(), prefix: "mac")
        }

        // 5. Non-loopback IPv4 addresses
        text = replaceRegex(text, pattern: #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#) { m in
            let ip = m[0]
            if ip == "127.0.0.1" || ip == "0.0.0.0" { return ip }
            return tag(ip, prefix: "ip")
        }

        // 6. Non-allowlisted GUIDs
        text = replaceRegex(text, pattern: #"\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}\}"#) { m in
            let upper = m[0].uppercased()
            return Self.allowedGUIDs.contains(upper) ? m[0] : tag(upper, prefix: "guid")
        }

        // 7. 1.8.1 serial-number masking (review 3ef20ed0 & aba57bae):
        //    adb devices -l space-padded serials (never HH:MM:SS timestamps), adb -s <serial>,
        //    serialno= / [ro.boot.serialno]: [...], and standalone 13-20 char lowercase hex serials
        //    (preserving hashes right after sha256/commit/hash labels).
        let adbStates = "device|offline|unauthorized|authorizing|connecting|connected|disconnected|no permissions|recovery|rescue|sideload|bootloader|host|unknown"
        text = replaceRegex(text, pattern: #"(?m)^([ \t]*)(?!\d{1,2}:\d{2}:\d{2}(?:[.,]\d+)?(?:\s|$))((?=\S*\d)\S{6,})([ \t]+(?:"# + adbStates + #")\b)"#) { m in
            guard m.count >= 4 else { return m[0] }
            return "\(m[1])\(tag(m[2], prefix: "serial"))\(m[3])"
        }
        text = replaceRegex(text, pattern: #"(?i)(\bserial(?:no|_?number| number)?\]?[ \t]*[=:][ \t]*\[?)([A-Za-z0-9]{6,32})(?![A-Za-z0-9])"#) { m in
            guard m.count >= 3 else { return m[0] }
            return "\(m[1])\(tag(m[2], prefix: "serial"))"
        }
        text = replaceRegex(text, pattern: #"(?i)(\badb(?:\.exe)?["']?(?:[ \t]*,[ \t]*["']?|[ \t]+)-s["']?(?:[ \t]*,[ \t]*["']?|[ \t]+))((?=\S*\d)[A-Za-z0-9._:-]{6,})"#) { m in
            guard m.count >= 3 else { return m[0] }
            return "\(m[1])\(tag(m[2], prefix: "serial"))"
        }
        // Standalone 13-20 char lowercase hex serials, excluding hashes preceded by sha256/commit/hash labels
        if let hexRegex = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9_:-])(?=[0-9a-f]*[a-f])(?=[0-9a-f]*\d)[0-9a-f]{13,20}(?![A-Za-z0-9_:-])"#),
           let labelRegex = try? NSRegularExpression(pattern: #"(?i)\b(?:sha(?:1|224|256|384|512)?(?:sum)?|md5(?:sum)?|hash|digest|commit|head|rev(?:ision)?)\b[ \t]*[:=]?[ \t]*$"#) {
            let ns = text as NSString
            let matches = hexRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            var result = text
            for match in matches.reversed() {
                let loc = match.range.location
                let prefixStart = max(0, loc - 24)
                let prefix = ns.substring(with: NSRange(location: prefixStart, length: loc - prefixStart))
                if labelRegex.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)) != nil {
                    continue
                }
                let matched = ns.substring(with: match.range)
                if let range = Range(match.range, in: result) {
                    result.replaceSubrange(range, with: tag(matched, prefix: "serial"))
                }
            }
            text = result
        }

        // 8. Username & hostname whole-word masking (respecting stopWords)
        for (rawWord, prefix) in [(username, "user"), (hostname, "host")] {
            guard let word = rawWord?.trimmingCharacters(in: .whitespacesAndNewlines),
                  word.count >= 3,
                  !Self.stopWords.contains(word.lowercased()) else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: word)
            text = replaceRegex(text, pattern: "(?i)\\b\(escaped)\\b") { _ in
                tag(word.lowercased(), prefix: prefix)
            }
        }

        return text
    }

    private func replaceRegex(_ input: String, pattern: String, transform: ([String]) -> String) -> String {
        guard let rx = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        let matches = rx.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }
        var out = ""
        var cursor = 0
        for match in matches {
            let r = match.range
            if r.location > cursor {
                out += ns.substring(with: NSRange(location: cursor, length: r.location - cursor))
            }
            var groups: [String] = []
            for i in 0..<match.numberOfRanges {
                let gr = match.range(at: i)
                groups.append(gr.location == NSNotFound ? "" : ns.substring(with: gr))
            }
            out += transform(groups)
            cursor = r.location + r.length
        }
        if cursor < ns.length {
            out += ns.substring(from: cursor)
        }
        return out
    }
}

public struct ProblemReportInput: Equatable, Sendable {
    public var appVersion: String
    public var trigger: String
    public var includedGroups: Set<ReportGroup>
    public var runLog: String
    public var pcSummary: String
    public var gogglesSummary: String
    public var foregroundApp: String
    public var note: String
    public var contactEmail: String

    public init(
        appVersion: String,
        trigger: String = "user",
        includedGroups: Set<ReportGroup> = ReportGroup.defaultTicked,
        runLog: String = "",
        pcSummary: String = "",
        gogglesSummary: String = "",
        foregroundApp: String = "",
        note: String = "",
        contactEmail: String = ""
    ) {
        self.appVersion = appVersion
        self.trigger = trigger
        self.includedGroups = includedGroups
        self.runLog = runLog
        self.pcSummary = pcSummary
        self.gogglesSummary = gogglesSummary
        self.foregroundApp = foregroundApp
        self.note = note
        self.contactEmail = contactEmail
    }
}

public struct ProblemReportPreview: Equatable, Sendable {
    public let text: String
    public let sha256: String
    public let byteCount: Int

    public init(text: String, sha256: String, byteCount: Int) {
        self.text = text
        self.sha256 = sha256
        self.byteCount = byteCount
    }
}

public enum ProblemReportBuilder {
    public static let maxNoteChars = 2000
    public static let maxContactChars = 200

    public static func isValidContact(_ email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        guard trimmed.count <= maxContactChars else { return false }
        let parts = trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasPrefix("."), !parts[1].hasSuffix(".") else {
            return false
        }
        return !trimmed.contains(" ") && !trimmed.contains("\n") && !trimmed.contains("\r")
    }

    public static func buildPreview(
        input: ProblemReportInput,
        sanitizer: ReportSanitizer = ReportSanitizer(),
        timestamp: String = ISO8601DateFormatter().string(from: Date())
    ) -> ProblemReportPreview {
        var sections: [String] = []
        sections.append("Shramko Goggles Link \(input.appVersion) — Problem Report")
        sections.append("Generated: \(timestamp)")
        sections.append("Trigger: \(input.trigger)")
        let groupNums = input.includedGroups.map(\.rawValue).sorted().map(String.init).joined(separator: ", ")
        sections.append("Included groups: [\(groupNums)]")
        sections.append("")

        if input.includedGroups.contains(.runLog) {
            sections.append("=== Group 1: \(ReportGroup.runLog.title) ===")
            let clipped = String(input.runLog.suffix(200_000))
            sections.append(sanitizer.sanitize(clipped.isEmpty ? "(empty)" : clipped))
            sections.append("")
        }
        if input.includedGroups.contains(.pcHardware) {
            sections.append("=== Group 2: \(ReportGroup.pcHardware.title) ===")
            sections.append(sanitizer.sanitize(input.pcSummary.isEmpty ? "(not collected)" : input.pcSummary))
            sections.append("")
        }
        if input.includedGroups.contains(.gogglesState) {
            sections.append("=== Group 3: \(ReportGroup.gogglesState.title) ===")
            sections.append(sanitizer.sanitize(input.gogglesSummary.isEmpty ? "(not collected)" : input.gogglesSummary))
            sections.append("")
        }
        if input.includedGroups.contains(.foregroundApp) {
            sections.append("=== Group 4: \(ReportGroup.foregroundApp.title) ===")
            sections.append(sanitizer.sanitize(input.foregroundApp.isEmpty ? "(not collected)" : input.foregroundApp))
            sections.append("")
        }
        if input.includedGroups.contains(.userNote) {
            sections.append("=== Group 5: \(ReportGroup.userNote.title) ===")
            let note = String(input.note.prefix(maxNoteChars))
            sections.append("Note: \(note.isEmpty ? "(none)" : note)")
            let email = String(input.contactEmail.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxContactChars))
            sections.append("Contact: \(email.isEmpty ? "(none)" : email)")
            sections.append("")
        }

        let body = sections.joined(separator: "\n")
        let data = Data(body.utf8)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return ProblemReportPreview(text: body, sha256: digest, byteCount: data.count)
    }

    public static func writePreview(_ preview: ProblemReportPreview, to url: URL) throws {
        try SupportAtomicFile.write(Data(preview.text.utf8), to: url)
    }

    /// Exports a standard ZIP archive (store method, valid CRC-32) containing `report.txt` and `SHA256.txt`
    /// with zero external `zip` binary dependencies across macOS, Windows, and Linux.
    public static func writeZipArchive(_ preview: ProblemReportPreview, to url: URL) throws {
        let entries: [(name: String, data: Data)] = [
            ("report.txt", Data(preview.text.utf8)),
            ("SHA256.txt", Data("\(preview.sha256)  report.txt\n".utf8)),
        ]
        let zipData = StoredZipWriter.archive(entries: entries)
        try SupportAtomicFile.write(zipData, to: url)
    }
}

// MARK: - Pure Swift Stored-ZIP Writer (PKZIP 2.0, zero external dependencies)

enum StoredZipWriter {
    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in data {
            c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8)
        }
        return c ^ 0xFFFF_FFFF
    }

    private static func appendLE16(_ out: inout Data, _ v: UInt16) {
        out.append(UInt8(v & 0xFF))
        out.append(UInt8(v >> 8))
    }

    private static func appendLE32(_ out: inout Data, _ v: UInt32) {
        out.append(UInt8(v & 0xFF))
        out.append(UInt8((v >> 8) & 0xFF))
        out.append(UInt8((v >> 16) & 0xFF))
        out.append(UInt8((v >> 24) & 0xFF))
    }

    static func archive(entries: [(name: String, data: Data)]) -> Data {
        var out = Data()
        var central = Data()
        for entry in entries {
            let nameBytes = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let offset = UInt32(out.count)

            // Local file header
            appendLE32(&out, 0x0403_4B50)
            appendLE16(&out, 20) // version needed
            appendLE16(&out, 0)  // flags
            appendLE16(&out, 0)  // compression = store
            appendLE16(&out, 0)  // mod time
            appendLE16(&out, 0)  // mod date
            appendLE32(&out, crc)
            appendLE32(&out, size)
            appendLE32(&out, size)
            appendLE16(&out, UInt16(nameBytes.count))
            appendLE16(&out, 0) // extra len
            out.append(nameBytes)
            out.append(entry.data)

            // Central directory header
            appendLE32(&central, 0x0201_4B50)
            appendLE16(&central, 20)
            appendLE16(&central, 20)
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE32(&central, crc)
            appendLE32(&central, size)
            appendLE32(&central, size)
            appendLE16(&central, UInt16(nameBytes.count))
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE16(&central, 0)
            appendLE32(&central, 0)
            appendLE32(&central, offset)
            central.append(nameBytes)
        }
        let cdOffset = UInt32(out.count)
        let cdSize = UInt32(central.count)
        out.append(central)

        // End of central directory
        appendLE32(&out, 0x0605_4B50)
        appendLE16(&out, 0)
        appendLE16(&out, 0)
        appendLE16(&out, UInt16(entries.count))
        appendLE16(&out, UInt16(entries.count))
        appendLE32(&out, cdSize)
        appendLE32(&out, cdOffset)
        appendLE16(&out, 0)
        return out
    }
}
