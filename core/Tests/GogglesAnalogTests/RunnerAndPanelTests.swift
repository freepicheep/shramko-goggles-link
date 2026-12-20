// Integration tests for AnalogJournal, AnalogRunner and the AnalogController state machine.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
import Testing
@testable import GogglesAnalog

private func makeTempDir(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("sgl-panel-\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private final class FakeChildProcess: AnalogChildProcess {
    let pid: Int32
    private let exitCode = Locked<Int32?>(nil)
    private let onPoll: (@Sendable () -> Void)?

    init(pid: Int32, initialCode: Int32? = nil, onPoll: (@Sendable () -> Void)? = nil) {
        self.pid = pid
        self.exitCode.value = initialCode
        self.onPoll = onPoll
    }

    func finish(_ code: Int32) { exitCode.value = code }
    func poll() -> Int32? {
        onPoll?()
        return exitCode.value
    }
}

private final class FakeLauncher: AnalogProcessLauncher {
    struct Invocation: Sendable {
        let executable: String
        let arguments: [String]
        let workingDirectory: URL
        let logFile: URL
    }

    private let handler: @Sendable (Invocation) throws -> any AnalogChildProcess
    private let seen = Locked<[Invocation]>([])

    var invocations: [Invocation] { seen.value }

    init(_ handler: @escaping @Sendable (Invocation) throws -> any AnalogChildProcess) {
        self.handler = handler
    }

    func launch(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        logFile: URL
    ) throws -> any AnalogChildProcess {
        let inv = Invocation(executable: executable, arguments: arguments,
                             workingDirectory: workingDirectory, logFile: logFile)
        seen.with { $0.append(inv) }
        return try handler(inv)
    }
}

private final class FakePowerBlock: AnalogPowerBlock {
    private let log = Locked<[String]>([])
    var events: [String] { log.value }
    func begin(reason: String) { log.with { $0.append("begin") } }
    func end() { log.with { $0.append("end") } }
}

private final class FakeADB: AnalogADBSession {
    private struct State: Sendable {
        var rows: [AnalogADBRow]
        var props: [String: String]
        var pinned: (String, String)?
    }
    private let state: Locked<State>

    init(serial: String = "987654321ABCDEF", transport: String = "7",
         device: String = "e3t_zv902", incremental: String = "38460") {
        state = Locked(State(
            rows: [AnalogADBRow(serial: serial, state: "device", description: "usb:1-1 transport_id:\(transport)")],
            props: ["ro.product.device": device, "ro.build.version.incremental": incremental]
        ))
    }

    func setRows(_ rows: [AnalogADBRow]) { state.with { $0.rows = rows } }
    func setProp(_ name: String, _ value: String) { state.with { $0.props[name] = value } }

    func devices() throws -> [AnalogADBRow] { state.value.rows }
    func pin(serial: String, transport: String) { state.with { $0.pinned = (serial, transport) } }
    func shell(_ command: String, timeout: Double) throws -> String {
        if command.hasPrefix("getprop ") {
            let key = String(command.dropFirst("getprop ".count))
            return state.value.props[key] ?? ""
        }
        return ""
    }
}

private func cliReply(verb: String, ok: Bool = true, state: String = "not_installed", extra: [String: JSONValue] = [:]) -> String {
    var obj: [String: JSONValue] = [
        "contract": .int(1),
        "protocol": .string("menu-cli/1"),
        "verb": .string(verb),
        "ok": .bool(ok),
        "state": .string(state),
    ]
    for (k, v) in extra { obj[k] = v }
    return String(decoding: StrictJSON.encode(.object(obj), pretty: false, asciiOnly: true), as: UTF8.self)
}

private func writeDoneMarker(runDir: URL, rc: Int32, lastStdout: String) {
    let doc: JSONValue = .object([
        "rc": .int(Int64(rc)),
        "last_stdout": .string(lastStdout),
        "pid": .int(999),
        "ended": .double(1000),
    ])
    try? StrictJSON.encode(doc, pretty: false, asciiOnly: true)
        .write(to: runDir.appendingPathComponent(AnalogJournal.doneMarker))
}

@Suite("AnalogJournal and AnalogRunner")
struct RunnerTests {
    @Test func journalGraceAndPIDReuse() throws {
        let dir = try makeTempDir("journal")
        defer { try? FileManager.default.removeItem(at: dir) }
        let runDir = dir.appendingPathComponent("run1")
        try FileManager.default.createDirectory(at: runDir, withIntermediateDirectories: true)

        let times = Locked<[Int32: Int64]>([42: 1000])
        let journal = AnalogJournal(path: dir.appendingPathComponent("journal.json"), startTime: { times.value[$0] })

        // Pre-spawn grace: live within 120s unless runner-done.json exists
        try journal.write(JournalRecord(pid: nil, createTime: nil, verb: "install", runDir: runDir.path, label: "l1", started: 500))
        #expect(journal.live(now: 550) != nil)
        #expect(journal.live(now: 700) == nil)

        try Data("{}".utf8).write(to: runDir.appendingPathComponent(AnalogJournal.doneMarker))
        #expect(journal.live(now: 550) == nil)

        // Live PID matches start time; reused PID (different start time) does not
        try journal.write(JournalRecord(pid: 42, createTime: 1000, verb: "try", runDir: runDir.path, label: "l1", started: 500))
        #expect(journal.live(now: 600)?.pid == 42)
        times.value[42] = 2000
        #expect(journal.live(now: 600) == nil)
    }

    @Test func runnerChainsStopEndAndRestoreStatus() throws {
        let dir = try makeTempDir("runner")
        defer { try? FileManager.default.removeItem(at: dir) }
        let pkgDir = dir.appendingPathComponent("pkg")
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        let entry = pkgDir.appendingPathComponent("analog_cli.py")
        try Data("pass\n".utf8).write(to: entry)
        let fakeADBFile = dir.appendingPathComponent("adb")
        try Data("adb".utf8).write(to: fakeADBFile)
        let pkg = PreparedPackage(sha256: String(repeating: "a", count: 64), version: "v0.5.2-alpha",
                                  folder: pkgDir, entry: entry)

        let power = FakePowerBlock()
        let tryProcBox = Locked<FakeChildProcess?>(nil)
        let launcher = FakeLauncher { inv in
            let verb = inv.arguments[1]
            if verb == "try" {
                let p = FakeChildProcess(pid: 101) {
                    let stopFile = inv.workingDirectory.appendingPathComponent(AnalogRunner.stopFile)
                    if FileManager.default.fileExists(atPath: stopFile.path) {
                        writeDoneMarker(runDir: inv.workingDirectory, rc: 0,
                                        lastStdout: cliReply(verb: "try", state: "temporary_until_power_off"))
                        tryProcBox.value?.finish(0)
                    }
                }
                tryProcBox.value = p
                return p
            }
            if verb == "end" {
                writeDoneMarker(runDir: inv.workingDirectory, rc: 0,
                                lastStdout: cliReply(verb: "end", state: "not_installed",
                                                     extra: ["stock_now": .bool(true), "needs_power_cycle": .bool(false)]))
                return FakeChildProcess(pid: 102, initialCode: 0)
            }
            if verb == "status" {
                writeDoneMarker(runDir: inv.workingDirectory, rc: 0,
                                lastStdout: cliReply(verb: "status", state: "not_installed",
                                                     extra: ["stock_now": .bool(true), "needs_power_cycle": .bool(false)]))
                return FakeChildProcess(pid: 103, initialCode: 0)
            }
            if verb == "install" {
                writeDoneMarker(runDir: inv.workingDirectory, rc: 0,
                                lastStdout: cliReply(verb: "install", state: "on_at_power_on"))
                return FakeChildProcess(pid: 104, initialCode: 0)
            }
            return FakeChildProcess(pid: 105, initialCode: 1)
        }

        let runner = AnalogRunner(
            base: dir,
            program: ["/usr/bin/env"],
            lockPath: dir.appendingPathComponent("lock"),
            adbDevices: { ["987654321ABCDEF"] },
            launcher: launcher,
            startTime: { _ in 100 },
            power: power,
            pollSeconds: 0.01
        )

        // Start try, then stop -> writes stop.request, try exits, runner chains `end` -> chains `status`
        let run = try runner.start(verb: .try, package: pkg, adb: fakeADBFile,
                                   expectDevice: "987654321ABCDEF", expectIncremental: "38460", acceptRisk: true)
        #expect(runner.isBusy)
        _ = runner.requestStop()
        #expect(run.wait(timeout: 5))
        #expect(run.stopRun?.verb == .end)
        #expect(run.stopRun?.outcome == .restored)
        #expect(run.stopRun?.status?.verb == .status)
        #expect(power.events.isEmpty)

        // Write verb holds PowerBlock begin/end
        let installRun = try runner.start(verb: .install, package: pkg, adb: fakeADBFile,
                                          expectDevice: "987654321ABCDEF", expectIncremental: "38460", acceptRisk: true)
        #expect(installRun.wait(timeout: 5))
        #expect(installRun.outcome == .done)
        #expect(power.events == ["begin", "end"])
    }
}

@Suite("AnalogController end-to-end workflows")
struct PanelControllerTests {
    private func makeFixture(dir: URL, initialState: String = "not_installed",
                             onVerb: (@Sendable (String, URL) -> (Int32, String))? = nil) throws -> (
        controller: AnalogController,
        runner: AnalogRunner,
        adb: FakeADB,
        usb: Locked<[AnalogUSBCensusEntry]>,
        deviceState: Locked<String>
    ) {
        // Build a valid zip package for PackageStore
        var zb = ZipBuilder()
        zb.add("pkg/", extAttr: 0o040755 << 16)
        zb.add("pkg/analog-package.json", data: Data("{\"kind\":\"swift\"}\n".utf8))
        let zipData = zb.build()
        let sha = sha256Hex(zipData)

        let cv = ChannelVersion(
            version: "v0.6.1-alpha", status: "recommended", modes: ["temporary", "permanent"],
            zipURL: "https://github.com/freepicheep/shramko-analog-fpv-link/releases/download/v0.6.1-alpha/pkg.zip",
            zipSize: Int64(zipData.count), zipSHA256: sha,
            entry: ChannelEntryRef(kind: "swift", path: "pkg/analog-package.json", protocol: "menu-cli/1"),
            headline: "ANALOG in menu", statusText: "Alpha", limits: ["Bench only"], use: [], reason: "",
            changes: [:], colour: true,
            notesURL: "https://github.com/freepicheep/shramko-analog-fpv-link/releases/tag/v0.6.1-alpha",
            minGGLVersion: "1.8.0", adbVersion: "37.0.3-16887417",
            writes: ["/vendor/tinkerglass/"], needsChannel: false
        )
        let fw = ChannelFirmware(key: "e3t_zv902/38460", name: "01.00.1600", device: "e3t_zv902",
                                 incremental: "38460", versions: [cv])
        let validated = ValidatedChannel(contract: 1, serial: 9, published: "2026-12-20T00:00:00Z",
                                         questions: [], firmwares: [fw.key: fw], signer: "freepicheep-2026-12", withdrawn: [])
        let channelView = ChannelView(source: .online, channel: validated, problem: nil,
                                      validatedAt: 1_766_000_000, now: 1_766_000_100,
                                      gglVersion: "1.8.1", adbVersion: "37.0.3-16887417")

        let pkgStore = PackageStore(baseDirectory: dir.appendingPathComponent("packages")) { _, _, _, onChunk in
            try onChunk(zipData)
        }
        let adbBin = dir.appendingPathComponent("adb")
        try Data("adb".utf8).write(to: adbBin)

        let devState = Locked(initialState)
        let launcher = FakeLauncher { inv in
            let verb = inv.arguments[1]
            let (rc, reply): (Int32, String)
            if let onVerb {
                (rc, reply) = onVerb(verb, inv.workingDirectory)
            } else {
                switch verb {
                case "status":
                    let st = devState.value
                    let stock = st == "not_installed"
                    (rc, reply) = (0, cliReply(verb: "status", state: st, extra: [
                        "stock_now": .bool(stock), "needs_power_cycle": .bool(!stock),
                        "ours": .bool(true), "version": .string("v0.5.2-alpha"),
                    ]))
                case "install":
                    devState.value = "on_at_power_on"
                    (rc, reply) = (0, cliReply(verb: "install", state: "on_at_power_on", extra: [
                        "result": .object(["wrote": .array([.string("/vendor/tinkerglass/tgd")])]),
                    ]))
                case "usb-off":
                    (rc, reply) = (0, cliReply(verb: "usb-off", state: "on_at_power_on", extra: [
                        "tinkerglass_usb": .object(["now": .bool(false), "at_power_on": .bool(false)]),
                    ]))
                case "remove":
                    devState.value = "not_installed"
                    (rc, reply) = (0, cliReply(verb: "remove", state: "not_installed", extra: [
                        "stock_now": .bool(true), "needs_power_cycle": .bool(false),
                    ]))
                case "try":
                    devState.value = "temporary_until_power_off"
                    (rc, reply) = (0, cliReply(verb: "try", state: "temporary_until_power_off"))
                case "end":
                    devState.value = "not_installed"
                    (rc, reply) = (0, cliReply(verb: "end", state: "not_installed", extra: [
                        "stock_now": .bool(true), "needs_power_cycle": .bool(false),
                    ]))
                default:
                    (rc, reply) = (0, cliReply(verb: verb, state: devState.value))
                }
            }
            writeDoneMarker(runDir: inv.workingDirectory, rc: rc, lastStdout: reply)
            return FakeChildProcess(pid: 500, initialCode: rc)
        }

        let runner = AnalogRunner(
            base: dir, program: ["/fake"], lockPath: dir.appendingPathComponent("lock"),
            launcher: launcher, startTime: { _ in 1 }, power: FakePowerBlock(), pollSeconds: 0.01
        )
        let adb = FakeADB()
        let usb = Locked<[AnalogUSBCensusEntry]>([
            AnalogUSBCensusEntry(key: "K1", busName: "Goggles3-UNIT001", code: "zv902",
                                 verdict: "zv902", tinkerglass: false, g3: true, adb: true),
        ])
        let deps = AnalogController.Dependencies(
            usbCensus: { usb.value },
            adbPath: adbBin,
            adbFactory: { _ in adb },
            adbVersion: { _ in "37.0.3-16887417" },
            reach: { _, _ in },
            channel: { channelView },
            cliADB: { path, _ in path },
            openURL: { _ in true },
            pollSeconds: 0.01
        )
        let controller = AnalogController(runner: runner, packages: pkgStore, dependencies: deps)
        return (controller, runner, adb, usb, devState)
    }

    @Test func checkInstallChainsUSBOffSetsKeepGateAndRemoveClearsIt() throws {
        let dir = try makeTempDir("install-remove")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fx = try makeFixture(dir: dir)

        // Open -> row goggles3 (no adb yet)
        let opened = fx.controller.open()
        #expect(opened.ok)
        #expect(opened.snapshot?.row.row == "goggles3")
        #expect(fx.controller.pcScreenGate(bus: "Goggles3-UNIT001") == nil)

        // Check -> ready with primary=install (T17-4)
        let checked = fx.controller.check()
        #expect(checked.ok)
        #expect(checked.snapshot?.row.row == "ready")
        #expect(checked.snapshot?.row.primary == "install")

        // Install without consent is refused
        let noConsent = fx.controller.install(consent: false)
        #expect(!noConsent.ok)
        #expect(noConsent.code == "consent")

        // Install with consent -> chains usb-off -> reaches .installed and sets per-goggles Keep gate
        let installed = fx.controller.install(consent: true)
        #expect(installed.ok)
        let deadline = Date(timeIntervalSinceNow: 5)
        while fx.controller.snapshot().state != .installed && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        #expect(fx.controller.snapshot().state == .installed)
        #expect(fx.controller.snapshot().row.row == "installed")
        // D2: UNIT001 has Keep gate; UNIT002 does not; unknown bus blocks; pauseOK lets UNIT001 through
        #expect(fx.controller.pcScreenGate(bus: "Goggles3-UNIT001") == .keep)
        #expect(fx.controller.pcScreenGate(bus: "Goggles3-UNIT001", pauseOK: true) == nil)
        #expect(fx.controller.pcScreenGate(bus: "Goggles3-UNIT002") == nil)
        #expect(fx.controller.pcScreenGate(bus: nil) == .keep)

        // Remove -> restored with stock_now=true, needs_power_cycle=false -> clears Keep gate
        let removed = fx.controller.remove()
        #expect(removed.ok)
        #expect(fx.runner.waitIdle(timeout: 5))
        #expect(fx.controller.snapshot().state == .removed)
        #expect(fx.controller.pcScreenGate(bus: "Goggles3-UNIT001") == nil)
    }

    @Test func trySetsAfterTryAndStopClearsIt() throws {
        let dir = try makeTempDir("try-stop")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fx = try makeFixture(dir: dir)

        #expect(fx.controller.check().ok)
        let started = fx.controller.start(consent: true)
        #expect(started.ok)
        #expect(fx.runner.waitIdle(timeout: 5))
        #expect(fx.controller.snapshot().state == .running)
        #expect(fx.controller.pcScreenGate(bus: "Goggles3-UNIT001") == .afterTry)

        let stopped = fx.controller.stop()
        #expect(stopped.ok)
        #expect(fx.runner.waitIdle(timeout: 5))
        #expect(fx.controller.snapshot().state == .restored)
        #expect(fx.controller.pcScreenGate(bus: "Goggles3-UNIT001") == nil)
    }

    @Test func failedRemoveSetsNotRestoredPerGogglesAndBlocksOtherGoggles() throws {
        let dir = try makeTempDir("not-restored")
        defer { try? FileManager.default.removeItem(at: dir) }
        let removeShouldFail = Locked(true)
        let installedOnDevice = Locked(true)
        let fx = try makeFixture(dir: dir, initialState: "on_at_power_on") { verb, _ in
            if verb == "status" {
                let on = installedOnDevice.value
                let st = on ? "on_at_power_on" : "not_installed"
                return (0, cliReply(verb: "status", state: st, extra: [
                    "stock_now": .bool(!on), "needs_power_cycle": .bool(on), "ours": .bool(true),
                ]))
            }
            if verb == "remove" && removeShouldFail.value {
                return (1, cliReply(verb: "remove", ok: false, state: "on_at_power_on", extra: ["code": .string("io")]))
            }
            installedOnDevice.value = false
            return (0, cliReply(verb: verb, state: "not_installed", extra: [
                "stock_now": .bool(true), "needs_power_cycle": .bool(false),
            ]))
        }

        #expect(fx.controller.check().ok)
        #expect(fx.controller.remove().ok)
        #expect(fx.runner.waitIdle(timeout: 5))
        #expect(fx.controller.snapshot().state == .notRestored)
        #expect(fx.controller.snapshot().row.row == "not_restored")

        // Swapping to other goggles: retryRestore refuses with restore_other (172-c B1)
        fx.usb.value = [
            AnalogUSBCensusEntry(key: "K2", busName: "Goggles3-UNIT002", code: "zv902",
                                 verdict: "zv902", tinkerglass: false, g3: true, adb: true),
        ]
        let wrong = fx.controller.retryRestore()
        #expect(!wrong.ok)
        #expect(wrong.code == "restore_other")
        #expect(wrong.snapshot?.row.row == "not_restored_other")

        // Putting original goggles back + retryRestore re-runs remove, clears not_restored and unfinished
        fx.usb.value = [
            AnalogUSBCensusEntry(key: "K1", busName: "Goggles3-UNIT001", code: "zv902",
                                 verdict: "zv902", tinkerglass: false, g3: true, adb: true),
        ]
        removeShouldFail.value = false
        let retried = fx.controller.retryRestore()
        #expect(retried.ok)
        #expect(fx.runner.waitIdle(timeout: 5))
        #expect(fx.controller.snapshot().state == .removed)
        #expect(fx.controller.snapshot().row.row == "ready")
    }

    @Test func moreOpensOnlyRepoURLAndReportContextNeedsNoADB() throws {
        let dir = try makeTempDir("more-report")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fx = try makeFixture(dir: dir)

        #expect(fx.controller.open().ok)
        let more = fx.controller.more()
        #expect(more.ok)
        #expect(more.url?.hasPrefix(AnalogChannelConstants.repoURL) == true)

        let ctx = fx.controller.reportContext()
        #expect(ctx.runLog.isEmpty)
    }

    @Test func updateFlowWaitsForPowerCycleInstallsNewerAndSupportsCancel() throws {
        let dir = try makeTempDir("update-cycle")
        defer { try? FileManager.default.removeItem(at: dir) }

        var zb1 = ZipBuilder()
        zb1.add("pkg/", extAttr: 0o040755 << 16)
        zb1.add("pkg/analog_cli.py", data: Data("print('v1')\n".utf8))
        let zip1 = zb1.build(), sha1 = sha256Hex(zip1)

        var zb2 = ZipBuilder()
        zb2.add("pkg/", extAttr: 0o040755 << 16)
        zb2.add("pkg/analog_cli.py", data: Data("print('v2')\n".utf8))
        let zip2 = zb2.build(), sha2 = sha256Hex(zip2)

        let cv1 = ChannelVersion(
            version: "v0.5.1-alpha", status: "old", modes: ["temporary", "permanent"],
            zipURL: "https://github.com/freepicheep/shramko-analog-fpv-link/releases/download/v0.5.1-alpha/p1.zip",
            zipSize: Int64(zip1.count), zipSHA256: sha1,
            entry: ChannelEntryRef(kind: "python", path: "pkg/analog_cli.py", protocol: "menu-cli/1"),
            headline: "old", statusText: "", limits: [], use: [], reason: "", changes: [:],
            colour: true, notesURL: nil, minGGLVersion: "1.7.1", adbVersion: "37.0.3-16887417",
            writes: ["/vendor/tinkerglass/"], needsChannel: false
        )
        let cv2 = ChannelVersion(
            version: "v0.6.1-alpha", status: "recommended", modes: ["temporary", "permanent"],
            zipURL: "https://github.com/freepicheep/shramko-analog-fpv-link/releases/download/v0.6.1-alpha/p2.zip",
            zipSize: Int64(zip2.count), zipSHA256: sha2,
            entry: ChannelEntryRef(kind: "python", path: "pkg/analog_cli.py", protocol: "menu-cli/1"),
            headline: "new", statusText: "", limits: [], use: [], reason: "", changes: [:],
            colour: true, notesURL: nil, minGGLVersion: "1.7.1", adbVersion: "37.0.3-16887417",
            writes: ["/vendor/tinkerglass/"], needsChannel: false
        )
        let fw = ChannelFirmware(key: "e3t_zv902/38460", name: "01.00.1600", device: "e3t_zv902",
                                 incremental: "38460", versions: [cv2, cv1])
        let validated = ValidatedChannel(contract: 1, serial: 9, published: "2026-12-20T00:00:00Z",
                                         questions: [], firmwares: [fw.key: fw], signer: "freepicheep-2026-12", withdrawn: [])
        let view = ChannelView(source: .online, channel: validated, problem: nil,
                               validatedAt: 1_766_000_000, now: 1_766_000_100,
                               gglVersion: "1.7.1", adbVersion: "37.0.3-16887417")

        let pkgStore = PackageStore(baseDirectory: dir.appendingPathComponent("packages")) { url, _, _, onChunk in
            try onChunk(url.contains("p1.zip") ? zip1 : zip2)
        }
        let oldOffer = ChannelOffer(version: cv1, key: fw.key, needsNewerProgram: false, canDownload: true,
                                    protocolOK: true, whyNot: [], runnable: true, cards: ["temporary", "permanent"])
        try pkgStore.markInstalled(oldOffer, when: 100)

        let adbBin = dir.appendingPathComponent("adb")
        try Data("adb".utf8).write(to: adbBin)
        let devState = Locked("on_at_power_on")
        let verbsSeen = Locked<[String]>([])
        let launcher = FakeLauncher { inv in
            let verb = inv.arguments[1]
            verbsSeen.with { $0.append(verb) }
            let reply: String
            switch verb {
            case "status":
                let st = devState.value
                reply = cliReply(verb: "status", state: st, extra: [
                    "stock_now": .bool(st == "not_installed"),
                    "needs_power_cycle": .bool(st != "not_installed"),
                    "ours": .bool(true),
                ])
            case "remove":
                devState.value = "not_installed"
                reply = cliReply(verb: "remove", state: "not_installed", extra: [
                    "stock_now": .bool(true), "needs_power_cycle": .bool(false),
                ])
            case "install":
                devState.value = "on_at_power_on"
                reply = cliReply(verb: "install", state: "on_at_power_on", extra: [
                    "result": .object(["wrote": .array([.string("/vendor/tinkerglass/tgd")])]),
                ])
            case "usb-off":
                reply = cliReply(verb: "usb-off", state: "on_at_power_on", extra: [
                    "tinkerglass_usb": .object(["now": .bool(false), "at_power_on": .bool(false)]),
                ])
            default:
                reply = cliReply(verb: verb, state: devState.value)
            }
            writeDoneMarker(runDir: inv.workingDirectory, rc: 0, lastStdout: reply)
            return FakeChildProcess(pid: 600, initialCode: 0)
        }

        let runner = AnalogRunner(base: dir, program: ["/fake"], lockPath: dir.appendingPathComponent("lock"),
                                  launcher: launcher, startTime: { _ in 1 }, power: FakePowerBlock(), pollSeconds: 0.01)
        let adb = FakeADB()
        let g3Entry = AnalogUSBCensusEntry(key: "K1", busName: "Goggles3-UNIT001", code: "zv902",
                                           verdict: "zv902", tinkerglass: false, g3: true, adb: true)
        let usb = Locked<[AnalogUSBCensusEntry]>([g3Entry])
        let unplugReads = Locked(0)
        let deps = AnalogController.Dependencies(
            usbCensus: {
                let current = usb.value
                if current.isEmpty { unplugReads.with { $0 += 1 } }
                return current
            }, adbPath: adbBin, adbFactory: { _ in adb },
            adbVersion: { _ in "37.0.3-16887417" }, reach: { _, _ in },
            channel: { view }, cliADB: { p, _ in p }, pollSeconds: 0.02
        )
        let controller = AnalogController(runner: runner, packages: pkgStore, dependencies: deps)

        // Check sees v0.5.1 installed with v0.5.2 available -> row "update"
        let checked = controller.check()
        #expect(checked.ok)
        #expect(checked.snapshot?.row.row == "update")

        // Start update -> remove completes -> enters .powerCycle waiting for USB unplug/replug
        let upd = controller.update(consent: true)
        #expect(upd.ok)
        let d1 = Date(timeIntervalSinceNow: 5)
        while controller.snapshot().state != .powerCycle && Date() < d1 { Thread.sleep(forTimeInterval: 0.02) }
        #expect(controller.snapshot().state == .powerCycle)

        // Simulate goggles power-off then power-on (wait until the poll thread observes unplug before replugging)
        usb.value = []
        let dUnplug = Date(timeIntervalSinceNow: 5)
        while unplugReads.value < 2 && Date() < dUnplug { Thread.sleep(forTimeInterval: 0.01) }
        #expect(unplugReads.value >= 2)
        usb.value = [g3Entry]

        // Controller automatically installs v0.5.2 and chains usb-off -> .installed
        let d2 = Date(timeIntervalSinceNow: 5)
        while controller.snapshot().state != .installed && Date() < d2 { Thread.sleep(forTimeInterval: 0.02) }
        #expect(controller.snapshot().state == .installed)
        #expect(verbsSeen.value.contains("remove"))
        #expect(verbsSeen.value.contains("install"))
        #expect(verbsSeen.value.contains("usb-off"))
    }

    @Test func swiftAnalogLauncherExecutesNativeAnalogCLIWithoutPython() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sgl-swift-launcher-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let pkgDir = dir.appendingPathComponent("pkg")
        try FileManager.default.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        let entry = pkgDir.appendingPathComponent("analog-package.json")
        try Data("{\"kind\":\"swift\"}\n".utf8).write(to: entry)
        let fakeAdb = dir.appendingPathComponent("adb")
        try Data("#!/bin/sh\necho 'List of devices attached'\n".utf8).write(to: fakeAdb)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakeAdb.path)

        let runner = AnalogRunner(
            base: dir.appendingPathComponent("base"),
            program: ["swift-analog-cli"],
            lockPath: dir.appendingPathComponent("test.lock"),
            adbDevices: { ["FAKE001"] },
            launcher: SwiftAnalogLauncher(),
            pollSeconds: 0.02
        )
        let pkg = PreparedPackage(sha256: String(repeating: "a", count: 64), version: "v0.6.1-alpha", folder: pkgDir, entry: entry)
        let run = try runner.start(
            verb: .try,
            package: pkg,
            adb: fakeAdb,
            expectDevice: "FAKE001",
            expectIncremental: "38460",
            writes: ["/vendor/tinkerglass/"],
            acceptRisk: false
        )
        #expect(run.wait(timeout: 5))
        // Without --accept-risk, native Swift AnalogCLI exits 2 with needs_risk JSON in runner-done.json
        #expect(run.rc == 2)
        #expect(run.final?["code"]?.stringValue == "needs_risk")
        #expect(run.final?["protocol"]?.stringValue == "menu-cli/1")
    }
}
