import Foundation
import Testing
@testable import GogglesWindows

/// What the Python does with the capture helper (tests/swift_core/golden_helper.py).
@Suite("The capture helper is started and read as the Python does it")
struct GoldenTests {
    private nonisolated(unsafe) static let all: [String: Any] = {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Golden/helper.json")
        return try! JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
    }()

    @Test func command() {
        for one in Self.all["command"] as! [[String: Any]] {
            let mine = CaptureHelper.arguments(screen: .init(), fps: one["fps"] as! Int, megabits: one["mbit"] as! Double)
            let python = one["arguments"] as! [String]
            func pairs(_ words: [String]) -> [String] {     // the order does not matter
                words.reduce(into: []) { all, word in
                    if word.hasPrefix("--") { all.append(word) } else { all[all.count - 1] += " " + word }
                }.sorted()
            }
            #expect(pairs(mine) == pairs(python))
        }
    }

    @Test func pictures() {
        func bytes(_ hex: String) -> [UInt8] {
            let digits = Array(hex.utf8)
            return stride(from: 0, to: digits.count, by: 2).map { UInt8(String(decoding: digits[$0..<($0 + 2)], as: UTF8.self), radix: 16)! }
        }
        var damaged = 0
        for (n, steps) in (Self.all["records"] as! [[[Any]]]).enumerated() {
            var records = HelperRecords()
            for (i, step) in steps.enumerated() {
                let mine = try? records.feed(bytes(step[0] as! String))
                let python = (step[1] as? [[Any]])?.map { HelperRecords.Picture(data: bytes($0[0] as! String), isKey: $0[1] as! Bool) }
                #expect(mine == python, "stream \(n), piece \(i)")
                damaged += python == nil ? 1 : 0
            }
        }
        #expect(damaged == 3)
    }

    @Test func lines() {
        for (n, steps) in (Self.all["lines"] as! [[[Any]]]).enumerated() {
            var lines = HelperLines()
            for (i, step) in steps.enumerated() {
                var rate: Int?
                if case .screen(_, let hertz?)? = lines.take(step[0] as! String) { rate = HelperLines.rate(fps: 100, hertz: hertz) }
                #expect(rate == step[1] as? Int, "helper \(n), line \(i)")
                if let python = step[2] as? Bool { #expect(lines.keptUp() == python, "helper \(n), line \(i)") }
            }
        }
    }
}
