// The one file in GogglesAnalog that spawns a child process (`analog_cli.py`).
// A run is never terminated or killed by force: its end is its own exit.
// On Windows, CreateProcessW sets CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP | CREATE_BREAKAWAY_FROM_JOB
// (with fallback without breakaway on ERROR_ACCESS_DENIED) so a closing window never cuts a write verb short.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

#if os(Windows)
import WinSDK
#endif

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

/// Default launcher. Stdin is null, stdout and stderr append directly to `run.log`
/// (never a pipe, so the child never blocks on the parent reading it). Never sends a signal or kills the child.
public struct SystemProcessLauncher: AnalogProcessLauncher {
    public init() {}

    #if os(Windows)
    private final class WindowsHandle: AnalogChildProcess, @unchecked Sendable {
        let pid: Int32
        private let lock = NSLock()
        private var processHandle: HANDLE?
        private var exitStatus: Int32?

        init(pid: Int32, processHandle: HANDLE) {
            self.pid = pid
            self.processHandle = processHandle
        }

        deinit {
            lock.lock()
            let h = processHandle
            processHandle = nil
            lock.unlock()
            if let h { CloseHandle(h) }
        }

        func poll() -> Int32? {
            lock.lock()
            defer { lock.unlock() }
            if let done = exitStatus { return done }
            guard let proc = processHandle else { return exitStatus }
            var code: DWORD = 0
            guard GetExitCodeProcess(proc, &code) else {
                CloseHandle(proc)
                processHandle = nil
                exitStatus = 1
                return 1
            }
            if code == 259 { return nil } // STILL_ACTIVE
            CloseHandle(proc)
            processHandle = nil
            let signed = Int32(bitPattern: code)
            exitStatus = signed
            return signed
        }
    }

    public func launch(
        executable: String,
        arguments: [String],
        workingDirectory: URL,
        environment: [String: String],
        logFile: URL
    ) throws -> any AnalogChildProcess {
        var sa = SECURITY_ATTRIBUTES()
        sa.nLength = DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size)
        sa.bInheritHandle = true

        let nulHandle = "NUL".withCString(encodedAs: UTF16.self) {
            CreateFileW($0, DWORD(GENERIC_READ), DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE),
                        &sa, DWORD(OPEN_EXISTING), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
        }
        guard let nulHandle, nulHandle != INVALID_HANDLE_VALUE else {
            throw AnalogRunError("CreateFileW(NUL) failed: \(GetLastError())")
        }
        defer { CloseHandle(nulHandle) }

        let logHandle = fsPath(logFile).withCString(encodedAs: UTF16.self) {
            CreateFileW($0, DWORD(FILE_APPEND_DATA), DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE),
                        &sa, DWORD(OPEN_ALWAYS), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
        }
        guard let logHandle, logHandle != INVALID_HANDLE_VALUE else {
            throw AnalogRunError("CreateFileW(run.log) failed: \(GetLastError())")
        }
        defer { CloseHandle(logHandle) }

        var si = STARTUPINFOW()
        si.cb = DWORD(MemoryLayout<STARTUPINFOW>.size)
        si.dwFlags = DWORD(STARTF_USESTDHANDLES)
        si.hStdInput = nulHandle
        si.hStdOutput = logHandle
        si.hStdError = logHandle

        let cmdLine = Self.windowsCommandLine([executable] + arguments)
        var envBlock: [UInt16] = []
        for (k, v) in environment.sorted(by: { $0.key.lowercased() < $1.key.lowercased() }) {
            envBlock.append(contentsOf: "\(k)=\(v)".utf16)
            envBlock.append(0)
        }
        envBlock.append(0)

        let baseFlags: DWORD = DWORD(CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP | CREATE_UNICODE_ENVIRONMENT)
        let withBreakaway: DWORD = baseFlags | DWORD(CREATE_BREAKAWAY_FROM_JOB)

        func spawn(flags: DWORD) -> (PROCESS_INFORMATION?, DWORD) {
            var pi = PROCESS_INFORMATION()
            var cmdUTF16 = Array(cmdLine.utf16) + [0]
            let ok = executable.withCString(encodedAs: UTF16.self) { appPtr in
                fsPath(workingDirectory).withCString(encodedAs: UTF16.self) { cwdPtr in
                    envBlock.withUnsafeMutableBufferPointer { envBuf in
                        cmdUTF16.withUnsafeMutableBufferPointer { cmdBuf in
                            CreateProcessW(appPtr, cmdBuf.baseAddress, nil, nil, true, flags,
                                           envBuf.baseAddress, cwdPtr, &si, &pi)
                        }
                    }
                }
            }
            return ok ? (pi, 0) : (nil, GetLastError())
        }

        var (pi, err) = spawn(flags: withBreakaway)
        if pi == nil && err == DWORD(ERROR_ACCESS_DENIED) {
            (pi, err) = spawn(flags: baseFlags)
        }
        guard let pi else {
            throw AnalogRunError("CreateProcessW failed: error \(err)")
        }
        CloseHandle(pi.hThread)
        return WindowsHandle(pid: Int32(bitPattern: pi.dwProcessId), processHandle: pi.hProcess)
    }

    /// Quotes argv according to Microsoft's CommandLineToArgvW rules.
    static func windowsCommandLine(_ args: [String]) -> String {
        args.map { arg in
            if !arg.isEmpty && !arg.contains(where: { $0 == " " || $0 == "\t" || $0 == "\"" }) {
                return arg
            }
            var out = "\""
            var backslashes = 0
            for ch in arg {
                if ch == "\\" {
                    backslashes += 1
                } else if ch == "\"" {
                    out += String(repeating: "\\", count: backslashes * 2 + 1) + "\""
                    backslashes = 0
                } else {
                    if backslashes > 0 { out += String(repeating: "\\", count: backslashes); backslashes = 0 }
                    out.append(ch)
                }
            }
            if backslashes > 0 { out += String(repeating: "\\", count: backslashes * 2) }
            out.append("\"")
            return out
        }.joined(separator: " ")
    }
    #else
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
            _ = fm.createFile(atPath: logFile.path, contents: nil)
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
        try? logHandle.close()
        return Handle(process: process)
    }
    #endif
}
