// The one file in GogglesAnalog that spawns a child process (`analog_cli.py`).
// A run is never terminated or killed by force: its end is its own exit.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

public protocol AnalogChildProcess: Sendable {
    var pid: Int32 { get }
    /// Exit status once the process has exited, else nil.
    func poll() -> Int32?
}

public protocol AnalogProcessLauncher: Sendable {
    func launch(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        logFile: URL
    ) throws -> any AnalogChildProcess
}

/// Default launcher backed by `Foundation.Process`. Stdin is null, stdout and stderr append directly to `run.log`
/// (never a pipe, so the child never blocks on the parent reading it). Never sends a signal or kills the child.
public struct SystemProcessLauncher: AnalogProcessLauncher {
    public init() {}

    private final class Handle: AnalogChildProcess {
        let pid: Int32
        private let status = Locked<Int32?>(nil)

        init(process: Process) {
            self.pid = process.processIdentifier
            let status = self.status
            process.terminationHandler = { ended in
                status.value = ended.terminationStatus
            }
            if !process.isRunning {
                status.value = process.terminationStatus
            }
        }

        func poll() -> Int32? { status.value }
    }

    public func launch(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        logFile: URL
    ) throws -> any AnalogChildProcess {
        let fm = FileManager.default
        if !fm.fileExists(atPath: logFile.path) {
            fm.createFile(atPath: logFile.path, contents: nil)
        }
        let logHandle = try FileHandle(forWritingTo: logFile)
        try logHandle.seekToEnd()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = logHandle
        process.standardError = logHandle
        do {
            try process.run()
        } catch {
            try? logHandle.close()
            throw error
        }
        // Close parent's copy of the handle after spawn; the child retains its own descriptor.
        try? logHandle.close()
        return Handle(process: process)
    }
}
