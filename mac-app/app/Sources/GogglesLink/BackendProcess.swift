import Foundation
import GogglesLinkCore

/// One run of the Python backend: starts it, turns its output into events, stops it.
@MainActor
final class BackendProcess {
    enum StartError: Error {
        case couldNotStart(String)
    }

    private static let drainGrace: Duration = .milliseconds(500)
    private static let exitPoll: Duration = .milliseconds(50)

    private let process = Process()
    private let stdinPipe = Pipe()
    private let onEvent: (BackendEvent) -> Void
    private let onEnd: (Int) -> Void
    private var reader: Task<Void, Never>?
    private var stopRequested = false

    init(command: BackendCommand, onEvent: @escaping (BackendEvent) -> Void, onEnd: @escaping (Int) -> Void) {
        self.onEvent = onEvent
        self.onEnd = onEnd
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        process.environment = command.environment
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
    }

    var isRunning: Bool {
        process.isRunning
    }

    func start() throws {
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output      // tracebacks and tool noise show up in the log as plain lines
        // The backend watches this pipe: when the app goes away for any reason, the pipe closes and
        // the backend does its checked stop by itself. Only the engine gets lines through it (`send`).
        process.standardInput = stdinPipe
        // Writing to a helper that just ended must not end the app.
        _ = fcntl(stdinPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        let (chunks, continuation) = AsyncStream<Data>.makeStream()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                continuation.finish()
            } else {
                continuation.yield(data)
            }
        }
        // A grandchild that kept the pipe open must not keep the app waiting for an end that never comes.
        let outputHandle = output.fileHandleForReading
        process.terminationHandler = { _ in
            Task {
                try? await Task.sleep(for: Self.drainGrace)
                outputHandle.readabilityHandler = nil
                continuation.finish()
            }
        }
        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            continuation.finish()
            throw StartError.couldNotStart(error.localizedDescription)
        }
        reader = Task { [weak self] in
            await self?.consume(chunks)
        }
    }

    /// The checked stop: the backend ends the receiver and brings the DJI screen back (5-15 s).
    /// Sent at most once per run: the stop sequence restores the goggles and must not be disturbed.
    func requestStop() {
        guard process.isRunning, !stopRequested else { return }
        stopRequested = true
        kill(process.processIdentifier, SIGINT)
    }

    func send(_ line: String) {
        guard process.isRunning else { return }
        try? stdinPipe.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
    }

    private func consume(_ chunks: AsyncStream<Data>) async {
        var buffer = LineBuffer()
        for await chunk in chunks {
            let result = buffer.appending(chunk)
            buffer = result.buffer
            result.lines.forEach { onEvent(BackendEvent.parse(line: $0)) }
        }
        if let rest = buffer.remainder {
            onEvent(BackendEvent.parse(line: rest))
        }
        while process.isRunning {
            try? await Task.sleep(for: Self.exitPoll)
        }
        onEnd(Int(process.terminationStatus))
    }
}
