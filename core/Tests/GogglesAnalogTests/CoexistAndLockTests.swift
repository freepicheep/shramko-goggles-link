// Tests for Coexist handover (rule S, UI settle, B9, R1), CoexistRuleR caching and AnalogLock (rule L).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesDeploy
import GogglesProtocol
import Testing
@testable import GogglesAnalog

private final class FakeShell: GogglesShell {
    private let handler: @Sendable (String) throws -> String
    private let commandsRun = Locked<[String]>([])

    var commands: [String] { commandsRun.value }

    init(_ handler: @escaping @Sendable (String) throws -> String) {
        self.handler = handler
    }

    func run(_ command: String, timeout: Double) throws(Interrupted) -> String {
        commandsRun.with { $0.append(command) }
        do {
            return try handler(command)
        } catch let e as Interrupted {
            throw e
        } catch {
            return ""
        }
    }

    func readBytes(_ command: String, timeout: Double) throws(Interrupted) -> [UInt8] { [] }
    func push(_ file: URL, to remote: String) throws(TransferError) {}
    func forward(port: UInt16) throws(TransferError) {}
}

private final class FakeClock: SessionClock {
    private let time = Locked<Double>(0)
    var now: Double { time.value }
    func sleep(_ seconds: Double) throws(Interrupted) {
        time.with { $0 += seconds }
    }
}

private func cleanBootState() -> CoexistState {
    let text = """
    t1=1
    t1dir=1
    state_rc=0
    armed=1
    disabled=0
    session=tgd=101 ui=202 mode=boot healthy=1
    tgd=101 boot
    ui=202 tg=1 ours=0 start=5000
    uptime=300.0
    boot_id=boot-aaa-111
    locks_rc=0
    lock=1: FLOCK ADVISORY WRITE 101 00:1a:777 0 EOF
    slock_ino=777
    vendor_ino=888
    svlock_ino=999
    analog_view=
    t5d_rc=absent
    sel=Permissive
    enf=0
    p_boot=running
    p_tg=stopped
    p_ui=stopped
    p_sdrs=running
    marker=
    wd_check=done
    wd_sha=
    bootmode=0
    tg_check=done
    """
    return Coexist.parseTGState(text)
}

@Suite("Coexist handover, afterStop and Rule R")
struct CoexistHandoverTests {
    @Test func handoverRefusalsAndSuccess() throws {
        let st = cleanBootState()

        // No ask hook -> B5
        var flags = CoexistSessionFlags()
        let noopShell = FakeShell { _ in "" }
        #expect(throws: CoexistRefusal(code: "B5")) {
            try Coexist.handover(shell: noopShell, state: st, ask: nil, session: &flags)
        }
        #expect(!flags.tgPaused)
        #expect(noopShell.commands.isEmpty)

        // Ask declines -> P1_no or P1_win
        #expect(throws: CoexistRefusal(code: "P1_no")) {
            try Coexist.handover(shell: noopShell, state: st, ask: { _ in false }, session: &flags)
        }
        #expect(throws: CoexistRefusal(code: "P1_win")) {
            try Coexist.handover(shell: noopShell, state: st, ask: { _ in false }, askHasNoDialog: true, session: &flags)
        }

        // Shell refuses before marker -> clears tgPaused and throws B1
        let refuseShell = FakeShell { _ in "S_BEGIN\nREFUSED_B1\n" }
        #expect(throws: CoexistRefusal(code: "B1")) {
            try Coexist.handover(shell: refuseShell, state: st, ask: { _ in true }, session: &flags)
        }
        #expect(!flags.tgPaused)

        // Clean S_END rc=0 -> keeps tgPaused true
        let okShell = FakeShell { _ in "S_BEGIN\nS_END rc=0\n" }
        let rc = try Coexist.handover(shell: okShell, state: st, ask: { _ in true }, session: &flags)
        #expect(rc == 0)
        #expect(flags.tgPaused)

        // Non-zero rc re-reads TG_STATE: marker written + session still live -> B4
        let b4Shell = FakeShell { cmd in
            if cmd.contains("S_BEGIN") { return "S_BEGIN\nS_END rc=1\n" }
            return """
            t1=1
            t1dir=1
            state_rc=0
            session=tgd=101 ui=202 mode=boot healthy=1
            tgd=101 boot
            ui=202 tg=1 ours=0 start=5000
            uptime=310.0
            boot_id=boot-aaa-111
            locks_rc=0
            lock=1: FLOCK ADVISORY WRITE 101 00:1a:777 0 EOF
            slock_ino=777
            t5d_rc=absent
            sel=Permissive
            enf=0
            marker=boot-aaa-111 tgd=101
            wd_check=done
            tg_check=done
            """
        }
        #expect(throws: CoexistRefusal(code: "B4")) {
            try Coexist.handover(shell: b4Shell, state: st, ask: { _ in true }, session: &flags)
        }
        #expect(flags.tgPaused)
    }

    @Test func afterStopSettlesDetectsR1AndTimesOutB9() throws {
        // Happy path: stock UI settles >= 20s and sdrs running within 10s
        let clock1 = FakeClock()
        var flags1 = CoexistSessionFlags(tgPaused: true)
        let shell1 = FakeShell { _ in
            "ui=303 tg=0 ours=0 start=1000\nuptime=50.0\np_sdrs=running\nui_check=done\n"
        }
        let pid = try Coexist.afterStop(shell: shell1, clock: clock1, session: &flags1)
        #expect(pid == "303")
        #expect(!flags1.radioNotBack)

        // Radio never comes back within 10s -> radioNotBack set, still returns once UI settles
        let clock2 = FakeClock()
        var flags2 = CoexistSessionFlags(tgPaused: true)
        let shell2 = FakeShell { _ in
            "ui=303 tg=0 ours=0 start=1000\nuptime=50.0\np_sdrs=stopped\nui_check=done\n"
        }
        let pid2 = try Coexist.afterStop(shell: shell2, clock: clock2, session: &flags2)
        #expect(pid2 == "303")
        #expect(flags2.radioNotBack)
        #expect(Coexist.endLines(flags2).count == 2)

        // UI never returns within 60s -> B9
        let clock3 = FakeClock()
        var flags3 = CoexistSessionFlags(tgPaused: true)
        let shell3 = FakeShell { _ in "uptime=50.0\np_sdrs=running\nui_check=done\n" }
        #expect(throws: CoexistRefusal(code: "B9")) {
            try Coexist.afterStop(shell: shell3, clock: clock3, session: &flags3)
        }
    }

    @Test func ruleRAsksAtMostOncePerSession() {
        let st = cleanBootState()
        let ruleR = CoexistRuleR()
        let shell = FakeShell { _ in "{\"ok\": true, \"ram\": false}\n" }
        #expect(ruleR.statusRam(shell: shell, state: st) == false)
        #expect(ruleR.statusRam(shell: shell, state: st) == false)
        #expect(shell.commands.count == 1)
        ruleR.reset()
        #expect(ruleR.statusRam(shell: shell, state: st) == false)
        #expect(shell.commands.count == 2)
    }
}

@Suite("AnalogLock (rule L)")
struct AnalogLockTests {
    @Test func takeReentrantContentionAndDeadBury() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("sgl-lock-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let lockPath = dir.appendingPathComponent(AnalogLock.lockName)
        let alivePIDs = Locked<Set<Int32>>([100, 200])
        let lock1 = AnalogLock(path: lockPath, pid: 100, alive: { alivePIDs.value.contains($0) })
        let lock2 = AnalogLock(path: lockPath, pid: 200, alive: { alivePIDs.value.contains($0) })

        // Take & re-entrant take
        #expect(try lock1.take(version: "1.8.0"))
        #expect(lock1.isHeld)
        #expect(!lock1.otherLive())
        #expect(try lock1.take(version: "1.8.0"))

        // Second Goggles Link process sees otherLive and gets B6g
        #expect(lock2.otherLive())
        #expect(throws: CoexistRefusal(code: "B6g")) {
            try lock2.take(version: "1.8.0")
        }

        // First process dies -> lock2 buries dead lock and takes it
        alivePIDs.with { $0.remove(100) }
        #expect(!lock2.otherLive())
        #expect(try lock2.take(version: "1.8.0"))
        #expect(lock2.isHeld)

        // Free removes lock
        lock2.free()
        #expect(!FileManager.default.fileExists(atPath: lockPath.path))

        // Live analog CLI lock gives B6a
        try FileManager.default.createDirectory(at: lockPath, withIntermediateDirectories: false)
        try Data("analog v0.5.2 try, pid 300, 2026-12-19 12:00:00\n".utf8)
            .write(to: lockPath.appendingPathComponent("owner"))
        alivePIDs.with { $0.insert(300) }
        #expect(throws: CoexistRefusal(code: "B6a")) {
            try lock2.take(version: "1.8.0")
        }
    }
}
