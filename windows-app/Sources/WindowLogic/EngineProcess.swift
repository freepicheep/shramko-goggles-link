// Runs goggles-link for the window. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
#if os(Windows)
import WinSDK
#endif

/// A run of goggles-link. When this program ends, for whatever reason, the run stops and sets the goggles back.
protocol Engine: Sendable {
    /// The checked stop. `ended` follows when the goggles are back on their own screen.
    func stop()
}

struct EngineFailure: Error { let text: String }

/// Foundation's `Process` shows a black window for every console program a windowed one starts. This starts goggles-link without
/// one, and the programs goggles-link starts (adb, the screen capture) get no window either.
final class EngineProcess: Engine {
    private static let lastWords = 0.5, longestLine = 1 << 20

    private let input: Pipeline

    /// - Parameters:
    ///   - arguments: words without spaces and quotation marks.
    ///   - line: each line the program writes, on a thread of its own.
    ///   - ended: the exit code, after the last line.
    init(program: URL, arguments: [String], line: @escaping @Sendable ([UInt8]) -> Void,
         ended: @escaping @Sendable (Int32) -> Void) throws(EngineFailure) {
        let child = try Child(program: program, arguments: arguments)
        input = child.input
        let isRead = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            var rest: [UInt8] = []
            while let data = child.output.read() {
                rest += data
                while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                    line(Array(rest[..<end]))
                    rest.removeSubrange(...end)
                }
                if rest.count > Self.longestLine { rest = [] }
            }
            if !rest.isEmpty { line(rest) }
            child.output.close()
            isRead.signal()
        }
        Thread.detachNewThread {
            let code = child.waitForEnd()
            // Another program may have kept the pipe open; its end may never come.
            _ = isRead.wait(timeout: .now() + Self.lastWords)
            ended(code)
        }
    }

    func stop() { input.close() }
    deinit { input.close() }
}

#if os(Windows)
private struct Handle: @unchecked Sendable { var raw: HANDLE? }

/// This program's end of a pipe.
private final class Pipeline: Sendable {
    private let handle: Locked<Handle>
    private let raw: Handle

    init(_ handle: HANDLE?) {
        raw = Handle(raw: handle)
        self.handle = Locked(raw)
    }

    /// nil at the end.
    func read() -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: 1 << 16), count: DWORD = 0
        guard ReadFile(raw.raw, &buffer, DWORD(buffer.count), &count, nil), count > 0 else { return nil }
        return Array(buffer[..<Int(count)])
    }

    func close() {
        handle.with { if let open = $0.raw { _ = CloseHandle(open) }; $0.raw = nil }
    }
}

private struct Child: Sendable {
    let input, output: Pipeline
    private let process: Handle

    init(program: URL, arguments: [String]) throws(EngineFailure) {
        var rights = SECURITY_ATTRIBUTES(nLength: DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size), lpSecurityDescriptor: nil,
                                         bInheritHandle: true)
        var theirInput: HANDLE?, ourInput: HANDLE?, ourOutput: HANDLE?, theirOutput: HANDLE?
        defer { for handle in [theirInput, theirOutput] { if let handle { _ = CloseHandle(handle) } } }
        guard CreatePipe(&theirInput, &ourInput, &rights, 0), CreatePipe(&ourOutput, &theirOutput, &rights, 0) else {
            throw EngineFailure(text: "no pipe (Windows error \(GetLastError()))")
        }
        (input, output) = (Pipeline(ourInput), Pipeline(ourOutput))
        // The program must not hold our ends: it would never see the end of its stdin.
        for handle in [ourInput, ourOutput] { _ = SetHandleInformation(handle, DWORD(HANDLE_FLAG_INHERIT), 0) }

        var start = STARTUPINFOW(), made = PROCESS_INFORMATION()
        start.cb = DWORD(MemoryLayout<STARTUPINFOW>.size)
        start.dwFlags = DWORD(STARTF_USESTDHANDLES)
        (start.hStdInput, start.hStdOutput, start.hStdError) = (theirInput, theirOutput, theirOutput)
        let path = program.withUnsafeFileSystemRepresentation { $0.map { String(cString: $0) } ?? "" }
        var command = Array("\"\(path)\" \(arguments.joined(separator: " "))".utf16) + [0]
        guard CreateProcessW(nil, &command, nil, nil, true, DWORD(CREATE_NO_WINDOW), nil, nil, &start, &made) else {
            let error = GetLastError()
            input.close()
            output.close()
            throw EngineFailure(text: "\(path) does not start (Windows error \(error))")
        }
        _ = CloseHandle(made.hThread)
        process = Handle(raw: made.hProcess)
    }

    func waitForEnd() -> Int32 {
        var code: DWORD = 0
        _ = WaitForSingleObject(process.raw, INFINITE)
        _ = GetExitCodeProcess(process.raw, &code)
        _ = CloseHandle(process.raw)
        return Int32(bitPattern: code)
    }
}
#else
private final class Pipeline: Sendable {
    private let file: FileHandle
    init(_ file: FileHandle) { self.file = file }

    func read() -> [UInt8]? {
        let data = file.availableData
        return data.isEmpty ? nil : Array(data)
    }

    func close() { try? file.close() }
}

private struct Child: Sendable {
    let input, output: Pipeline
    private let process = Process()

    init(program: URL, arguments: [String]) throws(EngineFailure) {
        let input = Pipe(), output = Pipe()
        (self.input, self.output) = (Pipeline(input.fileHandleForWriting), Pipeline(output.fileHandleForReading))
        process.executableURL = program
        process.arguments = arguments
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, output)
        do { try process.run() } catch { throw EngineFailure(text: error.localizedDescription) }
    }

    func waitForEnd() -> Int32 {
        process.waitUntilExit()
        return process.terminationStatus
    }
}
#endif
