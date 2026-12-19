// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import GogglesSession
import GogglesStream

/// Everything the window shows about one run of goggles-link.
public struct RunState: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case stream, uninstall }

    public enum Phase: Equatable, Sendable {
        case idle
        case running(SessionState)
        case finished
        case failed(SessionProblem)
    }

    static let mostLines = 1_000

    public private(set) var kind = Kind.stream
    public private(set) var phase = Phase.idle
    public private(set) var device: ConnectedDevice?
    /// Only while the picture is in the goggles.
    public private(set) var numbers: StreamNumbers?
    public private(set) var log: [String] = []
    /// What the user has to know or do in this step.
    public private(set) var notice: String?
    /// The problem was reported; the goggles are still being set back.
    private var problem: SessionProblem?
    private var wantsStop = false

    public init() {}

    static func started(_ kind: Kind) -> RunState {
        var state = RunState()
        (state.kind, state.phase) = (kind, .running(.starting))
        return state
    }

    public var isRunning: Bool { if case .running = phase { true } else { false } }
    public var isStreaming: Bool { phase == .running(.streaming) }

    /// Not once the goggles are being set back, and not while the receiver is being removed: half a removal helps nobody.
    public var canStop: Bool {
        isRunning && phase != .running(.stopping) && phase != .running(.stopped) && kind == .stream
    }

    mutating func askToStop() {
        wantsStop = true
        phase = .running(.stopping)
    }

    mutating func take(_ line: EventLine) {
        switch line {
        case .event(.state(let state)):
            // After the Stop button the run may still name the step it was in.
            phase = .running(wantsStop && state != .stopped ? .stopping : state)
            notice = nil
            if state != .streaming { numbers = nil }
        case .event(.log(let text)): add(text)
        case .event(.warning(let text)):
            add("WARNING: \(text)")
            notice = text
        case .event(.device(let device)): self.device = device.isConnected ? device : nil
        case .event(.numbers(let numbers)): self.numbers = isStreaming ? numbers : nil
        case .event(.picture): break
        case .problem(let problem):
            self.problem = problem
            add(problem.text)
        case .exit(let code): end(code)
        }
    }

    /// For a line that is no event.
    mutating func add(_ text: String) {
        log.append(text)
        if log.count > Self.mostLines { log.removeFirst(log.count - Self.mostLines) }
    }

    /// The program ended. Without an `exit` line before it, it broke off.
    mutating func end(_ code: Int32) {
        guard isRunning else { return }
        (numbers, notice) = (nil, nil)
        if let problem {
            phase = .failed(problem)
        } else if code != 0 {
            phase = .failed(SessionProblem(.internal, "goggles-link ended unexpectedly (code \(code))."))
        } else {
            phase = .finished
        }
    }
}
