import Foundation
import GogglesProtocol
import Testing

@Suite("Stop signal")
struct StopSignalTests {
    /// On a thread of its own: on a small computer the other tests keep the shared ones busy for seconds.
    private func after(_ seconds: Double, _ body: @escaping @Sendable () -> Void) {
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: seconds)
            body()
        }
    }

    @Test func aStopEndsAWaitAtOnce() {
        let signal = StopSignal(), start = signal.now
        after(0.05) { signal.request() }
        #expect(throws: Interrupted.self) { try signal.sleep(30) }
        #expect(signal.now - start < 5)
        #expect(throws: Interrupted.self) { try signal.check() }
    }

    @Test func nothingInterruptsAfterTheShield() throws {
        let signal = StopSignal()
        signal.request()
        signal.shield()
        let start = signal.now
        try signal.sleep(0.05)
        #expect(signal.now - start >= 0.05)
        #expect(signal.wasRequested && !signal.interrupts)
    }

    @Test func somethingInFlightGetsItsGrace() {
        let signal = StopSignal(), isDone = Locked(false)
        signal.request()
        after(0.05) { isDone.value = true; signal.wake() }
        #expect(signal.wait(until: signal.now + 30, graceAfterStop: 5) { isDone.value })
        let start = signal.now
        #expect(!signal.wait(until: signal.now + 30, graceAfterStop: 0.05) { false })
        #expect(signal.now - start < 5)
    }
}
