import Foundation
import GogglesProtocol
import Testing
@testable import GogglesDeploy
@testable import TestSupport

@Suite("adb")
struct AdbTests {
    private struct Row: Decodable {
        let row: String
        let parsed: [String]?
        let transport: String?
    }

    private struct HealthCase: Decodable {
        struct Result: Decodable {
            let state, why: String
            let temp_c: Double?
            let battery_pct, free_vendor_kb: Int?
        }
        let text, limit: String
        let result: Result
    }

    private func golden<T: Decodable>(_ name: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: Recordings.folder.appendingPathComponent(name)))
    }

    @Test func rowsReadAsThePythonReadsThem() throws {
        let rows: [Row] = try golden("adb.json")
        #expect(!rows.isEmpty)
        for row in rows {
            let device = AdbDevice(row: row.row)
            #expect(device.map { [$0.serial, $0.state, $0.description] } == row.parsed, "\(row.row)")
            #expect(device?.transport == row.transport, "\(row.row)")
        }
    }

    @Test func healthIsJudgedAsThePythonJudgesIt() throws {
        let cases: [HealthCase] = try golden("health.json")
        #expect(!cases.isEmpty)
        for one in cases {
            let health = Health(one.text, lowerLimit: Double(one.limit))
            #expect(health.state.rawValue == one.result.state && health.why == one.result.why, "\(one.text) \(one.limit)")
            #expect(health.celsius == one.result.temp_c && health.batteryPercent == one.result.battery_pct
                    && health.freeVendorKilobytes == one.result.free_vendor_kb, "\(one.text)")
        }
    }

    #if !os(Windows)        // a shell script
    // MARK: - With a stand-in program

    /// A shell script in adb's place. It writes every call into `calls`.
    private final class FakeAdb {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("adb-\(UUID().uuidString)")
        let signal = StopSignal()
        let adb: Adb

        init(_ script: String) throws {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let program = folder.appendingPathComponent("adb")
            try "#!/bin/sh\ncd '\(folder.path)'\necho \"$*\" >> calls\n\(script)\n".write(to: program, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            adb = Adb(program: program, signal: signal)
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        var calls: [String] {
            ((try? String(contentsOf: folder.appendingPathComponent("calls"), encoding: .utf8)) ?? "").lines
        }

        static let twoDevices = """
        case "$*" in
        "devices -l") printf 'List of devices attached\\n987 device transport_id:4\\n987 device transport_id:5\\n';;
        "-t 4 shell getprop ro.product.device") echo e3t_zv901;;
        "-t 5 shell getprop ro.product.device") echo e3t_zv902;;
        "-t 5 shell id") echo out; echo err >&2;;
        "-t 5 shell slow") sleep 30;;
        "-t 5 shell soon") sleep 0.4; echo done;;
        "-t 5 push"*) echo "cannot read '$4'" >&2; exit 1;;
        *) exit 9;;
        esac
        """
    }

    @Test func onlyGoggles3IsEverTalkedTo() throws {
        let fake = try FakeAdb(FakeAdb.twoDevices)
        #expect(try fake.adb.run("id", timeout: 5) == "error: no devices/emulators found")
        #expect(fake.calls.isEmpty)     // without a tie nothing is sent anywhere
        #expect(try fake.adb.findGoggles())
        #expect(try fake.adb.run("id", timeout: 5) == "out\nerr\n")
        #expect(fake.calls.filter { $0.hasPrefix("-t 4") } == ["-t 4 shell getprop ro.product.device"])
    }

    @Test func twoGoggles3AreRefused() throws {
        let fake = try FakeAdb(FakeAdb.twoDevices.replacingOccurrences(of: "zv901", with: "zv902"))
        #expect(throws: Adb.TwoGoggles.self) { try fake.adb.findGoggles() }
        #expect(try fake.adb.run("id", timeout: 5) == "error: no devices/emulators found")
    }

    @Test func aLostTieStaysForTheStop() throws {
        let fake = try FakeAdb(FakeAdb.twoDevices)
        #expect(try fake.adb.findGoggles())
        try "#!/bin/sh\necho \"$*\" >> '\(fake.folder.path)/later'\nexit 1\n"
            .write(to: fake.folder.appendingPathComponent("adb"), atomically: false, encoding: .utf8)
        fake.adb.tieAgain()
        _ = try fake.adb.run("stop it", timeout: 5)
        let later = try String(contentsOf: fake.folder.appendingPathComponent("later"), encoding: .utf8)
        #expect(later.lines.last == "-t 5 shell stop it")
    }

    @Test func timeoutsAndAStop() throws {
        let fake = try FakeAdb(FakeAdb.twoDevices)
        #expect(try fake.adb.findGoggles())
        #expect(try fake.adb.run("slow", timeout: 0.3) == "adb timed out after 0 s")
        // A command that is under way finishes, so a write and its answer stay together; the next one does not start.
        let signal = fake.signal
        Thread.detachNewThread { Thread.sleep(forTimeInterval: 0.1); signal.request() }
        #expect(try fake.adb.run("soon", timeout: 5) == "done\n")
        #expect(throws: Interrupted.self) { try fake.adb.run("id", timeout: 5) }
        #expect(try fake.adb.uninterrupted().run("id", timeout: 5) == "out\nerr\n")
    }

    @Test func aFailedCopyNamesNoFolder() throws {
        let fake = try FakeAdb(FakeAdb.twoDevices)
        #expect(try fake.adb.findGoggles())
        let file = URL(fileURLWithPath: "/Users/somebody/private/x.so")
        do {
            try fake.adb.push(file, to: "/vendor/x.so")
            Issue.record("the copy did not fail")
        } catch .failed(let why) {
            #expect(why == "push x.so -> /vendor/x.so failed: cannot read 'x.so'\n")
        } catch {
            Issue.record("\(error)")
        }
    }
    #endif
}
