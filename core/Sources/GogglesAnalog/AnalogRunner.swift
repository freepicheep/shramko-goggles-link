// The analog runner: executes one verb of a checked menu-cli/1 package at a time, never ending a run by force.
// Ported from gui/analog_runner.py (`Runner`, `Run`, `PowerBlock`). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

#if os(Windows)
import WinSDK
#endif

public struct AnalogBusyError: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

public protocol AnalogPowerBlock: Sendable {
    func begin(reason: String)
    func end()
}

/// Keeps the system awake during write verbs (`SetThreadExecutionState` on Windows; optional window shutdown hooks).
public final class SystemPowerBlock: AnalogPowerBlock {
    private let shutdownCreate: (@Sendable (String) -> Void)?
    private let shutdownDestroy: (@Sendable () -> Void)?

    public init(
        shutdownCreate: (@Sendable (String) -> Void)? = nil,
        shutdownDestroy: (@Sendable () -> Void)? = nil
    ) {
        self.shutdownCreate = shutdownCreate
        self.shutdownDestroy = shutdownDestroy
    }

    public func begin(reason: String) {
        #if os(Windows)
        _ = SetThreadExecutionState(EXECUTION_STATE(ES_CONTINUOUS | ES_SYSTEM_REQUIRED))
        #endif
        shutdownCreate?(reason)
    }

    public func end() {
        #if os(Windows)
        _ = SetThreadExecutionState(EXECUTION_STATE(ES_CONTINUOUS))
        #endif
        shutdownDestroy?()
    }
}

public struct AnalogRunParams: Equatable, Sendable {
    public let entry: URL
    public let adb: URL
    public let expectDevice: String
    public let expectIncremental: String
    public let writes: [String]?
    public let acceptRisk: Bool
    public let label: String

    public init(
        entry: URL,
        adb: URL,
        expectDevice: String,
        expectIncremental: String,
        writes: [String]?,
        acceptRisk: Bool,
        label: String
    ) {
        self.entry = entry
        self.adb = adb
        self.expectDevice = expectDevice
        self.expectIncremental = expectIncremental
        self.writes = writes
        self.acceptRisk = acceptRisk
        self.label = label
    }

    func withAcceptRisk(_ value: Bool) -> AnalogRunParams {
        AnalogRunParams(
            entry: entry, adb: adb, expectDevice: expectDevice, expectIncremental: expectIncremental,
            writes: writes, acceptRisk: value, label: label
        )
    }
}

public enum AnalogRunnerEvent: Sendable {
    case started(AnalogRun)
    case line(AnalogRun, String)
    case stillWorking(AnalogRun)
    case stopRequested(AnalogRun)
    case refused(AnalogRun, String)
    case finished(AnalogRun)
}

public final class AnalogRun: Sendable {
    public static let logTailLines = 200

    struct State: Sendable {
        var pid: Int32?
        var rc: Int32?
        var final: [String: JSONValue]?
        var outcome: RunOutcome?
        var code: String?
        var status: AnalogRun?
        var stopRun: AnalogRun?
        var spawned = false
        var stopRequested = false
        var stillWorking = false
        var readerBroken = false
        var lines: [String] = []
        var closed = false
        var partial = Data()
        var readOffset: UInt64 = 0
        var isDone = false
        var isStarted = false
    }

    public let verb: AnalogVerb
    public let params: AnalogRunParams
    public let runDir: URL
    private let state = Locked(State())
    private let doneCondition = NSCondition()
    private let startedCondition = NSCondition()

    public var label: String { params.label }
    public var isWrite: Bool { verb.isWrite }

    public var pid: Int32? { state.value.pid }
    public var rc: Int32? { state.value.rc }
    public var final: [String: JSONValue]? { state.value.final }
    public var outcome: RunOutcome? { state.value.outcome }
    public var code: String? { state.value.code }
    public var status: AnalogRun? { state.value.status }
    public var stopRun: AnalogRun? { state.value.stopRun }
    public var spawned: Bool { state.value.spawned }
    public var stopRequested: Bool { state.value.stopRequested }
    public var stillWorking: Bool { state.value.stillWorking }
    public var lines: [String] { state.value.lines }
    public var isDone: Bool { state.value.isDone }

    init(verb: AnalogVerb, params: AnalogRunParams, runDir: URL) {
        self.verb = verb
        self.params = params
        self.runDir = runDir
    }

    func update<R>(_ body: (inout State) -> R) -> R { state.with(body) }

    func markStarted() {
        startedCondition.lock()
        state.with { $0.isStarted = true }
        startedCondition.broadcast()
        startedCondition.unlock()
    }

    func waitStarted() {
        startedCondition.lock()
        while !state.value.isStarted { startedCondition.wait() }
        startedCondition.unlock()
    }

    func markDone() {
        doneCondition.lock()
        state.with { $0.isDone = true }
        doneCondition.broadcast()
        doneCondition.unlock()
    }

    @discardableResult
    public func wait(timeout: Double? = nil) -> Bool {
        doneCondition.lock()
        defer { doneCondition.unlock() }
        if let timeout {
            let limit = Date(timeIntervalSinceNow: timeout)
            while !state.value.isDone {
                if !doneCondition.wait(until: limit) { return state.value.isDone }
            }
            return true
        }
        while !state.value.isDone { doneCondition.wait() }
        return true
    }
}

/// Runs one analog verb at a time with pre-spawn adb check, journal, power block, stop.request + `end` chaining,
/// and restore verb + `status` verification.
public final class AnalogRunner: Sendable {
    public static let entryName = "analog-package.json"
    public static let validEntryNames: Set<String> = ["analog-package.json", "analog_cli.py", "analog-cli", "analog-cli.exe"]
    public static let runLog = "run.log"
    public static let stopFile = "stop.request"
    public static let stillWorkingSeconds = 600.0

    private struct RunnerState: Sendable {
        var current: AnalogRun?
        var session: AnalogRunParams?
        var isIdle = true
        var finishing = 0
        var adbDevices: (@Sendable () -> [String])?
        var onEvent: (@Sendable (AnalogRunnerEvent) -> Void)?
    }

    public let base: URL
    public let runsDir: URL
    public let lockPath: URL
    public let journal: AnalogJournal
    public let program: [String]
    private let launcher: any AnalogProcessLauncher
    private let startTime: @Sendable (Int32) -> Int64?
    private let power: any AnalogPowerBlock
    private let clock: @Sendable () -> Double
    private let sleep: @Sendable (Double) -> Void
    private let pollSeconds: Double
    private let stillWorkingSeconds: Double
    private let state: Locked<RunnerState>
    private let idleCondition = NSCondition()

    public init(
        base: URL? = nil,
        program: [String],
        lockPath: URL? = nil,
        adbDevices: (@Sendable () -> [String])? = nil,
        launcher: any AnalogProcessLauncher = SystemProcessLauncher(),
        startTime: (@Sendable (Int32) -> Int64?)? = nil,
        power: any AnalogPowerBlock = SystemPowerBlock(),
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
        sleep: @escaping @Sendable (Double) -> Void = { Thread.sleep(forTimeInterval: $0) },
        onEvent: (@Sendable (AnalogRunnerEvent) -> Void)? = nil,
        pollSeconds: Double = 0.2,
        stillWorkingSeconds: Double = AnalogRunner.stillWorkingSeconds
    ) {
        let baseDir = base ?? defaultAnalogBase()
        self.base = baseDir
        self.runsDir = baseDir.appendingPathComponent("runs")
        self.lockPath = lockPath ?? AnalogLock.defaultLockPath()
        self.journal = AnalogJournal(path: baseDir.appendingPathComponent("journal.json"), startTime: startTime)
        self.program = program
        self.launcher = launcher
        self.startTime = startTime ?? AnalogJournal.processStartTime
        self.power = power
        self.clock = clock
        self.sleep = sleep
        self.pollSeconds = pollSeconds
        self.stillWorkingSeconds = stillWorkingSeconds
        self.state = Locked(RunnerState(adbDevices: adbDevices, onEvent: onEvent))
    }

    public func setADBDevices(_ provider: (@Sendable () -> [String])?) {
        state.with { $0.adbDevices = provider }
    }

    public func setOnEvent(_ handler: (@Sendable (AnalogRunnerEvent) -> Void)?) {
        state.with { $0.onEvent = handler }
    }

    public var isBusy: Bool { !state.value.isIdle }
    public var current: AnalogRun? { state.value.current }
    public var session: AnalogRunParams? { state.value.session }

    /// Validates parameters before launching a verb.
    public static func validateParams(
        verb: AnalogVerb,
        entry: URL,
        adb: URL,
        expectDevice: String,
        expectIncremental: String,
        writes: [String]? = nil,
        acceptRisk: Bool = false,
        label: String? = nil
    ) throws(AnalogRunError) -> AnalogRunParams {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard validEntryNames.contains(entry.lastPathComponent), entry.path.hasPrefix("/") || entry.path.dropFirst().hasPrefix(":"),
              fm.fileExists(atPath: entry.path, isDirectory: &isDir), !isDir.boolValue else {
            throw AnalogRunError("the package entry must be an absolute path to a valid menu-cli/1 entry")
        }
        guard fm.fileExists(atPath: adb.path, isDirectory: &isDir), !isDir.boolValue else {
            throw AnalogRunError("--adb must be an absolute path to an existing adb")
        }
        guard Verdict.serialOK(expectDevice) else {
            throw AnalogRunError("--expect-device needs the serial the read path saw")
        }
        guard Verdict.incrementalOK(expectIncremental) else {
            throw AnalogRunError("--expect-incremental needs the firmware build the read path saw")
        }
        let resolvedLabel: String
        if let label {
            resolvedLabel = label
        } else {
            let df = DateFormatter()
            df.calendar = Calendar(identifier: .gregorian)
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyyMMdd-HHmmss"
            let hex = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)).lowercased()
            resolvedLabel = "gl-\(df.string(from: Date()))-\(hex)"
        }
        guard Verdict.labelOK(resolvedLabel) else {
            throw AnalogRunError("--label must be 1-40 of A-Z a-z 0-9 . _ -")
        }
        return AnalogRunParams(
            entry: entry, adb: adb, expectDevice: expectDevice, expectIncremental: expectIncremental,
            writes: writes, acceptRisk: acceptRisk && verb != .status, label: resolvedLabel
        )
    }

    public func cliArguments(verb: AnalogVerb, params: AnalogRunParams, runDir: URL) -> [String] {
        var args = [
            verb.rawValue, "--json",
            "--adb", params.adb.path,
            "--out", runDir.path,
            "--expect-device", params.expectDevice,
            "--expect-incremental", params.expectIncremental,
            "--label", params.label,
            "--no-service-mode",
        ]
        if params.acceptRisk && verb != .status {
            args.append("--accept-risk")
        }
        return args
    }

    public func start(
        verb: AnalogVerb,
        package: PreparedPackage,
        adb: URL,
        expectDevice: String,
        expectIncremental: String,
        writes: [String]? = nil,
        acceptRisk: Bool = false,
        label: String? = nil
    ) throws -> AnalogRun {
        let params = try Self.validateParams(
            verb: verb, entry: package.entry, adb: adb,
            expectDevice: expectDevice, expectIncremental: expectIncremental,
            writes: writes, acceptRisk: acceptRisk, label: label
        )
        return try launch(verb: verb, params: params)
    }

    /// Requests stop of an active `try` (writing `stop.request` and chaining `end` once `try` exits)
    /// or ends an active Try session immediately. No-op during any write verb or `status`.
    @discardableResult
    public func requestStop() -> AnalogRun? {
        let decision: (cur: AnalogRun?, writeStop: Bool, waitForIdle: Bool) = state.with { s in
            if let cur = s.current {
                if cur.verb == .try {
                    let shouldWrite = cur.update { st -> Bool in
                        guard !st.closed else { return false }
                        if !st.stopRequested {
                            st.stopRequested = true
                            return true
                        }
                        return false
                    }
                    if !cur.update({ $0.closed }) {
                        return (cur, shouldWrite, false)
                    }
                    return (cur, false, true)
                }
                return (nil, false, false)
            }
            return (nil, false, false)
        }
        if let cur = decision.cur, !decision.waitForIdle {
            if decision.writeStop {
                let stopURL = cur.runDir.appendingPathComponent(Self.stopFile)
                try? Data("stop\n".utf8).write(to: stopURL)
                emit(.stopRequested(cur))
            }
            return cur
        }
        if decision.waitForIdle {
            waitIdle()
        }
        let sessionParams: AnalogRunParams? = state.with { s in
            guard s.current == nil, let ses = s.session else { return nil }
            return ses.withAcceptRisk(true)
        }
        guard let sessionParams else { return nil }
        return try? launch(verb: .end, params: sessionParams)
    }

    /// Window close: during `try` sends one Stop and waits; during a write verb sends no Stop and waits.
    @discardableResult
    public func close(timeout: Double? = nil, stopSession: Bool = false) -> Bool {
        let (cur, hasSession) = state.with { ($0.current, $0.session != nil) }
        if let cur, cur.verb == .try, !cur.isDone {
            _ = requestStop()
        } else if stopSession && cur == nil && hasSession {
            _ = requestStop()
        }
        return waitIdle(timeout: timeout)
    }

    @discardableResult
    public func waitIdle(timeout: Double? = nil) -> Bool {
        func settled() -> Bool {
            let s = state.value
            return s.isIdle && s.finishing == 0
        }
        idleCondition.lock()
        defer { idleCondition.unlock() }
        if let timeout {
            let limit = Date(timeIntervalSinceNow: timeout)
            while !settled() {
                if !idleCondition.wait(until: limit) { return settled() }
            }
            return true
        }
        while !settled() { idleCondition.wait() }
        return true
    }

    // MARK: - Internals

    private func emit(_ event: AnalogRunnerEvent) {
        state.value.onEvent?(event)
    }

    private func newRun(verb: AnalogVerb, params: AnalogRunParams) throws -> AnalogRun {
        try FileManager.default.createDirectory(at: runsDir, withIntermediateDirectories: true)
        let suffix = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(4)).lowercased()
        let dir = runsDir.appendingPathComponent("\(params.label)-\(verb.rawValue)-\(suffix)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        return AnalogRun(verb: verb, params: params, runDir: dir)
    }

    private func launch(verb: AnalogVerb, params: AnalogRunParams) throws -> AnalogRun {
        let run: AnalogRun = try state.with { s in
            if s.current != nil || !s.isIdle {
                throw AnalogBusyError("an analog step is still running")
            }
            if journal.live() != nil {
                throw AnalogBusyError("an analog step of another window is still running")
            }
            let r = try newRun(verb: verb, params: params)
            s.current = r
            s.isIdle = false
            return r
        }
        Thread.detachNewThread { self.chain(run) }
        run.waitStarted()
        return run
    }

    private func chain(_ run: AnalogRun) {
        defer {
            run.markStarted()
            state.with { s in
                s.current = nil
                s.isIdle = true
                s.finishing += 1
            }
            run.markDone()
            emit(.finished(run))
            idleCondition.lock()
            state.with { s in s.finishing -= 1 }
            idleCondition.broadcast()
            idleCondition.unlock()
        }
        do {
            execute(run)
            if run.verb == .try {
                let shouldStop: Bool = state.with { s in
                    let (stopReq, spawned, outcome) = run.update { st -> (Bool, Bool, RunOutcome?) in
                        st.closed = true
                        return (st.stopRequested, st.spawned, st.outcome)
                    }
                    let stop = stopReq && spawned
                    if !stop && outcome == .done {
                        s.session = run.params
                    }
                    return stop
                }
                if shouldStop {
                    let end = try newRun(verb: .end, params: run.params.withAcceptRisk(true))
                    state.with { s in
                        run.update { $0.stopRun = end }
                        s.current = end
                    }
                    execute(end)
                    end.markDone()
                    if end.outcome == .restored {
                        state.with { $0.session = nil }
                    }
                }
            } else if run.verb == .end && run.outcome == .restored {
                state.with { $0.session = nil }
            }
        } catch {
            run.update { st in
                if st.outcome == nil { st.outcome = .failed }
                if st.code == nil { st.code = "runner: \(error)" }
            }
        }
    }

    private func devicesNow() -> [String] {
        state.value.adbDevices?() ?? []
    }

    private func execute(_ run: AnalogRun) {
        if !devicesNow().contains(run.params.expectDevice) {
            run.update { st in
                st.outcome = run.verb.isRestore ? .notRestored : .refused
                st.code = "no_device"
            }
            run.markStarted()
            emit(.refused(run, "no_device"))
            return
        }
        if run.isWrite {
            power.begin(reason: "Shramko Goggles Link: analog \(run.verb.rawValue) is writing to the goggles")
        }
        defer {
            if run.isWrite { power.end() }
        }
        spawnAndWait(run)
        if !run.spawned {
            run.update { st in
                st.outcome = run.verb.isRestore ? .notRestored : .failed
                if st.code == nil { st.code = "spawn" }
            }
            return
        }
        let logText = readLogText(run)
        let (outcome, code) = Verdict.judge(
            verb: run.verb, rc: run.rc ?? 1, final: run.final,
            writes: run.params.writes, logText: logText
        )
        run.update { st in
            st.outcome = outcome
            st.code = code
        }
        if run.verb.isRestore && outcome == .restored {
            guard let stRun = try? newRun(verb: .status, params: run.params.withAcceptRisk(false)) else {
                run.update { $0.outcome = .notRestored; $0.code = "status_disagrees" }
                return
            }
            run.update { $0.status = stRun }
            execute(stRun)
            stRun.markDone()
            if !(stRun.spawned && Verdict.statusAgrees(for: run.verb, rc: stRun.rc ?? 1,
                                                       final: stRun.final, logText: readLogText(stRun))) {
                run.update { $0.outcome = .notRestored; $0.code = "status_disagrees" }
            }
        }
    }

    private func spawnAndWait(_ run: AnalogRun) {
        guard let exe = program.first else {
            run.update { $0.code = "spawn: no program" }
            run.markStarted()
            return
        }
        let pkgDir = run.params.entry.deletingLastPathComponent().path
        let argv = Array(program.dropFirst()) + [pkgDir] + cliArguments(verb: run.verb, params: run.params, runDir: run.runDir)
        let started = Date().timeIntervalSince1970
        let initialRec = JournalRecord(
            pid: nil, createTime: nil, verb: run.verb.rawValue,
            runDir: run.runDir.path, label: run.label, started: started
        )
        try? journal.write(initialRec)
        let logURL = run.runDir.appendingPathComponent(Self.runLog)
        let env = AnalogEnvironment.childEnvironment(lockPath: lockPath)
        let proc: any AnalogChildProcess
        do {
            proc = try launcher.launch(
                executable: exe, arguments: argv, workingDirectory: run.runDir,
                environment: env, logFile: logURL
            )
        } catch {
            journal.clear()
            run.update { $0.code = "spawn: \(error)" }
            run.markStarted()
            return
        }
        run.update { $0.pid = proc.pid; $0.spawned = true }
        let liveRec = JournalRecord(
            pid: proc.pid, createTime: startTime(proc.pid), verb: run.verb.rawValue,
            runDir: run.runDir.path, label: run.label, started: started
        )
        try? journal.write(liveRec)
        run.markStarted()
        emit(.started(run))

        let t0 = clock()
        var exitCode: Int32 = 1
        while true {
            let polled = proc.poll()
            tailLog(run, logURL: logURL)
            if let polled {
                exitCode = polled
                break
            }
            if !run.stillWorking && (clock() - t0) >= stillWorkingSeconds {
                run.update { $0.stillWorking = true }
                emit(.stillWorking(run))
            }
            sleep(pollSeconds)
        }
        tailLog(run, logURL: logURL)
        journal.clear()
        let final = Verdict.parseFinal(finalLine(run, logURL: logURL))
        run.update { $0.rc = exitCode; $0.final = final }
    }

    private func tailLog(_ run: AnalogRun, logURL: URL) {
        if run.update({ $0.readerBroken }) { return }
        guard let handle = try? FileHandle(forReadingFrom: logURL) else { return }
        defer { try? handle.close() }
        let offset = run.update { $0.readOffset }
        do {
            try handle.seek(toOffset: offset)
            guard let chunk = try handle.read(upToCount: 1 << 16), !chunk.isEmpty else { return }
            let emitted: [String] = run.update { st in
                st.readOffset += UInt64(chunk.count)
                var buf = st.partial
                buf.append(chunk)
                var out: [String] = []
                var start = buf.startIndex
                while let nl = buf[start...].firstIndex(of: 0x0A) {
                    var slice = buf[start..<nl]
                    if slice.last == 0x0D { slice = slice.dropLast() }
                    let line = String(decoding: slice, as: UTF8.self)
                    st.lines.append(line)
                    if st.lines.count > AnalogRun.logTailLines {
                        st.lines.removeFirst(st.lines.count - AnalogRun.logTailLines)
                    }
                    out.append(line)
                    start = buf.index(after: nl)
                }
                let rem = buf[start...]
                st.partial = rem.count > Verdict.maxFinalLine ? Data(rem.suffix(Verdict.maxFinalLine)) : Data(rem)
                return out
            }
            for line in emitted { emit(.line(run, line)) }
        } catch {
            run.update { $0.readerBroken = true }
        }
    }

    private func finalLine(_ run: AnalogRun, logURL: URL) -> String? {
        let markerURL = run.runDir.appendingPathComponent(AnalogJournal.doneMarker)
        if let data = try? Data(contentsOf: markerURL),
           let doc = try? StrictJSON.parse(data, asciiOnly: false),
           let last = doc["last_stdout"]?.stringValue {
            return last
        }
        let text = Self.tailText(logURL)
        return text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .last { !$0.isEmpty }
    }

    private func readLogText(_ run: AnalogRun) -> String {
        Self.tailText(run.runDir.appendingPathComponent(Self.runLog))
    }

    private static func tailText(_ url: URL, cap: Int = 1 << 20) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        let start = end > UInt64(cap) ? end - UInt64(cap) : 0
        try? handle.seek(toOffset: start)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
