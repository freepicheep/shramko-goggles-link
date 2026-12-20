// Strictly read-only DJI Goggles N3 readiness checker and diagnostic report.
// Ported from orchestrator/n3_report.py and orchestrator/n3_check.py.
// NEVER sends DUML, NEVER activates service mode, NEVER writes to the goggles.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public enum N3Verdict: String, Equatable, Sendable {
    case sameAsGoggles3 = "same as Goggles 3"
    case differs = "differs"
    case unknown = "unknown"
}

public struct N3CheckSpec: Equatable, Sendable {
    public let key: String
    public let step: String
    public let command: String
}

public struct N3CheckResult: Equatable, Sendable {
    public let spec: N3CheckSpec
    public let verdict: N3Verdict
    public let rawLine: String
}

/// Read-only shell interface injected by callers (wraps adb shell on an already-open N3 session).
public protocol N3ReadOnlyShell: Sendable {
    func runReadOnly(_ command: String) -> String
}

public enum N3Diagnostics {
    public static let g3Product = "e3t_zv902"
    public static let n3Code = "zv300"
    public static let n3Product = "e3t_zv300"
    public static let diagnosticPort: UInt16 = 4444
    public static let hosts = ["192.168.60.2", "192.168.60.1", "192.168.42.1", "192.168.137.1"]

    // MARK: - 1.8.1 N3 Firmware Gate (bug B-063) & One-Button N3 Analog Preflight

    /// Only firmwares with a confirmed-picture report: every other firmware (and empty/unknown) is refused BEFORE USB.
    public static let allowedPictureFirmwares: [String] = ["01.00.0400", "01.00.0900"]
    public static let analogOneButtonFirmware = "01.00.0900"
    public static let analogOneButtonIncremental = "29024"
    public static let downgradeFromBuild = 1000
    public static let firmwareGateDoc = "docs/n3-firmware.md"

    public static let downgradeText = """
    On 01.00.1000 and newer DJI closed the way in. A one-time downgrade to 01.00.0900 in \
    DJI Assistant 2 is your own step: this program never changes the goggles' firmware \
    and does not start that downgrade. Nothing was changed on the goggles.
    """

    /// Normalizes `01.00.09.00` or `01.00.0900` to `01.00.0900`, or nil when not a DJI 01.00.xxxx version.
    public static func canonicalFirmware(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let digits = raw.filter(\.isNumber)
        guard digits.count == 8, digits.hasPrefix("0100") else { return nil }
        let tail = String(digits.dropFirst(4))
        return "01.00.\(tail)"
    }

    public static func buildNumber(_ raw: String?) -> Int? {
        guard let canon = canonicalFirmware(raw) else { return nil }
        return Int(canon.suffix(4))
    }

    public static func needsDowngrade(_ raw: String?) -> Bool {
        guard let n = buildNumber(raw) else { return false }
        return n >= downgradeFromBuild
    }

    public static func isPictureFirmwareAllowed(_ raw: String?) -> Bool {
        guard let canon = canonicalFirmware(raw) else { return false }
        return allowedPictureFirmwares.contains(canon)
    }

    /// Returns nil when experimental N3 picture may touch USB on `firmware`; otherwise a refusal string (bug B-063).
    public static func pictureGateRefusal(firmware: String?) -> String? {
        let allowed = allowedPictureFirmwares.joined(separator: ", ")
        guard let fw = firmware?.trimmingCharacters(in: .whitespacesAndNewlines), !fw.isEmpty else {
            return "The experimental N3 picture needs your firmware number first, so it is not tried on " +
                "a firmware where it crashed Windows for a user. Find it in the goggles (Settings > About) " +
                "or in DJI Assistant 2, then run again with that number (--n3-firmware=01.00.0900). " +
                "It runs only on \(allowed). See \(firmwareGateDoc)"
        }
        if isPictureFirmwareAllowed(fw) { return nil }
        let base = "The experimental N3 picture is refused on firmware \(fw): it blue-screened Windows for a " +
            "user on 01.00.1100 (bug B-063) and nobody has confirmed it is safe on this firmware. " +
            "It runs only on \(allowed), where a user got the picture. See \(firmwareGateDoc)"
        return needsDowngrade(fw) ? "\(base) \(downgradeText)" : base
    }

    /// Returns nil ONLY for `01.00.0900` (the one firmware where `--experimental-n3-analog` may touch USB).
    public static func analogOneButtonRefusal(firmware: String?) -> String? {
        guard let fw = firmware?.trimmingCharacters(in: .whitespacesAndNewlines), !fw.isEmpty else {
            return "The one-button N3 analog Try needs your firmware number first (--n3-firmware=01.00.0900). " +
                "It runs only on \(analogOneButtonFirmware). See \(firmwareGateDoc)"
        }
        if canonicalFirmware(fw) == analogOneButtonFirmware { return nil }
        if needsDowngrade(fw) {
            return "N3 firmware \(fw) is refused for one-button analog Try. \(downgradeText)"
        }
        return "The one-button N3 analog Try runs only on firmware \(analogOneButtonFirmware) (got \(fw)). " +
            "Nothing was changed on the goggles. See \(firmwareGateDoc)"
    }

    public static let readOnlyVerbs: Set<String> = [
        "getprop", "getenforce", "mount", "df", "ls", "ps", "uname", "cat", "id", "sha256sum",
    ]

    public static let forbiddenMetachars: Set<Character> = Set("|;&<>`$(){}[]*?!~\\'\"#=\n\r\t")

    public static let ourFiles: [String] = [
        "/vendor/natartos/natartos_loader.so",
        "/vendor/natartos/mods/hook_overlay.so",
        "/vendor/natartos/mods/hook_menu.so",
        "/vendor/natartos/mods/mod_zuim_eyepiece.so",
        "/vendor/natartos/apps/eyepiece/eyepiece_bridge",
        "/vendor/natartos/inject.sh",
        "/data/local/tmp/natartos_watchdog.sh",
    ]

    public static let consentText = """
    Experimental N3 readiness report: this program opens nothing on a DJI Goggles N3 and works only when the \
    owner has already opened adb on the goggles themselves; DJI Goggles N3 is not supported by this program. \
    It only reads, over the adb connection that is already open: system properties (getprop), the SELinux state, \
    the mount table, free space, a few fixed folders and files, the process list, the kernel and CPU type, and \
    whether files of this program are on the goggles. Every command comes from a fixed read-only list. Nothing \
    is written to the goggles, nothing is installed, nothing is switched on or off.
    """

    public static let manualInstructions = """
    The same read-only facts can be collected by hand in the diagnostic session:
      the model name   ->  getprop ro.product.device
      the SELinux line ->  getenforce
      the vendor line  ->  mount   (the line that names /vendor)
      free space       ->  df -k /vendor   and   df -k /data/local/tmp
    """

    public static let checks: [N3CheckSpec] = [
        N3CheckSpec(key: "product", step: "Device identity", command: "getprop ro.product.device"),
        N3CheckSpec(key: "abi", step: "CPU ABI", command: "getprop ro.product.cpu.abi"),
        N3CheckSpec(key: "uname", step: "Kernel & arch", command: "uname -a"),
        N3CheckSpec(key: "cpuinfo", step: "CPU info", command: "cat /proc/cpuinfo"),
        N3CheckSpec(key: "getenforce", step: "SELinux state", command: "getenforce"),
        N3CheckSpec(key: "enforce_file", step: "SELinux sysfs", command: "cat /sys/fs/selinux/enforce"),
        N3CheckSpec(key: "uid", step: "Shell identity", command: "id"),
        N3CheckSpec(key: "glasses_svc", step: "dji_glasses service", command: "getprop init.svc.dji_glasses"),
        N3CheckSpec(key: "glasses_ps", step: "dji_glasses process", command: "ps -A"),
        N3CheckSpec(key: "mount", step: "/vendor mount", command: "mount"),
        N3CheckSpec(key: "df_vendor", step: "Free space /vendor", command: "df -k /vendor"),
        N3CheckSpec(key: "df_tmp", step: "Free space /data/local/tmp", command: "df -k /data/local/tmp"),
        N3CheckSpec(key: "dev_mem", step: "/dev/mem device", command: "ls -la /dev/mem"),
        N3CheckSpec(key: "iomem", step: "Kernel memory map", command: "cat /proc/iomem"),
        N3CheckSpec(key: "our_files", step: "Existing receiver files", command: "ls -la " + ourFiles.joined(separator: " ")),
    ]

    private static let allowedCommandSet: Set<String> = Set(checks.map(\.command))

    private static let verbArgPatterns: [String: String] = [
        "getprop": #"^([A-Za-z0-9._-]+)?$"#,
        "getenforce": #"^$"#,
        "mount": #"^$"#,
        "df": #"^-k( /[A-Za-z0-9._/-]+)+$"#,
        "ls": #"^-la?d?( /[A-Za-z0-9._/-]+)+$"#,
        "ps": #"^-A$"#,
        "uname": #"^-a$"#,
        "cat": #"^(/proc/[a-z/]+|/sys/fs/selinux/enforce)$"#,
        "id": #"^$"#,
    ]

    /// Returns `[]` ONLY when `command` passes every read-only whitelist check; non-empty list means REFUSED.
    public static func commandProblems(_ command: String) -> [String] {
        var problems: [String] = []
        let badChars = Set(command.filter { forbiddenMetachars.contains($0) }).sorted()
        for ch in badChars {
            problems.append("metacharacter '\(ch)'")
        }
        let trimmed = command.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        let verb = parts.first.map(String.init) ?? ""
        let rest = parts.count > 1 ? String(parts[1]) : ""

        if !readOnlyVerbs.contains(verb) {
            problems.append("verb '\(verb)' is not read-only")
        } else if verb == "sha256sum" {
            let paths = rest.split(separator: " ").map(String.init)
            if paths.isEmpty || !paths.allSatisfy({ ourFiles.contains($0) }) {
                problems.append("arguments '\(rest)' not allowed for sha256sum")
            }
        } else if let pat = verbArgPatterns[verb] {
            let matches = (try? NSRegularExpression(pattern: pat))
                .map { $0.firstMatch(in: rest, range: NSRange(location: 0, length: (rest as NSString).length)) != nil } ?? false
            if !matches {
                problems.append("arguments '\(rest)' not allowed for \(verb)")
            }
        }

        if !allowedCommandSet.contains(trimmed) {
            problems.append("not a command of the CHECKS table")
        }
        return problems
    }

    public static func readinessNote(rndisPresent: Bool?, hostReachable: String?) -> String {
        if rndisPresent == false {
            return "A DJI Goggles N3 is on USB, but the preparation network adapter is not active on this PC yet. Nothing was read or changed."
        }
        if let host = hostReachable, !host.isEmpty {
            return "The goggles answer on \(host):\(diagnosticPort), but local adb does not list them yet. Nothing was read and nothing was sent."
        }
        if rndisPresent == true {
            return "The preparation adapter is on this PC, but the goggles are not answering on port \(diagnosticPort) yet. Nothing was read or changed."
        }
        return "A DJI Goggles N3 is on USB, but readiness could not be determined, so nothing was read."
    }

    private static func firstLine(_ out: String) -> String {
        for raw in out.split(whereSeparator: \.isNewline) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return String(trimmed.prefix(200)) }
        }
        return "(no answer)"
    }

    public static func judge(_ spec: N3CheckSpec, output: String) -> N3CheckResult {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty && spec.command != "cat /proc/iomem" {
            return N3CheckResult(spec: spec, verdict: .unknown, rawLine: "read failed: empty answer")
        }
        let line = firstLine(output)
        switch spec.key {
        case "product":
            return N3CheckResult(spec: spec, verdict: line == g3Product ? .sameAsGoggles3 : .differs, rawLine: line)
        case "abi":
            return N3CheckResult(spec: spec, verdict: line == "arm64-v8a" ? .sameAsGoggles3 : .differs, rawLine: line)
        case "uname":
            return N3CheckResult(spec: spec, verdict: line.contains("aarch64") ? .sameAsGoggles3 : .differs, rawLine: line)
        case "getenforce":
            let low = line.lowercased()
            let v: N3Verdict = low == "enforcing" ? .sameAsGoggles3 : (low == "permissive" ? .differs : .unknown)
            return N3CheckResult(spec: spec, verdict: v, rawLine: line)
        case "enforce_file":
            let v: N3Verdict = line == "1" ? .sameAsGoggles3 : (line == "0" ? .differs : .unknown)
            return N3CheckResult(spec: spec, verdict: v, rawLine: line)
        case "uid":
            let v: N3Verdict = line.contains("uid=0") ? .sameAsGoggles3 : (line.contains("uid=") ? .differs : .unknown)
            return N3CheckResult(spec: spec, verdict: v, rawLine: line)
        case "glasses_svc":
            let v: N3Verdict = line == "running" ? .sameAsGoggles3 : (line == "stopped" ? .differs : .unknown)
            return N3CheckResult(spec: spec, verdict: v, rawLine: line)
        case "glasses_ps":
            if let hit = output.split(whereSeparator: \.isNewline).first(where: { $0.contains("dji_glasses") }) {
                return N3CheckResult(spec: spec, verdict: .sameAsGoggles3, rawLine: String(hit.trimmingCharacters(in: .whitespaces).prefix(200)))
            }
            return N3CheckResult(spec: spec, verdict: .differs, rawLine: "(no dji_glasses process)")
        case "mount":
            if let hit = output.split(whereSeparator: \.isNewline).first(where: { $0.contains(" /vendor ") }) {
                return N3CheckResult(spec: spec, verdict: .sameAsGoggles3, rawLine: String(hit.trimmingCharacters(in: .whitespaces).prefix(200)))
            }
            return N3CheckResult(spec: spec, verdict: .unknown, rawLine: "(no /vendor mount line)")
        case "dev_mem":
            let v: N3Verdict = line.hasPrefix("c") ? .sameAsGoggles3 : .differs
            return N3CheckResult(spec: spec, verdict: v, rawLine: line)
        default:
            return N3CheckResult(spec: spec, verdict: .unknown, rawLine: line)
        }
    }

    /// Runs every whitelisted read-only command against `shell` (refusing any command failing `commandProblems`)
    /// and returns a sanitized report.
    public static func runReadOnlyReport(
        appVersion: String,
        serial: String,
        shell: any N3ReadOnlyShell,
        sanitizer: ReportSanitizer? = nil,
        timestamp: String = ISO8601DateFormatter().string(from: Date())
    ) -> (rows: [N3CheckResult], reportText: String) {
        var rows: [N3CheckResult] = []
        for spec in checks {
            let problems = commandProblems(spec.command)
            guard problems.isEmpty else {
                rows.append(N3CheckResult(spec: spec, verdict: .unknown, rawLine: "refused by whitelist: \(problems.joined(separator: ", "))"))
                continue
            }
            let out = shell.runReadOnly(spec.command)
            rows.append(judge(spec, output: out))
        }

        let same = rows.filter { $0.verdict == .sameAsGoggles3 }.count
        let differs = rows.filter { $0.verdict == .differs }.count
        let unknown = rows.filter { $0.verdict == .unknown }.count

        var lines: [String] = [
            "Shramko Goggles Link \(appVersion): N3 readiness report, read-only, nothing was written to the goggles",
            "Experimental: DJI Goggles N3 is not supported. Not confirmed on goggles. Made \(timestamp).",
            "adb device: \(serial)",
            "Totals: \(same) same as Goggles 3, \(differs) differs, \(unknown) unknown.",
            "",
        ]
        for (idx, row) in rows.enumerated() {
            let label = row.verdict == .differs ? row.verdict.rawValue.uppercased() : row.verdict.rawValue
            let num = idx + 1 < 10 ? " \(idx + 1)" : "\(idx + 1)"
            let paddedKey = row.spec.key.padding(toLength: 14, withPad: " ", startingAt: 0)
            lines.append("\(num). \(paddedKey) \(label)")
            lines.append("    step: \(row.spec.step)")
            lines.append("    read: \(row.spec.command)  ->  \(row.rawLine)")
        }

        let activeSanitizer = sanitizer ?? ReportSanitizer(extraSecrets: [serial])
        let sanitized = activeSanitizer.sanitize(lines.joined(separator: "\n") + "\n")
        return (rows, sanitized)
    }
}
