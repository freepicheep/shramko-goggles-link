// Live cross-platform runtime wiring for AnalogController: adapts GogglesUSB + GogglesDeploy.Adb
// + ChannelStore + PackageStore + AnalogRunner + native Swift AnalogCLI (zero Python required!).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import AnalogCLI
import Foundation
import GogglesDeploy
import GogglesProtocol
import GogglesUSB

/// Executes `ShramkoAnalog`'s `AnalogCLI` directly in Swift (zero Python runtime dependency),
/// appending logs to `run.log` and writing `runner-done.json` atomically for `AnalogRunner`.
public struct SwiftAnalogLauncher: AnalogProcessLauncher {
    public init() {}

    private final class Handle: AnalogChildProcess {
        let pid: Int32
        private let exitStatus = Locked<Int32?>(nil)

        init(pid: Int32) {
            self.pid = pid
        }

        func finish(_ code: Int32) {
            exitStatus.value = code
        }

        func poll() -> Int32? {
            exitStatus.value
        }
    }

    public func launch(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        logFile: URL
    ) throws -> any AnalogChildProcess {
        guard arguments.count >= 2 else {
            throw AnalogRunError("SwiftAnalogLauncher requires [pkgDir, verb, ...]")
        }
        let pkgDir = URL(fileURLWithPath: arguments[0])
        let cliArgs = Array(arguments.dropFirst())
        let fm = FileManager.default
        if !fm.fileExists(atPath: logFile.path) {
            _ = fm.createFile(atPath: logFile.path, contents: nil)
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let handle = Handle(pid: pid)

        Thread.detachNewThread {
            let logLock = NSLock()
            func appendLog(_ line: String) {
                logLock.lock()
                defer { logLock.unlock() }
                let data = Data((line + "\n").utf8)
                if let fh = try? FileHandle(forWritingTo: logFile) {
                    _ = try? fh.seekToEnd()
                    try? fh.write(contentsOf: data)
                    try? fh.close()
                }
            }

            let rc: Int32
            let lastStdout: String?
            switch AnalogCLI.parse(arguments: cliArgs, environment: environment) {
            case .failure(let err):
                appendLog(err.message)
                rc = err.code
                lastStdout = nil
            case .success(var opts):
                opts.packageRoot = pkgDir
                let cli = AnalogCLI()
                let outcome = cli.run(
                    options: opts,
                    onLog: { appendLog($0) },
                    onStdout: { appendLog($0) }
                )
                rc = outcome.exitCode
                lastStdout = outcome.jsonLine
            }

            let doneObj: JSONValue = .object([
                "rc": .int(Int64(rc)),
                "last_stdout": lastStdout.map(JSONValue.string) ?? .null,
                "pid": .int(Int64(pid)),
                "ended": .double(Date().timeIntervalSince1970),
            ])
            let doneData = StrictJSON.encode(doneObj, pretty: false, asciiOnly: false) + Data("\n".utf8)
            let tmp = workingDirectory.appendingPathComponent("runner-done.json.\(UUID().uuidString.prefix(8)).tmp")
            let dst = workingDirectory.appendingPathComponent(AnalogJournal.doneMarker)
            try? doneData.write(to: tmp)
            try? replaceFileAtomic(at: dst, with: tmp)
            handle.finish(rc)
        }
        return handle
    }
}

/// Adapts `GogglesDeploy.Adb` to `AnalogADBSession`, reusing the single adb process runner in `Adb.swift`.
public final class LiveAnalogADB: AnalogADBSession {
    private let adb: Adb

    public init(adbPath: URL, signal: StopSignal = StopSignal()) {
        self.adb = Adb(program: adbPath, signal: signal)
    }

    public func devices() throws -> [AnalogADBRow] {
        try adb.listDevices().map { AnalogADBRow(serial: $0.serial, state: $0.state, description: $0.description) }
    }

    public func pin(serial: String, transport: String) {
        adb.pin(serial: serial, transport: transport)
    }

    public func shell(_ command: String, timeout: Double) throws -> String {
        try adb.run(command, timeout: timeout)
    }

    public func version() -> String? {
        guard let out = try? adb.versionOutput() else { return nil }
        return WritePolicy.parseADBVersion(out)
    }
}

/// Shared factory that builds a production `AnalogController` on top of any `USBBus` (`MacUSB` or `WindowsUSB`).
public enum AnalogRuntime {
    /// Inline Python entrypoint matching `gui/analog_runner.py`'s `hidden_main`:
    /// isolates `sys.path` to `<pkgDir>` + stdlib, captures the last stdout line, runs `analog_cli.py`,
    /// and atomically writes `runner-done.json` into `--out`.
    public static let isolatedRunnerScript = """
        import json, os, runpy, sys, time, traceback, uuid
        from pathlib import Path
        argv = sys.argv[1:]
        if len(argv) < 2: sys.exit(64)
        pkg, verb, rest = Path(argv[0]), argv[1], list(argv[2:])
        entry = pkg / 'analog_cli.py'
        out = None
        for i, a in enumerate(rest):
            if a == '--out' and i + 1 < len(rest): out = rest[i + 1]; break
            if a.startswith('--out='): out = a[6:]; break
        if not (pkg.is_absolute() and entry.is_file() and out and Path(out).is_absolute()): sys.exit(64)
        try:
            Path(os.path.abspath(out)).relative_to(os.path.abspath(pkg))
            sys.exit(64)
        except ValueError:
            pass
        run_dir = Path(out)
        run_dir.mkdir(parents=True, exist_ok=True)
        sys.dont_write_bytecode = True
        prefix = os.path.normcase(os.path.abspath(sys.base_prefix))
        keep = [str(pkg)]
        for p in sys.path:
            if not p: continue
            n = os.path.normcase(os.path.abspath(p))
            if not (n == prefix or n.startswith(prefix + os.sep)): continue
            if 'site-packages' in n or 'dist-packages' in n or n == prefix: continue
            if p not in keep: keep.append(p)
        sys.path[:] = keep
        sys.argv = [str(entry), verb] + rest
        os.chdir(run_dir)
        class LastLine:
            def __init__(self, inner): self._i, self._b, self.last = inner, '', None
            def write(self, s):
                n = self._i.write(s); self._b += s
                if '\\n' in self._b:
                    parts = self._b.split('\\n'); self._b = parts.pop()[-65536:]
                    for ln in parts:
                        if ln.strip(): self.last = ln.strip()
                return n
            def flush(self): self._i.flush()
            def final(self): return self._b.strip() or self.last
            def __getattr__(self, k): return getattr(self._i, k)
        inner = sys.stdout
        tee = LastLine(inner)
        sys.stdout = tee
        rc = 1
        try:
            runpy.run_path(str(entry), run_name='__main__')
            rc = 0
        except SystemExit as e:
            rc = 0 if e.code is None else (e.code if isinstance(e.code, int) else 1)
        except BaseException:
            traceback.print_exc(); rc = 1
        finally:
            sys.stdout = inner
            try: sys.stdout.flush(); sys.stderr.flush()
            except Exception: pass
        tmp = run_dir / ('runner-done.json.' + uuid.uuid4().hex[:8] + '.tmp')
        tmp.write_text(json.dumps({'rc': rc, 'last_stdout': tee.final(), 'pid': os.getpid(), 'ended': time.time()}), encoding='utf-8')
        os.replace(tmp, run_dir / 'runner-done.json')
        sys.exit(rc)
        """

    /// Locates a usable Python 3 executable to run downloaded `menu-cli/1` (`analog_cli.py`) packages.
    public static func locatePython(
        bundled: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let fm = FileManager.default
        var candidates: [String] = []
        if let bundled { candidates.append(bundled.path) }
        if let env = environment["SHRAMKO_PYTHON"], !env.isEmpty { candidates.append(env) }
        #if os(Windows)
        let sep: Character = ";"
        let names = ["python.exe", "python3.exe"]
        #else
        let sep: Character = ":"
        let names = ["python3"]
        candidates += ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"]
        #endif
        for dir in (environment["PATH"] ?? "").split(separator: sep) where !dir.isEmpty {
            for name in names {
                candidates.append(URL(fileURLWithPath: String(dir)).appendingPathComponent(name).path)
            }
        }
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    public static func runnerProgram(python: URL?) -> [String] {
        guard let python else { return [] }
        return [python.path, "-I", "-B", "-s", "-u", "-c", isolatedRunnerScript]
    }

    /// Creates a live `AnalogController` connected to `bus` (`MacUSB` / `WindowsUSB`) and `Adb`.
    public static func makeController<Bus: USBBus & Sendable>(
        bus: Bus,
        adbPath: URL,
        builtinChannel: URL? = nil,
        baseDirectory: URL? = nil,
        pythonPath: URL? = nil,
        gglVersion: String = "1.8.0",
        sessionBusy: @escaping @Sendable () -> Bool = { false },
        openURL: @escaping @Sendable (String) -> Bool = { _ in false },
        emit: (@Sendable (AnalogSnapshot) -> Void)? = nil
    ) -> AnalogController {
        let base = baseDirectory ?? defaultAnalogBase()
        let channelStore = ChannelStore(
            baseDirectory: base.appendingPathComponent("channel"),
            builtinPath: builtinChannel,
            gglVersion: gglVersion
        )
        let packageStore = PackageStore(baseDirectory: base.appendingPathComponent("packages"))
        let runner: AnalogRunner
        if let pythonPath {
            runner = AnalogRunner(base: base, program: runnerProgram(python: pythonPath))
        } else {
            runner = AnalogRunner(base: base, program: ["swift-analog-cli"], launcher: SwiftAnalogLauncher())
        }

        let deps = AnalogController.Dependencies(
            usbCensus: {
                AnalogUSBCensusEntry.from(try bus.devices())
            },
            guardPresent: {
                ((try? bus.devices()) ?? []).contains(where: \.runsTinkerglass)
            },
            assistantRunning: {
                do {
                    try bus.checkForAssistant()
                    return false
                } catch USBError.assistantRuns {
                    return true
                } catch {
                    return true
                }
            },
            adbPath: adbPath,
            adbFactory: { path in LiveAnalogADB(adbPath: path) },
            adbVersion: { path in LiveAnalogADB(adbPath: path).version() },
            reach: { adbSession, busName in
                try reachServiceMode(bus: bus, busName: busName, adb: adbSession)
            },
            askModel: { busName in
                askModelOverUSB(bus: bus, busName: busName)
            },
            channel: { channelStore.refresh() },
            sessionBusy: sessionBusy,
            openURL: openURL
        )
        return AnalogController(runner: runner, packages: packageStore, dependencies: deps, emit: emit)
    }

    private static func askModelOverUSB<Bus: USBBus>(bus: Bus, busName: String) -> String? {
        let signal = StopSignal()
        guard let goggles = try? GogglesConnection(on: bus, named: busName, clock: signal),
              !goggles.device.isInServiceMode else { return nil }
        switch try? goggles.identify() {
        case .goggles3(let answer): return answer.model.rawValue
        case .refused(_, _):
            if case .other(let m) = goggles.device.verdict { return m?.rawValue }
            return nil
        default: return nil
        }
    }

    private static func reachServiceMode<Bus: USBBus>(bus: Bus, busName: String, adb: any AnalogADBSession) throws {
        do { try bus.checkForAssistant() } catch USBError.assistantRuns(let text) {
            throw NotReadError("dji_assistant", text)
        }
        let signal = StopSignal()
        let goggles = try GogglesConnection(on: bus, named: busName, clock: signal)
        if goggles.device.runsTinkerglass { throw NotReadError("usb_guard") }
        if !goggles.device.isInServiceMode {
            switch try goggles.identify() {
            case .goggles3:
                let switched = try goggles.enableServiceMode(log: { _ in })
                guard switched else { throw NotReadError("reach", "service mode failed") }
            case .refused(let name, _):
                throw NotReadError("wrong_model", name)
            case .silent:
                throw NotReadError("reach", "goggles silent on USB")
            }
        }
        // Poll adb for up to 30 s for the device to appear online.
        for _ in 0..<60 {
            if let rows = try? adb.devices(), rows.count == 1, rows[0].state == "device" {
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw NotReadError("no_adb", "adb did not see the goggles after service mode")
    }
}
