// What windows-native/sgl-capture-win.exe writes. Ported from NativeDemuxer (eyepiece-pc/flvdemux.py) and HelperLines
// (eyepiece-pc/native_sender.py). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// Takes the helper's stdout apart: "SGLF", length (4 bytes), flags (1), time (8), then one encoded picture.
struct HelperRecords {
    struct Damaged: Error {}
    struct Picture: Equatable { let data: [UInt8], isKey: Bool }

    private static let head = 17, largest = 8 << 20
    private var buffer: [UInt8] = []

    mutating func feed(_ data: some Sequence<UInt8>) throws(Damaged) -> [Picture] {
        buffer += data
        var pictures: [Picture] = [], at = 0
        while buffer.count - at >= Self.head {
            let name = buffer[at..<(at + 4)]
            let isPicture = name.elementsEqual("SGLF".utf8)
            let length = (0..<4).reduce(0) { $0 | Int(buffer[at + 4 + $1]) << (8 * $1) }
            // "SGLV" is the head pose of a picture in pan mode, which this program does not use.
            guard isPicture || name.elementsEqual("SGLV".utf8), length <= Self.largest else { throw Damaged() }
            let end = at + Self.head + length
            guard buffer.count >= end else { break }
            if isPicture { pictures.append(Picture(data: Array(buffer[(at + Self.head)..<end]), isKey: buffer[at + 8] & 1 == 1)) }
            at = end
        }
        buffer.removeFirst(at)
        return pictures
    }
}

/// Takes the helper's stderr apart.
struct HelperLines {
    enum Line: Equatable {
        /// For the log: which screen and encoder it uses, or that the screen's rate changed.
        case screen(String, hertz: Int?)
        /// Its summary at the end.
        case result(String)
        case other(String)
    }

    private struct Counters { var time = 0, busy = 0 }

    private static let busyShare = 0.85
    private var newest: Counters?, judged = Counters()
    /// The last line that was no counter and no summary: the reason, when the helper ends.
    private(set) var last: String?

    /// nil for a line of counters.
    mutating func take(_ line: String) -> Line? {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { return nil }
        if line.hasPrefix("STAT ") {
            let fields = Dictionary(line.split(separator: " ").dropFirst().compactMap { field -> (Substring, Int)? in
                let parts = field.split(separator: "=")
                return parts.count == 2 ? Int(parts[1]).map { (parts[0], $0) } : nil
            }, uniquingKeysWith: { $1 })
            if let time = fields["t"] { newest = Counters(time: time, busy: fields["busy"] ?? 0) }
            return nil
        }
        if line.hasPrefix("RESULT") { return .result(line) }
        last = line
        if line.firstMatch(of: #/capture output \d+ of /#) != nil {
            return .screen(line, hertz: line.firstMatch(of: #/, screen (\d+) Hz/#).flatMap { Int($0.1) })
        }
        if let match = line.firstMatch(of: #/screen now (\d+) Hz \(was \d+ Hz\)/#) { return .screen(line, hertz: Int(match.1)) }
        return .other(line)
    }

    /// Whether the helper kept up since the last call. Its picture rate follows the screen and says nothing; the share of
    /// the time it spent making pictures does. Without a reading it did.
    mutating func keptUp() -> Bool {
        guard let newest, newest.time > judged.time else { return true }
        let busy = Double(max(newest.busy - judged.busy, 0)) / Double(newest.time - judged.time)
        judged = newest
        return busy < Self.busyShare
    }

    /// The rate that decides what is late: the screen's, when that is below the stream's.
    static func rate(fps: Int, hertz: Int) -> Int { (20..<fps).contains(hertz) ? hertz : fps }
}
