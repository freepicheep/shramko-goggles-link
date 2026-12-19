// The Analog FPV panel state machine: open, check, start (Try), install (Keep + usb-off), update
// (remove -> power cycle -> install -> usb-off), stop, remove, boot, usb-off, clean-up, retry-restore,
// cancel, closing, pc-screen gate and report context.
// Ported from gui/analog.py (`AnalogApi`). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

public enum AnalogPanelState: String, CaseIterable, Sendable {
    case idle, checking, downloading, verifying, starting, running, writing, stopping, installed
    case restored, removed, notAsDeclared = "not_as_declared", notRestored = "not_restored", error
    case powerCycle = "power_cycle"

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .starting, .writing, .stopping, .powerCycle: true
        default: false
        }
    }
}

public struct AnalogNews: Equatable, Sendable {
    public let version: String
    public let headline: String?
    public let statusText: String?
    public let limits: [String]
    public let notesURL: String?
    public let colour: Bool?
    public let fwName: String?
    public let source: ChannelSource?
    public let date: String

    public init(
        version: String, headline: String? = nil, statusText: String? = nil, limits: [String] = [],
        notesURL: String? = nil, colour: Bool? = nil, fwName: String? = nil,
        source: ChannelSource? = nil, date: String = ""
    ) {
        self.version = version
        self.headline = headline
        self.statusText = statusText
        self.limits = limits
        self.notesURL = notesURL
        self.colour = colour
        self.fwName = fwName
        self.source = source
        self.date = date
    }
}

public struct AnalogSnapshot: Equatable, Sendable {
    public let state: AnalogPanelState
    public let stillWorking: Bool
    public let step: [String: JSONValue]?
    public let lastCode: String?
    public let last: RunFacts?
    public let row: RowDecision
    public let news: AnalogNews?
    public let read: PanelRead?
    public let goggles: String?

    public init(
        state: AnalogPanelState, stillWorking: Bool = false, step: [String: JSONValue]? = nil,
        lastCode: String? = nil, last: RunFacts? = nil, row: RowDecision,
        news: AnalogNews? = nil, read: PanelRead? = nil, goggles: String? = nil
    ) {
        self.state = state
        self.stillWorking = stillWorking
        self.step = step
        self.lastCode = lastCode
        self.last = last
        self.row = row
        self.news = news
        self.read = read
        self.goggles = goggles
    }
}

public struct AnalogAnswer: Equatable, Sendable {
    public let ok: Bool
    public let code: String?
    public let pending: Bool
    public let label: String?
    public let url: String?
    public let snapshot: AnalogSnapshot?

    public static func success(_ snapshot: AnalogSnapshot? = nil, pending: Bool = false, label: String? = nil, url: String? = nil) -> AnalogAnswer {
        AnalogAnswer(ok: true, code: nil, pending: pending, label: label, url: url, snapshot: snapshot)
    }

    public static func failure(_ code: String, snapshot: AnalogSnapshot? = nil, url: String? = nil) -> AnalogAnswer {
        AnalogAnswer(ok: false, code: code, pending: false, label: nil, url: url, snapshot: snapshot)
    }
}

public struct AnalogReportContext: Equatable, Sendable {
    public let analogVersion: String?
    public let firmware: String?
    public let mode: String?
    public let states: [AnalogPanelState]
    public let runLog: [String]
}

/// Complete Analog FPV panel controller with injectable USB, adb, channel, package store, runner and system hooks.
public final class AnalogController: @unchecked Sendable {
    public struct Dependencies: Sendable {
        public var usbCensus: @Sendable () throws -> [AnalogUSBCensusEntry]
        public var guardPresent: @Sendable () -> Bool
        public var assistantRunning: @Sendable () throws -> Bool
        public var adbPath: URL
        public var adbFactory: @Sendable (URL) -> any AnalogADBSession
        public var adbVersion: @Sendable (URL) -> String?
        public var reach: @Sendable (any AnalogADBSession, String) throws -> Void
        public var askModel: @Sendable (String) -> String?
        public var channel: @Sendable () -> ChannelView?
        public var sessionBusy: @Sendable () -> Bool
        public var pidAlive: @Sendable (Int32) -> Bool
        public var cliADB: @Sendable (URL, String) throws -> URL
        public var openURL: @Sendable (String) -> Bool
        public var clock: @Sendable () -> Double
        public var sleep: @Sendable (Double) -> Void
        public var pollSeconds: Double
        public var readFreshSeconds: Double
        public var updateWaitSeconds: Double

        public init(
            usbCensus: @escaping @Sendable () throws -> [AnalogUSBCensusEntry],
            guardPresent: @escaping @Sendable () -> Bool = { false },
            assistantRunning: @escaping @Sendable () throws -> Bool = { false },
            adbPath: URL,
            adbFactory: @escaping @Sendable (URL) -> any AnalogADBSession,
            adbVersion: @escaping @Sendable (URL) -> String?,
            reach: @escaping @Sendable (any AnalogADBSession, String) throws -> Void,
            askModel: @escaping @Sendable (String) -> String? = { _ in nil },
            channel: @escaping @Sendable () -> ChannelView?,
            sessionBusy: @escaping @Sendable () -> Bool = { false },
            pidAlive: @escaping @Sendable (Int32) -> Bool = { AnalogJournal.processStartTime($0) != nil },
            cliADB: @escaping @Sendable (URL, String) throws -> URL = { try AnalogEnvironment.adbCopy(bundledADB: $0, version: $1) },
            openURL: @escaping @Sendable (String) -> Bool = { _ in false },
            clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime },
            sleep: @escaping @Sendable (Double) -> Void = { Thread.sleep(forTimeInterval: $0) },
            pollSeconds: Double = 1.0,
            readFreshSeconds: Double = 60.0,
            updateWaitSeconds: Double = 15.0 * 60.0
        ) {
            self.usbCensus = usbCensus
            self.guardPresent = guardPresent
            self.assistantRunning = assistantRunning
            self.adbPath = adbPath
            self.adbFactory = adbFactory
            self.adbVersion = adbVersion
            self.reach = reach
            self.askModel = askModel
            self.channel = channel
            self.sessionBusy = sessionBusy
            self.pidAlive = pidAlive
            self.cliADB = cliADB
            self.openURL = openURL
            self.clock = clock
            self.sleep = sleep
            self.pollSeconds = pollSeconds
            self.readFreshSeconds = readFreshSeconds
            self.updateWaitSeconds = updateWaitSeconds
        }
    }

    private struct Pin: Equatable {
        let serial: String
        let transport: String
        let busKey: String?
        let chosen: String?
    }

    private struct UpdatePlan {
        let oldVersion: String?
        let newVersion: String
        let offer: ChannelOffer
    }

    private struct FactSnapshot {
        let tryUp: JSONValue?
        let tryOn: JSONValue?
        let keep: Bool
        let cycle: Bool
    }

    private struct Refused: Error { let code: String }
    private struct Cancelled: Error {}

    private let runner: AnalogRunner
    private let packages: PackageStore
    private let deps: Dependencies
    private let slot: UsbSlot
    private let emit: (@Sendable (AnalogSnapshot) -> Void)?
    private let statePath: URL
    private let lock = NSRecursiveLock()

    private var state: AnalogPanelState = .idle
    private var stillWorking = false
    private var view: ChannelView?
    private var usb = AnalogUSBFacts(usb: "none")
    private var usbGuard = false
    private var bus: String?
    private var runKey: String?
    private var preFacts: FactSnapshot?
    private var chosen: String?
    private var pin: Pin?
    private var read: PanelRead?
    private var readAt: Double?
    private var readSeq: Int = 0
    private var nrSeq: Int = 0
    private var seq: Int = 0
    private var gatePCScreen = false
    private var gateDJIAssistant = false
    private var gateLockHeld = false
    private var adb: (any AnalogADBSession)?
    private var adbVer: String?
    private var pendingStop = false
    private let cancelled = Locked(false)
    private var updatePlan: UpdatePlan?
    private var step: [String: JSONValue]?
    private var history: [AnalogPanelState] = []
    private var lastCode: String?
    private var lastRun: RunFacts?
    private var pkg: PreparedPackage?
    private var runVersion: String?
    private var serial: String?
    private var incremental: String?
    private var cliADBURL: URL?
    private var writes: [String]?
    private var saved: [String: JSONValue] = [:]

    public init(
        runner: AnalogRunner,
        packages: PackageStore,
        dependencies: Dependencies,
        slot: UsbSlot = UsbSlot(),
        emit: (@Sendable (AnalogSnapshot) -> Void)? = nil
    ) {
        self.runner = runner
        self.packages = packages
        self.deps = dependencies
        self.slot = slot
        self.emit = emit
        self.statePath = runner.base.appendingPathComponent(PanelFacts.panelStateFilename)
        self.saved = Self.loadSaved(statePath)
        runner.setADBDevices { [weak self] in self?.adbDevices() ?? [] }
        runner.setOnEvent { [weak self] event in self?.onRunnerEvent(event) }
    }

    // MARK: - Persisted facts

    private static func loadSaved(_ url: URL) -> [String: JSONValue] {
        guard let data = try? Data(contentsOf: url),
              let doc = try? StrictJSON.parse(data, asciiOnly: false),
              let obj = doc.objectValue else { return [:] }
        return obj
    }

    private func save(_ updates: [String: JSONValue]) {
        if saved[PanelFacts.analogSeenKey]?.boolValue != true {
            let triggers = [PanelFacts.keepFactsKey, PanelFacts.powerCycleFactsKey, "try_up",
                            PanelFacts.cycleUnknownKey, "keep"]
            if triggers.contains(where: { PanelFacts.isTruthy(updates[$0]) }) {
                saved[PanelFacts.analogSeenKey] = .bool(true)
            }
        }
        for (k, v) in updates { saved[k] = v }
        try? writeAtomic(data: StrictJSON.encode(.object(saved), pretty: false, asciiOnly: true), to: statePath)
    }

    // MARK: - Snapshot & public queries

    private func setState(_ newState: AnalogPanelState) {
        state = newState
        history.append(newState)
        if history.count > 20 { history.removeFirst(history.count - 20) }
        if let emit {
            emit(snapshotUnlocked())
        }
    }

    public func snapshot(code: String? = nil) -> AnalogSnapshot {
        lock.withLock { snapshotUnlocked(code: code) }
    }

    private func snapshotUnlocked(code: String? = nil) -> AnalogSnapshot {
        var f = factsUnlocked()
        f.codes = [code, lastCode].compactMap { $0 }
        return AnalogSnapshot(
            state: state,
            stillWorking: stillWorking,
            step: step,
            lastCode: lastCode,
            last: lastRun,
            row: RowChoice.chooseRow(f),
            news: newsUnlocked(),
            read: read,
            goggles: usb.usb == "goggles3" ? (bus?.isEmpty == false ? bus : nil) : nil
        )
    }

    private func newsUnlocked() -> AnalogNews? {
        guard let v = view, let ch = v.channel else { return nil }
        var main: OfferCard? = (read?.known == true) ? read?.main : nil
        var fwName: String? = (read?.known == true) ? read?.fwName : nil
        if main == nil && read?.known == true { return nil }
        if main == nil {
            let fws = ch.firmwares.values.filter { $0.device == AnalogUSB.goggles3Device }
            guard let top = fws.max(by: { (Int64($0.incremental) ?? 0) < (Int64($1.incremental) ?? 0) }) else { return nil }
            let g = v.forGoggles(device: AnalogUSB.goggles3Device, incremental: top.incremental)
            if g.known {
                main = g.main.map(OfferCard.init(from:))
                fwName = g.fwName
            }
        }
        guard let main else { return nil }
        return AnalogNews(
            version: main.version, headline: main.headline, statusText: main.statusText,
            limits: Array(main.limits.prefix(6)), notesURL: main.notesURL, colour: main.colour,
            fwName: fwName, source: v.source, date: String(ch.published.prefix(10))
        )
    }

    public func more() -> AnalogAnswer {
        let url: String = lock.withLock {
            if let notes = newsUnlocked()?.notesURL, AnalogChannel.notesURLOK(notes) { return notes }
            return AnalogChannelConstants.repoURL
        }
        let opened = deps.openURL(url)
        return opened ? .success(url: url) : .failure("no_browser", url: url)
    }

    public func facts() -> RowFacts {
        lock.withLock { factsUnlocked() }
    }

    private func factsUnlocked() -> RowFacts {
        var f = RowFacts()
        f.usb = usb.usb
        f.chosen = usb.chosen
        f.model = usb.model
        f.code = usb.code
        f.key = usb.key
        f.adb = usb.adb
        f.asks = usb.asks
        f.guardActive = usb.guardActive
        f.pcScreen = gatePCScreen
        f.djiAssistant = gateDJIAssistant
        f.lockHeld = gateLockHeld
        let nr = PanelFacts.isTruthy(saved["not_restored"])
        let other = nr && restoreElsewhereUnlocked()
        f.journalLive = !runner.isBusy && runner.journal.live() != nil
        if let cur = runner.current {
            f.runner = cur.isWrite ? "write" : (cur.verb == .try ? "try" : nil)
        }
        f.channelPresent = view?.channel != nil
        f.channelProblem = view?.problem?.rawValue
        f.installAllowed = view?.installAllowed ?? false
        f.notRestored = nr && !other
        f.notRestoredOther = other
        f.unfinished = saved["unfinished"]?.stringValue
        f.removed = saved["last"]?.stringValue == "remove"
        f.held = PanelFacts.keepGate(saved: saved, bus: bus) != nil
        f.sizeMB = sizeMBUnlocked()
        f.read = read
        return f
    }

    private func sizeMBUnlocked() -> Double? {
        guard let v = view, let ch = v.channel else { return nil }
        let inc = ch.firmwares.values
            .filter { $0.device == AnalogUSB.goggles3Device }
            .max { (Int64($0.incremental) ?? 0) < (Int64($1.incremental) ?? 0) }?.incremental ?? "0"
        let g = v.forGoggles(device: AnalogUSB.goggles3Device, incremental: inc)
        guard g.known, let main = g.main else { return nil }
        return (Double(main.version.zipSize) / 1e5).rounded() / 10.0
    }

    public func status() -> AnalogAnswer {
        .success(snapshot())
    }

    private func failAnswer(_ code: String) -> AnalogAnswer {
        .failure(code, snapshot: snapshot(code: code))
    }

    // MARK: - Gates & USB

    private func gateUnlocked() -> String? {
        gatePCScreen = false
        gateDJIAssistant = false
        gateLockHeld = false
        if runner.isBusy || runner.journal.live() != nil { return "run_live" }
        if deps.sessionBusy() {
            gatePCScreen = true
            return "pc_screen"
        }
        do {
            if try deps.assistantRunning() {
                gateDJIAssistant = true
                return "dji_assistant"
            }
        } catch {
            gateDJIAssistant = true
            return "dji_assistant"
        }
        if let pid = PanelFacts.lockOwner(runner.lockPath), pid < 0 || deps.pidAlive(pid) {
            gateLockHeld = true
            return "lock_held"
        }
        return nil
    }

    private func chooseUnlocked(_ goggles: String?) {
        let name = AnalogUSB.chosenName(goggles)
        if name == chosen || runner.isBusy || runner.session != nil { return }
        chosen = name
        read = nil
        pin = nil
    }

    @discardableResult
    private func lookUSB() -> AnalogUSBFacts {
        let chosenNow = lock.withLock { chosen }
        let computed: (AnalogUSBFacts, String?)
        do {
            let census = try deps.usbCensus()
            let f = AnalogUSB.usbFacts(census: census, chosen: chosenNow)
            computed = (f, f.usb == "goggles3" ? f.bus : nil)
        } catch {
            computed = (AnalogUSBFacts(usb: "none"), nil)
        }
        return lock.withLock {
            usb = computed.0
            bus = computed.1
            usbGuard = usb.guardActive
            if let r = read, r.ok, r.hasBusKey, !state.isBusy, !runner.isBusy, runner.session == nil,
               (usb.usb != "goggles3" || PanelFacts.busKey(bus) != r.busKey) {
                read = nil
            }
            if let r = read, r.ok, r.guardActive, r.hasBusKey, usb.usb == "goggles3",
               PanelFacts.busKey(bus) == r.busKey {
                usb.guardActive = true
            }
            return usb
        }
    }

    @discardableResult
    private func refreshChannel() -> ChannelView? {
        var v = deps.channel()
        lock.withLock {
            if let ver = adbVer { v?.adbVersion = ver }
            view = v
        }
        return v
    }

    public func open(goggles: String? = nil) -> AnalogAnswer {
        let busySnap: AnalogSnapshot? = lock.withLock {
            if state.isBusy { return snapshotUnlocked() }
            chooseUnlocked(goggles)
            return nil
        }
        if let busySnap { return .success(busySnap) }
        lookUSB()
        refreshChannel()
        return .success(snapshot())
    }

    // MARK: - ADB & reach

    private func adbObj() -> any AnalogADBSession {
        lock.withLock {
            if let adb { return adb }
            let created = deps.adbFactory(deps.adbPath)
            adb = created
            return created
        }
    }

    private func bundledVersion() -> String? {
        if let existing = lock.withLock({ adbVer }) { return existing }
        let ver = deps.adbVersion(deps.adbPath)
        lock.withLock {
            adbVer = ver
            view?.adbVersion = ver
        }
        return ver
    }

    private func adbDevices() -> [String] {
        guard let p = lock.withLock({ pin }) else { return [] }
        do {
            let f = AnalogUSB.usbFacts(census: try deps.usbCensus(), chosen: p.chosen)
            guard f.usb == "goggles3", PanelFacts.busKey(f.bus) == p.busKey else { return [] }
            let a = adbObj()
            let (s, t) = try AnalogUSB.oneADB(a)
            guard s == p.serial, t == p.transport else { return [] }
            a.pin(serial: s, transport: t)
            guard AnalogUSB.strictDevice(AnalogUSB.getprop(a, "ro.product.device")) == AnalogUSB.goggles3Device else { return [] }
            return [s]
        } catch {
            return []
        }
    }

    private func reachChosen(_ a: any AnalogADBSession) throws(NotReadError) {
        let rows = try AnalogUSB.oneADBRows(a)
        let (usbNow, busNow) = lock.withLock { (usb, bus) }
        if rows.count > 1 || (!rows.isEmpty && !usbNow.adb) {
            throw NotReadError("adb_other", "\(rows.count) adb devices")
        }
        guard let busNow, !busNow.isEmpty else { throw NotReadError("no_name") }
        if usbNow.asks {
            if usbNow.adb { return }
            let model = deps.askModel(busNow)
            if model != AnalogUSB.goggles3Code {
                let why = model.flatMap { AnalogUSB.modelNames[$0] } != nil ? "not_goggles3" : "model_unread"
                throw NotReadError(why, model ?? "")
            }
        }
        do {
            try deps.reach(a, busNow)
        } catch let e as NotReadError {
            throw e
        } catch {
            let assistant = (try? deps.assistantRunning()) ?? false
            throw NotReadError(assistant ? "dji_assistant" : "reach", "\(error)")
        }
    }

    // MARK: - Check my goggles

    public func check(goggles: String? = nil) -> AnalogAnswer {
        let pre: (fail: String?, modelOnly: Bool) = lock.withLock {
            if state.isBusy { return ("busy", false) }
            chooseUnlocked(goggles)
            _ = lookUSB()
            var why = gateUnlocked()
            let modelOnly = why == nil && usb.usb == "model_unread" && usb.adb
            if why == nil && usb.usb != "goggles3" && !modelOnly {
                why = "usb_" + usb.usb
            }
            if why == nil && !slot.take(owner: self, busy: deps.sessionBusy) {
                gatePCScreen = true
                why = "pc_screen"
            }
            if let why { return (why, false) }
            read = nil
            cancelled.value = false
            setState(.checking)
            return (nil, modelOnly)
        }
        if let fail = pre.fail { return failAnswer(fail) }

        var code: String?
        defer { slot.release(owner: self) }
        do {
            if pre.modelOnly {
                let r = readModelOnly()
                lock.withLock {
                    read = r
                    setState(.idle)
                }
                return .success(snapshot())
            }
            refreshChannel()
            var r = try readGoggles()
            lock.withLock {
                read = r
                if r.ok { markReadUnlocked() }
            }
            if r.ok {
                let keyBefore = r.busKey
                lookUSB()
                lock.withLock {
                    if PanelFacts.busKey(bus) != keyBefore {
                        r = PanelRead(ok: false, why: "changed", guardActive: r.guardActive)
                        read = r
                        lastCode = "changed"
                        code = "changed"
                    }
                }
            }
            lock.withLock {
                if let cur = read, cur.ok, cur.statusOutcome == .done {
                    noteKeepUnlocked(key: cur.busKey, state: cur.state)
                    noteStockUnlocked(cur)
                    noteSeenUnlocked(cur)
                }
                if read?.why == "dji_assistant" {
                    gateDJIAssistant = true
                    code = "dji_assistant"
                }
                setState(.idle)
            }
        } catch is Cancelled {
            lock.withLock {
                read = PanelRead(ok: false, why: "cancelled")
                lastCode = "cancelled"
                code = "cancelled"
                setState(.idle)
            }
        } catch {
            lock.withLock {
                read = PanelRead(ok: false, why: "error", detail: "\(error)")
                setState(.idle)
            }
        }
        return code.map(failAnswer) ?? .success(snapshot())
    }

    private func readModelOnly() -> PanelRead {
        let a = adbObj()
        let usbKey = lock.withLock { usb.key }
        do {
            let (s, t) = try AnalogUSB.oneADB(a)
            a.pin(serial: s, transport: t)
            let device = AnalogUSB.strictDevice(AnalogUSB.getprop(a, "ro.product.device"))
            var r = device.flatMap { AnalogUSB.readOtherModel(a, device: $0) }
                ?? PanelRead(ok: false, why: "model_unread", detail: device ?? "", guardActive: false)
            r.usbKey = usbKey
            return r
        } catch let e {
            return PanelRead(ok: false, why: e.why, detail: e.detail, usbKey: usbKey, guardActive: false)
        }
    }

    private func readGoggles() throws -> PanelRead {
        let a = adbObj()
        var guardNow = lock.withLock { usbGuard }
        if !guardNow { guardNow = deps.guardPresent() }
        let id: VerifiedADBIdentity
        do {
            if guardNow {
                let rows = try AnalogUSB.oneADBRows(a)
                if rows.isEmpty { throw NotReadError("guard_no_adb") }
            } else {
                try reachChosen(a)
            }
            id = try AnalogUSB.identity(a)
        } catch let e as NotReadError {
            if e.why == "wrong_model", let other = AnalogUSB.readOtherModel(a, device: e.detail, guardActive: guardNow) {
                return other
            }
            return PanelRead(ok: false, why: e.why, detail: e.detail, guardActive: guardNow)
        }
        let bKey = lock.withLock {
            let bk = PanelFacts.busKey(bus)
            pin = Pin(serial: id.serial, transport: id.transport, busKey: bk, chosen: chosen)
            usb.guardActive = guardNow
            return bk
        }
        guard Verdict.serialOK(id.serial) else {
            return PanelRead(ok: false, why: "serial", detail: "", guardActive: guardNow)
        }
        _ = bundledVersion()
        let v = lock.withLock { view }
        let g = (v?.channel != nil) ? v!.forGoggles(device: id.device, incremental: id.incremental)
            : GogglesChannelInfo(known: false, key: "\(id.device)/\(id.incremental)", fwName: nil, fwList: [], main: nil, others: [])
        var r = PanelRead(
            ok: true, serial: id.serial, transport: id.transport, device: id.device, incremental: id.incremental,
            guardActive: guardNow, state: nil, known: g.known, hasBusKey: true, busKey: bKey,
            fwName: g.fwName, fwList: g.fwList, key: g.key,
            mainFW: WritePolicy.permanentKeys.contains(g.key),
            main: g.main.map(OfferCard.init(from:)),
            others: g.others.map(OfferCard.init(from:))
        )
        let (_, pkg) = try maintenance(device: id.device, incremental: id.incremental)
        guard let pkg else {
            r.statusWhy = "not_known"
            return r
        }
        let ver = bundledVersion() ?? ""
        let cliADB = try deps.cliADB(deps.adbPath, ver)
        let run = try runner.start(verb: .status, package: pkg, adb: cliADB,
                                   expectDevice: id.serial, expectIncremental: id.incremental)
        run.wait()
        r.statusOutcome = run.outcome
        if run.outcome != .done {
            r.statusWhy = PanelFacts.panelCode(run) ?? "status_failed"
            lock.withLock { lastRun = PanelFacts.runFacts(run) }
            return r
        }
        return statusRead(base: r, fin: run.final ?? [:])
    }

    private func statusRead(base: PanelRead, fin: [String: JSONValue]) -> PanelRead {
        var r = base
        r.installedVersion = nil
        r.installedSHA = nil
        r.newer = nil
        r.withdrawn = nil
        let v = lock.withLock { view }
        let device = r.device ?? ""
        let incremental = r.incremental ?? ""
        let g = (v?.channel != nil) ? v!.forGoggles(device: device, incremental: incremental) : nil
        r.statusOutcome = .done
        r.state = fin["state"]?.stringValue.flatMap(AnalogDeviceState.init(rawValue:))
        let res = fin["result"]?.objectValue ?? [:]
        let usbObj = fin["tinkerglass_usb"]?.objectValue ?? [:]
        r.usbAtPowerOn = usbObj["at_power_on"]?.boolValue == true
        r.needsPowerCycle = fin["needs_power_cycle"]?.boolValue == true
        r.stockNow = fin["stock_now"]?.boolValue == true
        r.nothingInMemory = fin["needs_power_cycle"]?.boolValue == false
        r.analogInMemory = fin["needs_power_cycle"]?.boolValue == true
            || fin["stock_now"]?.boolValue == false
            || usbObj["now"]?.boolValue == true
            || usbObj["at_power_on"]?.boolValue == true
        let (oursPkg, oursReason) = PanelFacts.cliOurs(fin)
        r.oursPkg = oursPkg
        r.oursReason = oursReason
        r.foreign = fin["tinkerglass"]?.stringValue == "foreign"
            || res["tinkerglass"]?.stringValue == "foreign"
            || oursReason == PanelFacts.otherTinkerglass
        r.ours = oursReason == PanelFacts.olderOurs || (oursPkg != false && !r.foreign)

        let installed = packages.installed()
        let mine = installed.values.filter { $0.key == r.key }.max { $0.at < $1.at }
        if r.state?.isInstalled == true, let mine {
            r.installedVersion = mine.version
            r.installedSHA = mine.sha256
            if let v, v.channel != nil, let w = v.installedWithdrawn(device: device, incremental: incremental, installedSHA256: mine.sha256) {
                r.withdrawn = WithdrawnRowInfo(reason: w.reason, nextVersion: w.nextVersion)
            }
            if let main = g?.main, g?.known == true, main.version.zipSHA256 != mine.sha256,
               main.cards.contains("permanent"), r.withdrawn == nil {
                r.newer = NewerVersionInfo(version: main.version.version, headline: main.version.headline)
            }
        } else if r.state?.isInstalled == true {
            r.installedVersion = r.oursPkg == true ? fin["version"]?.stringValue
                : (fin["pinned_bundle"]?.stringValue ?? fin["version"]?.stringValue)
        }
        return r
    }

    private func maintenance(device: String, incremental: String) throws -> (ChannelOffer?, PreparedPackage?) {
        let v = lock.withLock { view }
        let offer = (v?.channel != nil) ? v?.maintenanceEntry(device: device, incremental: incremental) : nil
        if let offer {
            lock.withLock { setState(.downloading) }
            defer { lock.withLock { state = .checking } }
            do {
                let prepared = try packages.prepare(offer, view: v, progress: progressCallback, cancel: { self.cancelled.value })
                return (offer, prepared)
            } catch let e where e.why == .cancelled {
                throw Cancelled()
            } catch {
                // Fall back to cached installing package
            }
        }
        let key = "\(device)/\(incremental)"
        let all = packages.installed().values
        let same = all.filter { $0.key == key }.sorted { $0.at > $1.at }
        let other = all.filter { $0.key != key && $0.key?.split(separator: "/").first.map(String.init) == device }
            .sorted { $0.at > $1.at }
        for rec in same + other {
            if let prepared = try? packages.prepareInstalled(sha: rec.sha256) {
                return (nil, prepared)
            }
        }
        return (nil, nil)
    }

    private func progressCallback(done: Int64, total: Int64) {
        lock.withLock {
            step = [
                "done_mb": .double((Double(done) / 1e5).rounded() / 10.0),
                "total_mb": .double((Double(total) / 1e5).rounded() / 10.0),
            ]
            if let emit {
                let s = snapshotUnlocked()
                emit(AnalogSnapshot(state: .downloading, stillWorking: s.stillWorking, step: s.step,
                                    lastCode: s.lastCode, last: s.last, row: s.row, news: s.news,
                                    read: s.read, goggles: s.goggles))
            }
        }
    }

    // MARK: - Verbs that change the goggles

    public func start(version: String? = nil, consent: Bool = false) -> AnalogAnswer {
        act(.try, version: version, consent: consent)
    }

    public func update(consent: Bool = false) -> AnalogAnswer {
        act(.remove, consent: consent, isUpdate: true)
    }

    public func install(consent: Bool = false) -> AnalogAnswer {
        act(.install, consent: consent)
    }

    public func remove() -> AnalogAnswer { act(.remove) }

    public func boot(on: Bool, consent: Bool = false) -> AnalogAnswer {
        act(on ? .bootOn : .bootOff, consent: consent)
    }

    public func usbOff() -> AnalogAnswer { act(.usbOff) }
    public func cleanUp() -> AnalogAnswer { act(.end, cleanup: true) }

    public func cancel() -> AnalogAnswer {
        lock.withLock {
            if state == .downloading || state == .verifying {
                cancelled.value = true
                return .success(snapshotUnlocked(), pending: true)
            }
            if state == .powerCycle {
                updatePlan = nil
                lastCode = "cancelled"
                slot.release(owner: self)
                setState(.removed)
                return .success(snapshotUnlocked())
            }
            return .failure("nothing_to_cancel", snapshot: snapshotUnlocked(code: "nothing_to_cancel"))
        }
    }

    private func checkFirst() -> AnalogAnswer? {
        let chName = lock.withLock { chosen }
        let res = check(goggles: chName)
        let r = lock.withLock { read }
        if res.ok && r?.ok == true { return nil }
        if res.ok { return failAnswer("not_read:\(r?.why ?? "error")") }
        return res
    }

    private func markReadUnlocked() {
        readAt = deps.clock()
        seq += 1
        readSeq = seq
    }

    public func retryRestore() -> AnalogAnswer {
        if lock.withLock({ state.isBusy || runner.isBusy }) { return failAnswer("busy") }
        let on = lock.withLock { restoreOnUnlocked() }
        lookUSB()
        if lock.withLock({ PanelFacts.isTruthy(saved["not_restored"]) && restoreElsewhereUnlocked() }) {
            return failAnswer("restore_other")
        }
        let needsCheck: Bool = lock.withLock {
            guard let r = read, r.ok else { return true }
            return on == nil || readSeq <= nrSeq || r.busKey != PanelFacts.busKey(bus)
        }
        if needsCheck {
            if let answer = checkFirst() { return answer }
            if lock.withLock({ !PanelFacts.isTruthy(saved["not_restored"]) }) {
                return .success(snapshot())
            }
        }
        if let on, lock.withLock({ read?.busKey != on }) {
            return failAnswer("restore_other")
        }
        let (verb, needed): (AnalogVerb, Bool) = lock.withLock {
            let savedVerb = saved["restore_verb"]?.stringValue.flatMap(AnalogVerb.init(rawValue:))
            let v: AnalogVerb = (savedVerb?.isRestore == true) ? savedVerb! : .end
            let r = read
            let isNeeded = on != nil
                ? PanelFacts.restoreNeeded(verb: v, state: r?.state, ours: r?.ours)
                : PanelFacts.restoreNeededUnknown(verb: v, ok: r?.ok == true, state: r?.state, ours: r?.ours, foreign: r?.foreign == true)
            return (v, isNeeded)
        }
        if !needed {
            return lock.withLock {
                if state.isBusy || runner.isBusy { return .failure("busy", snapshot: snapshotUnlocked(code: "busy")) }
                save(["not_restored": .bool(false), "restore_verb": .null, PanelFacts.restoreOnKey: .null])
                setState(.idle)
                return .success(snapshotUnlocked())
            }
        }
        return act(verb, gate: on != nil ? "restore" : "restore_unknown")
    }

    private func restoreOnUnlocked() -> String? {
        guard let s = saved[PanelFacts.restoreOnKey]?.stringValue, !s.isEmpty else { return nil }
        return s
    }

    private func restoreElsewhereUnlocked() -> Bool {
        guard let on = restoreOnUnlocked() else { return false }
        return usb.usb == "goggles3" && PanelFacts.busKey(bus) != on
    }

    private func offerForUnlocked(verb: AnalogVerb, version: String?) -> ChannelOffer? {
        guard let v = view, v.channel != nil, let r = read, r.ok,
              let dev = r.device, let inc = r.incremental else { return nil }
        let g = v.forGoggles(device: dev, incremental: inc)
        guard g.known else { return nil }
        var pool: [ChannelOffer] = []
        if let main = g.main { pool.append(main) }
        pool.append(contentsOf: g.others)
        let want = verb == .try ? "temporary" : "permanent"
        return pool.first { o in
            (version == nil || o.version.version == version) && o.cards.contains(want)
        }
    }

    private func act(
        _ verb: AnalogVerb,
        version: String? = nil,
        consent: Bool = false,
        cleanup: Bool = false,
        isUpdate: Bool = false,
        gate: String? = nil
    ) -> AnalogAnswer {
        let resolvedGate = gate ?? (isUpdate ? "update" : nil)
        let prep: (fail: String?, offer: ChannelOffer?) = lock.withLock {
            if state.isBusy || runner.isBusy { return ("busy", nil) }
            guard let r = read, r.ok else { return ("not_checked", nil) }
            if (verb.requiresConsent || isUpdate) && !consent { return ("consent", nil) }
            var plan: UpdatePlan?
            if isUpdate {
                guard let new = offerForUnlocked(verb: .install, version: nil),
                      r.state?.isInstalled == true, let newer = r.newer, new.version.version == newer.version else {
                    return ("not_startable", nil)
                }
                plan = UpdatePlan(oldVersion: r.installedVersion, newVersion: new.version.version, offer: new)
            }
            if (verb == .try || verb == .install) && (r.foreign || (r.state == .leftovers && r.ours != true)) {
                return ("foreign", nil)
            }
            if cleanup && (r.state != .leftovers || r.ours != true) {
                return ("foreign", nil)
            }
            if PanelFacts.notOursVerbs.contains(verb) && PanelFacts.olderVersionOn(oursPkg: r.oursPkg, oursReason: r.oursReason) {
                return ("not_ours", nil)
            }
            var offer: ChannelOffer?
            if verb == .try || verb == .install {
                offer = offerForUnlocked(verb: verb, version: version)
                if offer == nil { return ("not_startable", nil) }
            }
            pendingStop = false
            stillWorking = false
            cancelled.value = false
            updatePlan = plan
            if let plan {
                step = [
                    "n": .int(1), "m": .int(2), "verb": .string("remove"), "update": .bool(true),
                    "old": plan.oldVersion.map(JSONValue.string) ?? .null, "new": .string(plan.newVersion),
                ]
            } else if verb == .install {
                step = ["n": .int(1), "m": .int(2), "verb": .string("install"), "flow": .string("install")]
            } else {
                step = ["n": .int(1), "m": .int(1), "verb": .string(verb.rawValue), "flow": .string(verb.rawValue)]
            }
            setState(verb == .try ? .starting : .writing)
            return (nil, offer)
        }
        if let fail = prep.fail { return failAnswer(fail) }
        do {
            let run = try spawnChecked(
                verb: verb, offer: prep.offer,
                acceptRisk: consent || !verb.requiresConsent,
                gate: resolvedGate
            )
            return .success(snapshot(), label: run.label)
        } catch let e {
            lock.withLock {
                lastCode = e.code
                updatePlan = nil
                let next: AnalogPanelState = ["changed", "cancelled", "not_needed"].contains(e.code) ? .idle : .error
                setState(next)
                slot.release(owner: self)
                pendingStop = false
            }
            return failAnswer(e.code)
        }
    }

    private func spawnChecked(verb: AnalogVerb, offer initialOffer: ChannelOffer?, acceptRisk: Bool, gate: String? = nil) throws(Refused) -> AnalogRun {
        let gateFail: String? = lock.withLock {
            if let why = gateUnlocked() { return why }
            if !slot.take(owner: self, busy: deps.sessionBusy) {
                gatePCScreen = true
                return "pc_screen"
            }
            return nil
        }
        if let gateFail { throw Refused(code: gateFail) }
        guard let r = lock.withLock({ read }) else { throw Refused(code: "not_checked") }
        lookUSB()
        let (usbNow, busNow, chosenNow) = lock.withLock { (usb, bus, chosen) }
        let key = PanelFacts.busKey(busNow)
        if usbNow.usb != "goggles3" || key != r.busKey || (key == nil && (verb == .try || verb == .install)) {
            lock.withLock { read = nil }
            throw Refused(code: "changed")
        }
        let a = adbObj()
        let id: VerifiedADBIdentity
        do {
            id = try AnalogUSB.identity(a)
        } catch let e {
            throw Refused(code: e.why == "wrong_model" ? "changed" : "not_read:\(e.why)")
        }
        if id.serial != r.serial || id.incremental != r.incremental {
            lock.withLock { read = nil }
            throw Refused(code: "changed")
        }
        lock.withLock { pin = Pin(serial: id.serial, transport: id.transport, busKey: key, chosen: chosenNow) }

        var offer = initialOffer
        let prepared: PreparedPackage
        if let initialOffer {
            offer = try freshOffer(verb: verb, offer: initialOffer)
            let (backState, backStep) = lock.withLock { () -> (AnalogPanelState, [String: JSONValue]?) in
                let pair = (state, step)
                state = .downloading
                return pair
            }
            defer { lock.withLock { state = backState; step = backStep } }
            do {
                prepared = try packages.prepare(offer!, view: lock.withLock { view },
                                                progress: progressCallback, cancel: { self.cancelled.value })
            } catch let e {
                throw Refused(code: e.why == .cancelled ? "cancelled" : "package:\(e.why.rawValue)")
            }
        } else {
            let maintPkg: PreparedPackage?
            do {
                (_, maintPkg) = try maintenance(device: r.device ?? "", incremental: id.incremental)
            } catch is Cancelled {
                throw Refused(code: "cancelled")
            } catch {
                maintPkg = nil
            }
            lock.withLock { state = verb == .try ? .starting : .writing }
            guard let maintPkg else { throw Refused(code: "no_package") }
            prepared = maintPkg
        }

        let ver = bundledVersion() ?? ""
        let cliADB: URL
        do { cliADB = try deps.cliADB(deps.adbPath, ver) } catch { throw Refused(code: "arguments") }

        let st = try startRun(verb: .status, pkg: prepared, adb: cliADB,
                              expectDevice: id.serial, expectIncremental: id.incremental)
        st.wait()
        let fin = st.final ?? [:]
        if st.outcome != .done {
            lock.withLock { lastRun = PanelFacts.runFacts(st) }
            let code = PanelFacts.panelCode(st)
            if let code, PanelFacts.cliRefusals.contains(code) { throw Refused(code: code) }
            throw Refused(code: "status:\(st.code ?? st.outcome?.rawValue ?? "failed")")
        }
        let (pkgOurs, reason) = PanelFacts.cliOurs(fin)
        let res = fin["result"]?.objectValue ?? [:]
        if fin["tinkerglass"]?.stringValue == "foreign" || res["tinkerglass"]?.stringValue == "foreign"
            || reason == PanelFacts.otherTinkerglass {
            throw Refused(code: "foreign")
        }
        if PanelFacts.notOursVerbs.contains(verb) && PanelFacts.olderVersionOn(oursPkg: pkgOurs, oursReason: reason) {
            throw Refused(code: "not_ours")
        }
        let freshState = fin["state"]?.stringValue.flatMap(AnalogDeviceState.init(rawValue:))
        if verb == .try && freshState != .notInstalled {
            throw Refused(code: "state:\(fin["state"]?.stringValue ?? "none")")
        }
        if verb == .install && freshState != .notInstalled {
            throw Refused(code: "state:\(fin["state"]?.stringValue ?? "none")")
        }
        if verb.isWayOut {
            let fresh = statusRead(base: r, fin: fin)
            let needed = lock.withLock { neededNowUnlocked(verb: verb, fresh: fresh, gate: gate) }
            if !needed {
                lock.withLock { takeFreshUnlocked(fresh, gate: gate) }
                throw Refused(code: "not_needed")
            }
        }

        let runWrites: [String]? = offer?.version.writes ?? packages.installed()[prepared.sha256]?.writes
        lock.withLock {
            runKey = key
            preFacts = factSnapshotUnlocked(key: key)
            if verb == .install, let offer {
                try? packages.markInstalled(offer)
                setKeepUnlocked(key: key, on: true)
            }
            if verb == .install || verb == .remove {
                save(["unfinished": .string(verb.rawValue)])
            }
            if verb == .try {
                save(["try_up": .bool(true), "try_on": key.map(JSONValue.string) ?? .null])
                setPowerCycleUnlocked(key: key, on: true)
            }
            pkg = prepared
            serial = id.serial
            incremental = id.incremental
            cliADBURL = cliADB
            runVersion = offer?.version.version
            writes = runWrites
        }
        return try startRun(verb: verb, pkg: prepared, adb: cliADB, expectDevice: id.serial,
                            expectIncremental: id.incremental, writes: runWrites, acceptRisk: acceptRisk)
    }

    private func neededNowUnlocked(verb: AnalogVerb, fresh: PanelRead, gate: String?) -> Bool {
        switch gate {
        case "restore":
            return PanelFacts.restoreNeeded(verb: verb, state: fresh.state, ours: fresh.ours)
        case "restore_unknown":
            return PanelFacts.restoreNeededUnknown(verb: verb, ok: fresh.ok, state: fresh.state,
                                                   ours: fresh.ours, foreign: fresh.foreign)
        case "stop_left":
            return verb == .end && PanelFacts.tryLeftUp(ok: fresh.ok, state: fresh.state, ours: fresh.ours)
        case "update":
            return verb == .remove && fresh.state?.isInstalled == true
        default:
            let held = PanelFacts.isTruthy(saved["unfinished"]) || PanelFacts.keepGate(saved: saved, bus: bus) != nil
            return PanelFacts.meaningfulNow(verb: verb, state: fresh.state, ours: fresh.ours, held: held)
        }
    }

    private func takeFreshUnlocked(_ fresh: PanelRead, gate: String?) {
        read = fresh
        markReadUnlocked()
        noteKeepUnlocked(key: fresh.busKey, state: fresh.state)
        noteStockUnlocked(fresh)
        noteSeenUnlocked(fresh)
        if (gate == "restore" || gate == "restore_unknown") && PanelFacts.isTruthy(saved["not_restored"]) {
            save(["not_restored": .bool(false), "restore_verb": .null, PanelFacts.restoreOnKey: .null])
        }
    }

    private func freshOffer(verb: AnalogVerb, offer: ChannelOffer) throws(Refused) -> ChannelOffer {
        refreshChannel()
        let found: ChannelOffer? = lock.withLock {
            guard let new = offerForUnlocked(verb: verb, version: offer.version.version),
                  new.version.zipSHA256 == offer.version.zipSHA256,
                  new.runnable,
                  verb != .install || view?.installAllowed == true else {
                return nil
            }
            return new
        }
        guard let found else { throw Refused(code: "offer_changed") }
        return found
    }

    private func startRun(
        verb: AnalogVerb,
        pkg: PreparedPackage,
        adb: URL,
        expectDevice: String,
        expectIncremental: String,
        writes: [String]? = nil,
        acceptRisk: Bool = false
    ) throws(Refused) -> AnalogRun {
        do {
            return try runner.start(verb: verb, package: pkg, adb: adb, expectDevice: expectDevice,
                                    expectIncremental: expectIncremental, writes: writes, acceptRisk: acceptRisk)
        } catch is AnalogBusyError {
            throw Refused(code: "run_live")
        } catch {
            throw Refused(code: "arguments")
        }
    }

    // MARK: - Fact bookkeeping (D2, D7, D8, D13, D14, B1)

    private func noteKeepUnlocked(key: String?, state: AnalogDeviceState?) {
        if state?.isInstalled == true || state == .firmwareChanged {
            setKeepUnlocked(key: key, on: true)
        }
        if state != nil && state != .notInstalled && saved[PanelFacts.analogSeenKey]?.boolValue != true {
            save([PanelFacts.analogSeenKey: .bool(true)])
        }
    }

    private func noteSeenUnlocked(_ r: PanelRead) {
        if r.analogInMemory && saved[PanelFacts.analogSeenKey]?.boolValue != true {
            save([PanelFacts.analogSeenKey: .bool(true)])
        }
    }

    private func noteStockUnlocked(_ r: PanelRead) {
        guard let key = r.busKey, !key.isEmpty,
              r.state == .notInstalled, r.stockNow, r.nothingInMemory else { return }
        if (PanelFacts.isTruthy(saved["not_restored"]) || PanelFacts.isTruthy(saved["restore_verb"]))
            && restoreOnUnlocked() == key {
            save(["not_restored": .bool(false), "restore_verb": .null, PanelFacts.restoreOnKey: .null])
        }
        setKeepUnlocked(key: key, on: false)
        setPowerCycleUnlocked(key: key, on: false)
        if saved[PanelFacts.cycleUnknownKey]?.boolValue == true {
            save([PanelFacts.cycleUnknownKey: .bool(false)])
        }
        if PanelFacts.isTruthy(saved["try_up"]) && saved["try_on"]?.stringValue == key {
            save(["try_up": .bool(false), "try_on": .null])
        }
    }

    private func factSnapshotUnlocked(key: String?) -> FactSnapshot {
        let keepList = PanelFacts.stringList(in: saved, key: PanelFacts.keepFactsKey) ?? []
        let cycleList = PanelFacts.stringList(in: saved, key: PanelFacts.powerCycleFactsKey) ?? []
        return FactSnapshot(
            tryUp: saved["try_up"],
            tryOn: saved["try_on"],
            keep: key.map(keepList.contains) ?? false,
            cycle: key.map(cycleList.contains) ?? false
        )
    }

    private func restoreFactsUnlocked(key: String?, pre: FactSnapshot?) {
        guard let pre else { return }
        save(["try_up": pre.tryUp ?? .null, "try_on": pre.tryOn ?? .null])
        if let key {
            setKeepUnlocked(key: key, on: pre.keep)
            setPowerCycleUnlocked(key: key, on: pre.cycle)
        }
    }

    private func setPowerCycleUnlocked(key: String?, on: Bool) {
        guard let key, !key.isEmpty else {
            if on { save([PanelFacts.cycleUnknownKey: .bool(true)]) }
            return
        }
        guard let current = PanelFacts.stringList(in: saved, key: PanelFacts.powerCycleFactsKey) else { return }
        var set = Set(current)
        if on { set.insert(key) } else { set.remove(key) }
        let updated = set.sorted()
        if updated != current.sorted() {
            save([PanelFacts.powerCycleFactsKey: .array(updated.map(JSONValue.string))])
        }
    }

    private func setKeepUnlocked(key: String?, on: Bool) {
        guard let key, !key.isEmpty else {
            if on { save(["keep": .bool(true)]) }
            return
        }
        let current = PanelFacts.stringList(in: saved, key: PanelFacts.keepFactsKey) ?? []
        var set = Set(current)
        if on { set.insert(key) } else { set.remove(key) }
        let updated = set.sorted()
        if updated != current.sorted() {
            save([PanelFacts.keepFactsKey: .array(updated.map(JSONValue.string))])
        }
    }

    private func absorbUnlocked(_ run: AnalogRun) {
        let fin = run.final ?? [:]
        guard var r = read, r.ok,
              ![RunOutcome.refused, .needsRisk, .notRestored].contains(where: { $0 == run.outcome }),
              let stRaw = fin["state"]?.stringValue,
              AnalogUSB.strictDevice(stRaw) != nil,
              let st = AnalogDeviceState(rawValue: stRaw) else { return }
        r.state = st
        r.needsPowerCycle = fin["needs_power_cycle"]?.boolValue == true
        if let usbObj = fin["tinkerglass_usb"]?.objectValue {
            r.usbAtPowerOn = usbObj["at_power_on"]?.boolValue == true
        }
        if st.isInstalled {
            if run.verb == .install {
                r.installedVersion = runVersion ?? r.installedVersion
                r.installedSHA = pkg?.sha256
                r.newer = nil
                r.withdrawn = nil
            }
        } else {
            r.installedVersion = nil
            r.installedSHA = nil
            r.newer = nil
            r.withdrawn = nil
        }
        r.stockNow = fin["stock_now"]?.boolValue == true
        if run.verb == .try && run.outcome == .done {
            r.ours = true
            r.foreign = false
        }
        let (pkgOurs, reason) = PanelFacts.cliOurs(fin)
        if pkgOurs != nil || reason != nil {
            r.oursPkg = pkgOurs
            r.oursReason = reason
        } else if run.verb.isRestore && run.outcome == .restored {
            r.oursPkg = nil
            r.oursReason = nil
        }
        read = r
        markReadUnlocked()
        noteKeepUnlocked(key: runKey, state: st)
    }

    // MARK: - Stop & Closing

    public func stop() -> AnalogAnswer {
        enum Decision { case immediate(AnalogAnswer), requestRunner }
        let decision: Decision = lock.withLock {
            let cur = runner.current
            if state == .starting && (cur == nil || cur?.verb != .try) {
                pendingStop = true
                return .immediate(.success(snapshotUnlocked(), pending: true))
            }
            if state == .writing || cur?.isWrite == true {
                return .immediate(.failure("write_verb", snapshot: snapshotUnlocked(code: "write_verb")))
            }
            if state == .stopping {
                return .immediate(.success(snapshotUnlocked()))
            }
            if !slot.take(owner: self) {
                return .immediate(.failure("pc_screen", snapshot: snapshotUnlocked(code: "pc_screen")))
            }
            setState(.stopping)
            return .requestRunner
        }
        if case .immediate(let ans) = decision { return ans }
        if runner.requestStop() == nil {
            lock.withLock {
                slot.release(owner: self)
                setState(.idle)
            }
            return stopLeftTry()
        }
        return .success(snapshot())
    }

    private func stopLeftTry() -> AnalogAnswer {
        let needsCheck: Bool = lock.withLock {
            guard let r = read, r.ok, let at = readAt else { return true }
            let age = deps.clock() - at
            return !(0 <= age && age <= deps.readFreshSeconds)
        }
        if needsCheck, let ans = checkFirst() { return ans }
        let (leftUp, outside) = lock.withLock { () -> (Bool, Bool) in
            guard let r = read else { return (false, false) }
            return (PanelFacts.tryLeftUp(ok: r.ok, state: r.state, ours: r.ours),
                    PanelFacts.outsideTemporary(ok: r.ok, state: r.state, ours: r.ours, foreign: r.foreign))
        }
        if leftUp { return act(.end, gate: "stop_left") }
        if outside { return failAnswer("started_outside") }
        return failAnswer("nothing_runs")
    }

    @discardableResult
    public func closing(timeout: Double? = nil) -> Bool {
        let older: Bool = lock.withLock {
            if state == .powerCycle {
                updatePlan = nil
                slot.release(owner: self)
                setState(.removed)
            }
            return (read?.known == true) && (read?.mainFW == false)
        }
        return runner.close(timeout: timeout, stopSession: older)
    }

    // MARK: - Runner events & follow-up threads

    private func onRunnerEvent(_ event: AnalogRunnerEvent) {
        switch event {
        case .started(let run) where run.verb == .try:
            let shouldSend: Bool = lock.withLock {
                guard pendingStop else { return false }
                pendingStop = false
                setState(.stopping)
                return true
            }
            if shouldSend { _ = runner.requestStop() }
        case .stillWorking:
            lock.withLock {
                stillWorking = true
                if let emit { emit(snapshotUnlocked()) }
            }
        case .finished(let run) where run.verb != .status:
            handleFinished(run)
        default:
            break
        }
    }

    private func handleFinished(_ run: AnalogRun) {
        var followVerb: AnalogVerb?
        var awaitCycle = false
        lock.withLock {
            let last = run.stopRun ?? run
            lastCode = PanelFacts.panelCode(last)
            lastRun = PanelFacts.runFacts(last)
            let out = last.outcome
            let ranOn = runKey
            absorbUnlocked(last)
            if !((last.verb == .remove && out == .restored) || (last.verb == .install && out == .done)) {
                updatePlan = nil
            }
            let refused = out == .refused || out == .needsRisk || lastCode == "not_ours"
            if out == .notAsDeclared {
                setState(.notAsDeclared)
            } else if last.verb.isRestore && out != .restored && lastCode == "not_ours" {
                if last.verb == .remove { save(["unfinished": .null]) }
                setState(.error)
            } else if last.verb.isRestore {
                if out == .restored {
                    let fin = last.final ?? [:]
                    let stockNow = fin["stock_now"]?.boolValue == true
                    let inMemory = fin["needs_power_cycle"]?.boolValue != false
                    let restoreOn = restoreOnUnlocked()
                    if restoreOn == nil || restoreOn == ranOn {
                        save(["not_restored": .bool(false), "restore_verb": .null, PanelFacts.restoreOnKey: .null])
                    }
                    var updates: [String: JSONValue] = ["last": .string(last.verb.rawValue)]
                    if last.verb == .remove { updates["unfinished"] = .null }
                    save(updates)
                    if stockNow {
                        save(["keep": .bool(false)])
                        let tryOn = saved["try_on"]?.stringValue
                        if tryOn == nil || (tryOn == ranOn && !inMemory) {
                            save(["try_up": .bool(false), "try_on": .null])
                        }
                        if !inMemory { save([PanelFacts.cycleUnknownKey: .bool(false)]) }
                    }
                    if let ranOn {
                        setPowerCycleUnlocked(key: ranOn, on: inMemory || !stockNow)
                        if last.verb == .remove || stockNow { setKeepUnlocked(key: ranOn, on: false) }
                    } else if inMemory || !stockNow {
                        setPowerCycleUnlocked(key: nil, on: true)
                    }
                    if last.verb == .remove, let plan = updatePlan {
                        step = [
                            "n": .int(1), "m": .int(2), "verb": .string("power_cycle"), "update": .bool(true),
                            "old": plan.oldVersion.map(JSONValue.string) ?? .null, "new": .string(plan.newVersion),
                        ]
                        setState(.powerCycle)
                        awaitCycle = true
                    } else {
                        setState(last.verb == .remove ? .removed : .restored)
                    }
                } else {
                    save([
                        "not_restored": .bool(true),
                        "restore_verb": .string(last.verb.rawValue),
                        PanelFacts.restoreOnKey: ranOn.map(JSONValue.string) ?? .null,
                    ])
                    seq += 1
                    nrSeq = seq
                    setState(.notRestored)
                }
            } else if last.verb == .try {
                if out == .done {
                    save(["last": .string("try")])
                    setState(.running)
                } else {
                    if refused { restoreFactsUnlocked(key: ranOn, pre: preFacts) }
                    setState(.error)
                }
            } else if last.verb == .install {
                if out == .done {
                    step = ["n": .int(2), "m": .int(2), "verb": .string("usb-off"), "flow": .string("install")]
                    followVerb = .usbOff
                } else {
                    if refused {
                        save(["unfinished": .null])
                        restoreFactsUnlocked(key: ranOn, pre: preFacts)
                    }
                    setState(.error)
                }
            } else {
                if out == .done {
                    if saved["unfinished"]?.stringValue == "install" { save(["unfinished": .null]) }
                    save(["last": .string(last.verb.rawValue)])
                    setState(.installed)
                } else {
                    setState(.error)
                }
            }
            if followVerb == nil && !awaitCycle {
                slot.release(owner: self)
            }
        }
        if let followVerb {
            Thread.detachNewThread { self.runFollow(followVerb) }
        }
        if awaitCycle {
            Thread.detachNewThread { self.awaitPowerCycle() }
        }
    }

    private func runFollow(_ verb: AnalogVerb) {
        do {
            _ = try spawnChecked(verb: verb, offer: nil, acceptRisk: true)
        } catch let e {
            lock.withLock {
                lastCode = e.code
                setState(.error)
                slot.release(owner: self)
            }
        }
    }

    private func awaitPowerCycle() {
        var seenOff = false
        let t0 = deps.clock()
        while true {
            deps.sleep(deps.pollSeconds)
            let status: Int = lock.withLock {
                if state != .powerCycle || updatePlan == nil { return 0 }
                if deps.clock() - t0 > deps.updateWaitSeconds {
                    updatePlan = nil
                    lastCode = "update_timeout"
                    slot.release(owner: self)
                    setState(.removed)
                    return 0
                }
                return 1
            }
            if status == 0 { return }
            if lookUSB().usb != "goggles3" {
                seenOff = true
            } else if seenOff {
                break
            }
        }
        let plan: UpdatePlan? = lock.withLock {
            guard state == .powerCycle, let p = updatePlan else { return nil }
            step = [
                "n": .int(2), "m": .int(2), "verb": .string("install"), "update": .bool(true),
                "old": p.oldVersion.map(JSONValue.string) ?? .null, "new": .string(p.newVersion),
            ]
            setState(.writing)
            return p
        }
        guard let plan else { return }
        do {
            let (guardNow, busNow, readBusKey) = lock.withLock { (usb.guardActive, bus, read?.busKey) }
            if guardNow { throw Refused(code: "usb_guard") }
            let key = PanelFacts.busKey(busNow)
            if key == nil || key != readBusKey {
                lock.withLock { read = nil }
                throw Refused(code: "changed")
            }
            do {
                try reachChosen(adbObj())
            } catch let e {
                throw Refused(code: e.why == "dji_assistant" ? "dji_assistant" : "not_read:\(e.why)")
            }
            _ = try spawnChecked(verb: .install, offer: plan.offer, acceptRisk: true)
        } catch let e as Refused {
            lock.withLock {
                updatePlan = nil
                lastCode = e.code
                setState(.error)
                slot.release(owner: self)
            }
        } catch {
            lock.withLock {
                updatePlan = nil
                lastCode = "error"
                setState(.error)
                slot.release(owner: self)
            }
        }
    }

    // MARK: - Outside the panel

    public func pcScreenGate(bus busOverride: String? = nil, pauseOK: Bool = false) -> KeepGateReason? {
        if slot.isHeld(by: self) || runner.isBusy || runner.journal.live() != nil {
            return .analogBusy
        }
        return lock.withLock {
            if PanelFacts.isTruthy(saved["try_up"]) { return .afterTry }
            return PanelFacts.keepGate(saved: saved, bus: busOverride, pauseOK: pauseOK)
        }
    }

    public func reportContext() -> AnalogReportContext {
        lock.withLock {
            let cur = runner.current
            return AnalogReportContext(
                analogVersion: read?.main?.version ?? read?.installedVersion,
                firmware: read?.fwName ?? read?.incremental,
                mode: step?["verb"]?.stringValue,
                states: Array(history.suffix(10)),
                runLog: cur.map { Array($0.lines.suffix(40)) } ?? []
            )
        }
    }
}
