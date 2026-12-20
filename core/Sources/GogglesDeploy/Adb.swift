// Google's adb, tied to the one device that is the Goggles 3 in service mode.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

/// One row of `adb devices -l`.
struct AdbDevice: Equatable {
    let serial, state, description: String

    /// adb's word for a device whose USB serial number it could not read.
    static let noSerial = "(no serial number)"
    private static let states = ["no permissions", "unauthorized", "authorizing", "connecting", "bootloader", "recovery",
                                 "sideload", "offline", "device", "rescue", "detached", "host", "unknown"]

    init?(row: String) {
        let row = row.trimmed
        let head = row.hasPrefix(Self.noSerial) ? Self.noSerial : String(row.prefix { !$0.isWhitespace })
        let rest = String(row.dropFirst(head.count)).trimmed
        guard !head.isEmpty, !rest.isEmpty else { return nil }
        let known = Self.states.first { rest == $0 || rest.hasPrefix($0) && rest.dropFirst($0.count).first!.isWhitespace }
        serial = head
        state = known ?? String(rest.prefix { !$0.isWhitespace })
        description = String(rest.dropFirst(state.count)).trimmed
    }

    var transport: String? { description.firstMatch(of: /\btransport_id:(\d+)/).map { String($0.1) } }
}

/// adb as a session uses it.
public protocol GogglesADB: GogglesShell {
    /// Ties every later command to the Goggles 3 in service mode; false when adb does not see them.
    func findGoggles() throws -> Bool
    /// Before a stop: the goggles may have come back under another transport id.
    func tieAgain()
    /// What adb listed at the last look, when none of it was Goggles 3: models or states, never a serial number.
    var listed: [String] { get }
    /// The same goggles, for commands the user's Stop must not cut short.
    func uninterrupted() -> any GogglesShell
}

public final class Adb: GogglesADB {
    public struct NotFound: Error { public let tried: [String] }
    /// More than one Goggles 3 in service mode. They cannot be told apart, so none is used.
    public struct TwoGoggles: Error { public let serials: [String] }

    private static let product = "e3t_zv902"

    /// The goggles every command goes to. Goggles 3 and Integra share one serial number, so adb's transport
    /// id is what tells them apart; a replugged cable gives a new one.
    private struct Tie: Equatable {
        let serial: String
        let transport: String?
        var arguments: [String] { transport.map { ["-t", $0] } ?? ["-s", serial] }
    }

    private let program: URL
    private let signal: StopSignal
    private let tie: Locked<Tie?>
    private let seen: Locked<[String]>

    public init(program: URL, signal: StopSignal) {
        (self.program, self.signal) = (program, signal)
        (tie, seen) = (Locked(nil), Locked([]))
    }

    private init(sharing other: Adb, signal: StopSignal) {
        (program, tie, seen, self.signal) = (other.program, other.tie, other.seen, signal)
    }

    public func uninterrupted() -> any GogglesShell { Adb(sharing: self, signal: StopSignal(shielded: true)) }

    /// The first candidate that answers `adb version`.
    public static func locate(_ candidates: [String], signal: StopSignal) throws -> Adb {
        var tried: [String] = []
        for path in candidates {
            let adb = Adb(program: URL(fileURLWithPath: path), signal: signal)
            let result = try adb.execute(["version"], timeout: 20)
            if result.status == 0 { return adb }
            tried.append("\(path): \(result.errors.trimmed.lines.first ?? "exit code \(result.status)")")
        }
        throw NotFound(tried: tried)
    }

    // MARK: - Finding the goggles

    public var listed: [String] { seen.value }

    /// A device is taken only when it says itself that it is one (device-safety rule 2).
    public func findGoggles() throws -> Bool {
        var found: [Tie] = [], names: Set<String> = []
        let list = try execute(["devices", "-l"], timeout: 30).output
        for device in list.lines.dropFirst().compactMap(AdbDevice.init(row:)) {
            let tie = Tie(serial: device.serial, transport: device.transport)
            var product = ""
            if device.state == "device", device.serial != AdbDevice.noSerial { product = try self.product(of: tie) }
            names.insert(product.isEmpty ? device.state : product)
            if product == Self.product { found.append(tie) }
        }
        seen.value = names.sorted()
        guard found.count < 2 else { throw TwoGoggles(serials: found.map(\.serial)) }
        tie.value = found.first
        return found.count == 1
    }

    private func product(of tie: Tie) throws(Interrupted) -> String {
        let result = try execute(tie.arguments + ["shell", "getprop ro.product.device"], timeout: 10)
        return result.status == 0 ? result.output.trimmed : ""
    }

    /// When they are not found the old tie stays, so the stop never goes to another device.
    public func tieAgain() {
        let old = tie.value
        do {
            if let old, try product(of: old) == Self.product { return }
            if try findGoggles() { return }
        } catch {}
        tie.value = old
    }

    // MARK: - Direct queries for GogglesAnalog

    /// Raw rows of `adb devices -l` (asks the adb server only; never talks to a device).
    public func listDevices() throws(Interrupted) -> [(serial: String, state: String, description: String)] {
        let result = try execute(["devices", "-l"], timeout: 30)
        return result.output.lines.dropFirst().compactMap(AdbDevice.init(row:)).map {
            ($0.serial, $0.state, $0.description)
        }
    }

    /// Output of `adb version`.
    public func versionOutput() throws(Interrupted) -> String {
        try execute(["version"], timeout: 20).output
    }

    /// Pins every subsequent shell command to this exact serial and transport id.
    public func pin(serial: String, transport: String) {
        tie.value = Tie(serial: serial, transport: transport)
    }

    /// Starts `adb <tie> exec-out <command>` and returns the running process and its stdout handle.
    public func startExecOut(_ command: String) throws -> (process: Process, stdout: FileHandle) {
        guard let target = tie.value?.arguments else {
            throw TransferError.failed("adb is not connected to the goggles")
        }
        let process = Process()
        let output = Pipe()
        process.executableURL = program
        process.arguments = target + ["exec-out", command]
        process.environment = ProcessInfo.processInfo.environment.merging(["ADB_MDNS": "0"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        return (process, output.fileHandleForReading)
    }

    // MARK: - Commands

    public func run(_ command: String, timeout: Double) throws(Interrupted) -> String {
        // Without a tie nothing is sent: a bare `adb shell` reaches whatever else answers adb on this computer.
        guard let target = tie.value?.arguments else { return "error: no devices/emulators found" }
        let result = try execute(target + ["shell", command], timeout: timeout)
        return result.output + result.errors
    }

    public func readBytes(_ command: String, timeout: Double) throws(Interrupted) -> [UInt8] {
        guard let target = tie.value?.arguments else { return [] }
        let result = try execute(target + ["exec-out", command], timeout: timeout)
        return result.timedOut ? [] : [UInt8](result.data)
    }

    public func push(_ file: URL, to remote: String) throws(TransferError) {
        let result = try transfer(["push", file.path, remote], timeout: 120)
        guard result.status != 0 else { return }
        // Only the file's own name: its folder can hold the user's, and people paste logs into public issues.
        let why = result.errors.replacingOccurrences(of: file.deletingLastPathComponent().path + "/", with: "")
        throw .failed("push \(file.lastPathComponent) -> \(remote) failed: \(why)")
    }

    public func forward(port: UInt16) throws(TransferError) {
        let result = try transfer(["forward", "tcp:\(port)", "tcp:\(port)"], timeout: 60)
        guard result.status != 0 else { return }
        throw .failed("adb forward failed: \(result.errors.isEmpty ? result.output : result.errors)")
    }

    private func transfer(_ arguments: [String], timeout: Double) throws(TransferError) -> Result {
        guard let target = tie.value?.arguments else { throw .failed("adb is not connected to the goggles") }
        do { return try execute(target + arguments, timeout: timeout) } catch { throw .interrupted }
    }

    // MARK: - The process

    private struct Result {
        var status: Int32
        var data = Data()
        var errors = ""
        var timedOut = false
        var output: String { Result.text(data) }

        static func text(_ data: Data) -> String {
            String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        }
    }

    /// A Stop gives a running command this long to finish, so that an SELinux write and its answer stay together.
    private static let graceAfterStop = 2.0

    private struct Progress {
        var output: Data?, errors: Data?, status: Int32?
        var isComplete: Bool { output != nil && errors != nil && status != nil }
    }

    private func execute(_ arguments: [String], timeout: Double) throws(Interrupted) -> Result {
        try signal.check()
        let process = Process(), output = Pipe(), errors = Pipe()
        process.executableURL = program
        process.arguments = arguments
        // adb's own network discovery is not wanted: it finds phones and opens a firewall question.
        process.environment = ProcessInfo.processInfo.environment.merging(["ADB_MDNS": "0"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        let progress = Locked(Progress()), signal = signal
        process.terminationHandler = { ended in
            progress.with { $0.status = ended.terminationStatus }
            signal.wake()
        }
        do {
            try process.run()
        } catch {
            return Result(status: 127, errors: error.localizedDescription)
        }
        let outputEnd = output.fileHandleForReading, errorsEnd = errors.fileHandleForReading
        Thread.detachNewThread {
            let data = outputEnd.readDataToEndOfFile()
            progress.with { $0.output = data }
            signal.wake()
        }
        Thread.detachNewThread {
            let data = errorsEnd.readDataToEndOfFile()
            progress.with { $0.errors = data }
            signal.wake()
        }
        if signal.wait(until: signal.now + timeout, graceAfterStop: Self.graceAfterStop, for: { progress.value.isComplete }) {
            let done = progress.value
            return Result(status: done.status ?? -1, data: done.output ?? Data(), errors: Result.text(done.errors ?? Data()))
        }
        process.terminate()
        try signal.check()
        return Result(status: 124, errors: "adb timed out after \(Int(timeout)) s", timedOut: true)
    }
}
