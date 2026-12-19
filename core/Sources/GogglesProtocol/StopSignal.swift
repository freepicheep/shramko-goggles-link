// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
#if os(Windows)
import WinSDK
#endif

/// The user's Stop, and the clock every wait goes through.
///
/// `request` may come from any thread, at any time: waits end at once, commands get a moment to finish, and the
/// next step throws `Interrupted`. After `shield` nothing is interrupted any more, because what runs then is the
/// sequence that gives the goggles their protection back.
public final class StopSignal: SessionClock, @unchecked Sendable {
    private let condition = NSCondition()
    private var isRequested = false
    private var isShielded = false

    /// - Parameter shielded: for a sequence that nothing may interrupt from its start.
    public init(shielded: Bool = false) { isShielded = shielded }

    #if os(Windows)
    /// Foundation's uptime moves in steps of up to 16 ms there, and pictures are 10 ms apart.
    public var now: Double {
        var ticks = LARGE_INTEGER()
        QueryPerformanceCounter(&ticks)
        return Double(ticks.QuadPart) / Self.ticksPerSecond
    }

    private static let ticksPerSecond: Double = {
        var ticks = LARGE_INTEGER()
        QueryPerformanceFrequency(&ticks)
        return Double(ticks.QuadPart)
    }()
    #else
    public var now: Double { ProcessInfo.processInfo.systemUptime }
    #endif

    public func request() { change { isRequested = true } }
    public func shield() { change { isShielded = true } }

    /// Wakes `wait`, after something its condition looks at has changed.
    public func wake() { change {} }

    /// Whether a Stop takes effect now.
    public var interrupts: Bool { condition.withLock { isRequested && !isShielded } }
    /// Whether a Stop was ever asked for.
    public var wasRequested: Bool { condition.withLock { isRequested } }

    public func check() throws(Interrupted) {
        if interrupts { throw Interrupted() }
    }

    public func sleep(_ seconds: Double) throws(Interrupted) {
        _ = wait(until: now + seconds, graceAfterStop: 0) { false }
        try check()
    }

    /// Waits until `isDone`, the deadline, or `graceAfterStop` seconds after a Stop. True when done. `isDone` must
    /// not use this object.
    public func wait(until deadline: Double, graceAfterStop: Double, for isDone: () -> Bool) -> Bool {
        condition.withLock {
            var end = deadline, isStopping = false
            while !isDone() {
                if isRequested, !isShielded, !isStopping {
                    isStopping = true
                    end = min(end, now + graceAfterStop)
                }
                let left = end - now
                if left <= 0 { return false }
                _ = condition.wait(until: Date(timeIntervalSinceNow: left))
            }
            return true
        }
    }

    private func change(_ body: () -> Void) {
        condition.withLock {
            body()
            condition.broadcast()
        }
    }
}
