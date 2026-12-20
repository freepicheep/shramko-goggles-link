import Foundation
import Testing
import GogglesSupport

private func repoRoot() -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // GogglesSupportTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // core
        .deletingLastPathComponent() // repo root
}

private struct FakeN3Shell: N3ReadOnlyShell {
    let replies: [String: String]
    func runReadOnly(_ command: String) -> String {
        replies[command] ?? ""
    }
}

@Suite("GogglesSupport: Update, Report, Community, N3 & i18n")
struct GogglesSupportTests {
    @Test("UpdateChecker validates feed schema, 4 KB cap, rollback guard, rollout bucket, and safety banner")
    func updateCheckerLifecycle() throws {
        #expect(UpdateChecker.versionTuple("1.8.0")! == (1, 8, 0))
        #expect(UpdateChecker.isNewer("1.9.0", than: "1.8.0"))
        #expect(!UpdateChecker.isNewer("1.8.0", than: "1.8.0"))
        #expect(UpdateChecker.versionTuple("1.8.0-beta") == nil)

        var state = UpdateState.fresh(bucket: 10)
        state.serial = 5

        // Rollback serial (5 <= 5) is refused.
        let rollbackJSON = #"{"schema":1,"serial":5,"latest":"1.9.0","safety":false,"rollout_percent":100,"fixed":["Fix A"]}"#
        #expect(UpdateChecker.parseFeed(Data(rollbackJSON.utf8), state: state) == nil)

        // URL inside fixed line is refused.
        let urlInFixed = #"{"schema":1,"serial":6,"latest":"1.9.0","safety":false,"rollout_percent":100,"fixed":["See https://evil.example"]}"#
        #expect(UpdateChecker.parseFeed(Data(urlInFixed.utf8), state: state) == nil)

        // Feed > 4 KB is refused.
        let oversized = Data(repeating: UInt8(ascii: " "), count: UpdateConstants.maxFeedBytes + 1)
        #expect(UpdateChecker.parseFeed(oversized, state: state) == nil)

        // Valid safety feed passes and always triggers safety banner.
        let validJSON = #"{"schema":1,"serial":6,"latest":"1.9.0","safety":true,"rollout_percent":50,"fixed":["Fixed goggles safety issue"]}"#
        let feed = try #require(UpdateChecker.parseFeed(Data(validJSON.utf8), state: state))
        let decision = UpdateChecker.decide(feed: feed, state: &state, version: "1.8.0", now: 1_700_000_000)
        #expect(decision.isSafetyWarning == true)
        #expect(decision.lines.first?.contains("goggles-safety problem") == true)

        // Normal update shows once per day, then suppresses same day.
        let normalJSON = #"{"schema":1,"serial":7,"latest":"1.9.1","safety":false,"rollout_percent":50,"fixed":["Faster startup"]}"#
        let normalFeed = try #require(UpdateChecker.parseFeed(Data(normalJSON.utf8), state: state))
        let first = UpdateChecker.decide(feed: normalFeed, state: &state, version: "1.8.0", now: 1_700_000_000)
        #expect(!first.lines.isEmpty && !first.isSafetyWarning)
        let secondSameDay = UpdateChecker.decide(feed: normalFeed, state: &state, version: "1.8.0", now: 1_700_000_100)
        #expect(secondSameDay.lines.isEmpty)

        // Off-switch respects both flag and env var.
        #expect(UpdateChecker.isSwitchedOff(arguments: ["app", "--no-update-check"], environment: [:]))
        #expect(UpdateChecker.isSwitchedOff(arguments: ["app"], environment: ["SHRAMKO_NO_UPDATE_CHECK": "1"]))
        #expect(!UpdateChecker.isSwitchedOff(arguments: ["app"], environment: [:]))

        // checkOnce persists state atomically and handles ETag 304.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("upd-test-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let res1 = UpdateChecker.checkOnce(
            urls: ["https://example.invalid/latest.json"],
            stateURL: tmp,
            force: true,
            now: 1000,
            fetch: { _, _ in
                UpdateFetchResponse(statusCode: 200, body: Data(normalJSON.utf8), etag: "\"v7\"")
            }
        )
        #expect(res1 == "updated")
        let loaded = UpdateChecker.loadState(from: tmp)
        #expect(loaded.serial == 7)
        #expect(loaded.etags["https://example.invalid/latest.json"] == "\"v7\"")

        let res2 = UpdateChecker.checkOnce(
            urls: ["https://example.invalid/latest.json"],
            stateURL: tmp,
            force: true,
            now: 2000,
            fetch: { _, sentEtag in
                #expect(sentEtag == "\"v7\"")
                return UpdateFetchResponse(statusCode: 304, body: Data())
            }
        )
        #expect(res2 == "not-modified")
    }

    @Test("ProblemReport masks PII, excludes groups 4 & 5 by default, and exports valid ZIP archive")
    func problemReportPrivacyAndZip() throws {
        #expect(ReportGroup.defaultTicked == [.runLog, .pcHardware, .gogglesState])
        #expect(!ReportGroup.defaultTicked.contains(.foregroundApp))
        #expect(!ReportGroup.defaultTicked.contains(.userNote))

        #expect(ProblemReportBuilder.isValidContact(""))
        #expect(ProblemReportBuilder.isValidContact("pilot@example.com"))
        #expect(!ProblemReportBuilder.isValidContact("not an email"))

        let sanitizer = ReportSanitizer(
            username: "friedrich",
            hostname: "workstation99",
            extraSecrets: ["SN99887766"],
            salt: Array(0..<16)
        )
        let raw = """
        Path: /Users/friedrich/Desktop/log.txt on workstation99
        IP: 192.168.1.55 loopback 127.0.0.1 MAC aa:bb:cc:dd:ee:ff
        Email: pilot@example.org Serial: SN99887766
        Allowed GUID: {5C1B7A0E-3B6D-4E0A-9C55-6A7B0D2E9F31}
        Unknown GUID: {11111111-2222-3333-4444-555555555555}
        """
        let clean = sanitizer.sanitize(raw)
        #expect(!clean.contains("friedrich"))
        #expect(!clean.contains("workstation99"))
        #expect(!clean.contains("192.168.1.55"))
        #expect(clean.contains("127.0.0.1"))
        #expect(!clean.contains("aa:bb:cc:dd:ee:ff"))
        #expect(!clean.contains("pilot@example.org"))
        #expect(!clean.contains("SN99887766"))
        #expect(clean.contains("{5C1B7A0E-3B6D-4E0A-9C55-6A7B0D2E9F31}"))
        #expect(!clean.contains("{11111111-2222-3333-4444-555555555555}"))

        let preview = ProblemReportBuilder.buildPreview(
            input: ProblemReportInput(appVersion: "1.8.0", runLog: raw),
            sanitizer: sanitizer,
            timestamp: "2026-12-20T00:00:00Z"
        )
        #expect(preview.sha256.count == 64)
        #expect(!preview.text.contains("Group 4"))
        #expect(!preview.text.contains("Group 5"))

        let zipURL = FileManager.default.temporaryDirectory.appendingPathComponent("report-test-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: zipURL) }
        try ProblemReportBuilder.writeZipArchive(preview, to: zipURL)
        let zipBytes = try Data(contentsOf: zipURL)
        // PKZIP local file header magic "PK\x03\x04"
        #expect(zipBytes.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]))
        #expect(zipBytes.count > preview.byteCount)
    }

    @Test("N3Diagnostics enforces strict read-only whitelist and renders masked report")
    func n3DiagnosticsReadOnly() {
        for spec in N3Diagnostics.checks {
            #expect(N3Diagnostics.commandProblems(spec.command).isEmpty, "Unexpected refusal for \(spec.command)")
        }

        // Write commands, metacharacters, and non-table reads MUST be refused.
        let forbidden = [
            "setenforce 0",
            "mount -o remount,rw /vendor",
            "rm -rf /vendor/natartos",
            "getprop ro.product.device; id",
            "cat /proc/kmsg",
            "getprop ro.product.device | cat",
            "sh -c id",
        ]
        for cmd in forbidden {
            #expect(!N3Diagnostics.commandProblems(cmd).isEmpty, "Expected refusal for \(cmd)")
        }

        let shell = FakeN3Shell(replies: [
            "getprop ro.product.device": "e3t_zv300\n",
            "getprop ro.product.cpu.abi": "arm64-v8a\n",
            "uname -a": "Linux localhost 5.10.0 aarch64\n",
            "getenforce": "Enforcing\n",
            "cat /sys/fs/selinux/enforce": "1\n",
            "id": "uid=0(root) gid=0(root) context=u:r:su:s0\n",
            "getprop init.svc.dji_glasses": "running\n",
            "ps -A": "root 1234 1 dji_glasses\n",
            "mount": "/dev/block/vendor /vendor ext4 ro 0 0\n",
            "ls -la /dev/mem": "crw-r----- 1 root kmem 1, 1 /dev/mem\n",
        ])
        let (rows, text) = N3Diagnostics.runReadOnlyReport(
            appVersion: "1.8.0",
            serial: "N3SERIAL12345",
            shell: shell,
            timestamp: "2026-12-20T00:00:00Z"
        )
        #expect(rows.count == N3Diagnostics.checks.count)
        #expect(rows.first(where: { $0.spec.key == "product" })?.verdict == .differs)
        #expect(rows.first(where: { $0.spec.key == "abi" })?.verdict == .sameAsGoggles3)
        #expect(!text.contains("N3SERIAL12345"))
    }

    @Test("CommunityDirectory loads shipped assets/community.json and AppLocalization loads all 14 languages")
    func shippedAssetsAndI18n() throws {
        let root = repoRoot()
        let community = try CommunityDirectory.load(from: root.appendingPathComponent("assets/community.json"))
        #expect(community.author.login == "AndriiShramko")
        #expect(!community.join.isEmpty)
        #expect(!community.people.isEmpty)

        let i18n = AppLocalization.load(from: root.appendingPathComponent("assets/i18n"), preferredLanguage: "en")
        #expect(i18n.availableLanguages.count == 14)
        #expect(i18n.string("shell.start") == "Start")
        #expect(i18n.string("shell.step_of", substitutions: ["n": "2", "total": "5"]) == "Step 2 of 5")

        let de = i18n.switching(to: "de")
        #expect(de.languageCode == "de")
        #expect(de.string("language.name") == "Deutsch")
        #expect(!de.string("shell.report_a_problem").isEmpty)

        let uk = i18n.switching(to: "uk")
        #expect(uk.languageCode == "uk")
        #expect(!uk.string("shell.start").isEmpty)
    }
}
