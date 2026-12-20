import Foundation
import Testing
@testable import GogglesStream

/// The decisions of the Python sender on random input (tests/swift_core/golden_stream.py).
@Suite("The stream's rules decide as the Python's do")
struct GoldenStreamTests {
    private nonisolated(unsafe) static let all: [String: Any] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden/stream.json")
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    }()

    private func cases<T>(_ name: String, as _: T.Type = T.self) -> [T] { Self.all[name] as! [T] }

    @Test func whichPictureGoesOut() {
        for (n, one) in cases("queue", as: [String: Any].self).enumerated() {
            var queue = FreshQueue<Int>(fps: one["fps"] as! Int, keyframeSeconds: 1, now: 10)
            for (i, step) in (one["steps"] as! [[Any]]).enumerated() {
                let now = step[1] as! Double
                if step[0] as! String == "put" {
                    queue.put(step[2] as! Int, isKey: step[3] as! Bool, at: now)
                    continue
                }
                var got: Int?
                switch step[0] as! String {
                case "hold": queue.hold(at: now)
                case "asked": queue.askedByCaller(at: now)
                default: got = queue.pick(at: now)?.picture
                }
                let mine = [got ?? -1, queue.needsRestart(at: now) ? 1 : 0, queue.dropped, queue.held, queue.keyRequests]
                let python = [step[2] as! Int, step[3] as! Bool ? 1 : 0, step[4] as! Int, step[5] as! Int, step[6] as! Int]
                guard mine == python else {
                    Issue.record("queue \(n), step \(i) \(step): swift \(mine), python \(python)")
                    break
                }
            }
        }
    }

    @Test(arguments: ["policy", "policy_screen"]) func whenTheQualitySteps(source: String) {
        var steps = 0
        for (n, one) in cases(source, as: [String: Any].self).enumerated() {
            var policy = StepPolicy(fps: one["fps"] as! Int, megabits: one["mbit"] as! Double)
            policy.sessionStarted(at: 10)
            for (i, step) in (one["steps"] as! [[Any]]).enumerated() {
                let now = step[0] as! Double
                if step[1] as! Bool { policy.pictureConfirmed(at: now) }
                let isBig = step[5] as! Bool
                let got = isBig ? policy.pictureWasTooBig(at: now)
                    : policy.judge(.init(sendFPS: step[2] as! Double, lateDropped: step[3] as! Int, isPaused: step[4] as! Bool,
                                         keptUp: step.count > 7 ? step[7] as? Bool : nil), at: now)
                let python = step[6] as? [Any]
                let same = got?.fps == python?[0] as? Int && (python == nil || (abs(got!.megabits - (python![1] as! Double)) < 1e-5
                    && (isBig || got!.reason == python![2] as! String)))
                guard same else {
                    Issue.record("policy \(n), step \(i) \(step): swift \(String(describing: got))")
                    break
                }
                steps += got == nil ? 0 : 1
            }
        }
        #expect(steps > 100)
    }

    @Test func whenHeatPauses() {
        for (n, steps) in cases("health", as: [[Any]].self).enumerated() {
            var pause = HealthPause()
            for step in steps {
                let line = pause.take(.init(rawValue: step[1] as! String)!, why: step[2] as! String, at: step[0] as! Double)
                #expect(pause.isPaused == step[3] as! Bool && line == step[4] as? String, "health \(n): \(step)")
            }
        }
    }

    @Test func whenAStillPictureIsDimmed() {
        for (n, one) in cases("dim", as: [String: Any].self).enumerated() {
            var dim = IdleDim(minutes: (one["minutes"] as! NSNumber).doubleValue)
            for step in one["steps"] as! [[Any]] {
                let now = step[0] as! Double
                if let level = step[1] as? Int { dim.see([20, UInt8(level), 200], at: now) }
                let line = dim.update(at: now)
                #expect(dim.isPaused == step[2] as! Bool && line == step[3] as? String, "dim \(n): \(step)")
            }
        }
    }
}
