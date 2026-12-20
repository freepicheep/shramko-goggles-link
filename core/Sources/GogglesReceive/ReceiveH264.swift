// H.264 Annex-B helpers for the Goggles -> PC receiver: NAL splitting, picture count, SPS dimensions,
// recovery point SEI injection (H.264 D.1.8) for mid-stream join, and 4-byte length framing.
// Ported from gui/recv/h264.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public enum ReceiveH264 {
    public static let nalSlice: UInt8 = 1
    public static let nalIDR: UInt8 = 5
    public static let nalSEI: UInt8 = 6
    public static let nalSPS: UInt8 = 7
    public static let nalPPS: UInt8 = 8
    public static let nalAUD: UInt8 = 9

    public static let seiRecoveryPointPayloadType = 6
    public static let recoveryFrames = 20

    /// Exact H.264 recovery point SEI NAL for `recovery_frame_cnt = 20` (with 4-byte Annex-B start code).
    public static let recoveryPointSEI: [UInt8] = [
        0x00, 0x00, 0x00, 0x01, 0x06, 0x06, 0x02, 0x0A, 0x84, 0x80,
    ]

    private static let highProfiles: Set<Int> = [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135]

    public struct NALSpan: Equatable, Sendable {
        public let begin: Int
        public let start: Int
        public let end: Int
    }

    /// Finds `(begin, start, end)` for every Annex-B NAL unit.
    public static func nalSpans(_ data: [UInt8]) -> [NALSpan] {
        var spans: [NALSpan] = []
        let count = data.count
        var starts: [(begin: Int, start: Int)] = []
        var i = 0
        while i + 2 < count {
            if data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
                let begin = (i > 0 && data[i - 1] == 0) ? i - 1 : i
                starts.append((begin, i + 3))
                i += 3
            } else {
                i += 1
            }
        }
        for (idx, item) in starts.enumerated() {
            let end = (idx + 1 < starts.count) ? starts[idx + 1].begin : count
            if end > item.start {
                spans.append(NALSpan(begin: item.begin, start: item.start, end: end))
            }
        }
        return spans
    }

    /// Returns each NAL unit without its Annex-B start code.
    public static func nalUnits(_ data: [UInt8]) -> [[UInt8]] {
        nalSpans(data).map { Array(data[$0.start..<$0.end]) }
    }

    /// Counts pictures starting in this unit (slices starting at macroblock 0).
    public static func pictures(_ unit: [UInt8]) -> Int {
        var count = 0
        for span in nalSpans(unit) {
            let nalType = unit[span.start] & 0x1F
            if (nalType == nalSlice || nalType == nalIDR), span.start + 1 < span.end, (unit[span.start + 1] & 0x80) != 0 {
                count += 1
            }
        }
        return count
    }

    public static func hasSPS(_ unit: [UInt8]) -> Bool {
        nalSpans(unit).contains { (unit[$0.start] & 0x1F) == nalSPS }
    }

    public static func hasIDR(_ unit: [UInt8]) -> Bool {
        nalSpans(unit).contains { (unit[$0.start] & 0x1F) == nalIDR }
    }

    public static func rbsp(_ payload: ArraySlice<UInt8>) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(payload.count)
        var zeros = 0
        for b in payload {
            if zeros >= 2 && b == 3 {
                zeros = 0
                continue
            }
            out.append(b)
            zeros = (b == 0) ? (zeros + 1) : 0
        }
        return out
    }

    public static func seiPayloadTypes(_ nal: [UInt8]) -> [Int] {
        guard !nal.isEmpty, (nal[0] & 0x1F) == nalSEI else { return [] }
        let bytes = rbsp(nal[1...])
        var at = 0
        var types: [Int] = []
        while at < bytes.count && bytes[at] != 0x80 {
            var kind = 0
            while at < bytes.count && bytes[at] == 0xFF {
                kind += 255
                at += 1
            }
            guard at < bytes.count else { break }
            kind += Int(bytes[at])
            at += 1

            var size = 0
            while at < bytes.count && bytes[at] == 0xFF {
                size += 255
                at += 1
            }
            guard at < bytes.count else { break }
            size += Int(bytes[at])
            at += 1

            types.append(kind)
            at += size
        }
        return types
    }

    public static func hasRecoveryPoint(_ unit: [UInt8]) -> Bool {
        for nal in nalUnits(unit) where (nal.first ?? 0) & 0x1F == nalSEI {
            if seiPayloadTypes(nal).contains(seiRecoveryPointPayloadType) { return true }
        }
        return false
    }

    /// Inserts `recoveryPointSEI` immediately after the initial SPS/PPS run when the unit has an SPS
    /// but no IDR and no recovery point SEI (so `ffmpeg -c copy` preserves mid-stream intra-refresh recordings).
    public static func withRecoveryPoint(_ unit: [UInt8]) -> (data: [UInt8], inserted: Bool) {
        if !hasSPS(unit) || hasIDR(unit) || hasRecoveryPoint(unit) {
            return (unit, false)
        }
        var after: Int?
        for span in nalSpans(unit) {
            let kind = unit[span.start] & 0x1F
            if kind == nalSPS || kind == nalPPS {
                after = span.end
            } else if after != nil {
                break
            }
        }
        guard let cut = after else { return (unit, false) }
        var out: [UInt8] = []
        out.reserveCapacity(unit.count + recoveryPointSEI.count)
        out.append(contentsOf: unit[..<cut])
        out.append(contentsOf: recoveryPointSEI)
        out.append(contentsOf: unit[cut...])
        return (out, true)
    }

    /// Parses `(width, height)` in pixels from an SPS NAL (header byte first), applying cropping.
    public static func spsSize(_ nal: [UInt8]) -> (width: Int, height: Int)? {
        guard !nal.isEmpty, (nal[0] & 0x1F) == nalSPS else { return nil }
        var reader = BitReader(rbsp(nal[1...]))
        guard let profile = reader.u(8),
              reader.u(16) != nil,
              reader.ue() != nil else { return nil }

        var chroma = 1
        var separate = 0
        if highProfiles.contains(profile) {
            guard let c = reader.ue() else { return nil }
            chroma = c
            if chroma == 3 {
                guard let sep = reader.u(1) else { return nil }
                separate = sep
            }
            guard reader.ue() != nil, reader.ue() != nil, reader.u(1) != nil else { return nil }
            guard let scalingPresent = reader.u(1) else { return nil }
            if scalingPresent != 0 {
                let listCount = (chroma != 3) ? 8 : 12
                for i in 0..<listCount {
                    guard let present = reader.u(1) else { return nil }
                    if present != 0 {
                        var last = 8
                        var next = 8
                        let size = (i < 6) ? 16 : 64
                        for _ in 0..<size {
                            if next != 0 {
                                guard let delta = reader.se() else { return nil }
                                next = (last + delta + 256) % 256
                            }
                            last = (next == 0) ? last : next
                        }
                    }
                }
            }
        }

        guard reader.ue() != nil, let poc = reader.ue() else { return nil }
        if poc == 0 {
            guard reader.ue() != nil else { return nil }
        } else if poc == 1 {
            guard reader.u(1) != nil, reader.se() != nil, reader.se() != nil,
                  let count = reader.ue() else { return nil }
            for _ in 0..<count {
                guard reader.se() != nil else { return nil }
            }
        }
        guard reader.ue() != nil,
              reader.u(1) != nil,
              let picWidthMbsMinus1 = reader.ue(),
              let picHeightMapUnitsMinus1 = reader.ue(),
              let frameMbsOnly = reader.u(1) else { return nil }
        if frameMbsOnly == 0 {
            guard reader.u(1) != nil else { return nil }
        }
        guard reader.u(1) != nil,
              let cropping = reader.u(1) else { return nil }

        var width = (picWidthMbsMinus1 + 1) * 16
        var height = (2 - frameMbsOnly) * (picHeightMapUnitsMinus1 + 1) * 16
        if cropping != 0 {
            guard let left = reader.ue(),
                  let right = reader.ue(),
                  let top = reader.ue(),
                  let bottom = reader.ue() else { return nil }
            let cx: Int
            let cy: Int
            if chroma == 0 || separate != 0 {
                cx = 1
                cy = 2 - frameMbsOnly
            } else {
                cx = (chroma == 1 || chroma == 2) ? 2 : 1
                cy = (chroma == 1 ? 2 : 1) * (2 - frameMbsOnly)
            }
            width -= (left + right) * cx
            height -= (top + bottom) * cy
        }
        guard width > 0, height > 0 else { return nil }
        return (width, height)
    }

    public static func unitSize(_ unit: [UInt8]) -> (width: Int, height: Int)? {
        for nal in nalUnits(unit) where (nal.first ?? 0) & 0x1F == nalSPS {
            if let size = spsSize(nal) { return size }
        }
        return nil
    }

    /// 4-byte big-endian length-prefixed framing used on stdout between `gl-engine receive` and the Mac app.
    public static func frameUnit(_ unit: [UInt8]) -> Data {
        var out = Data(capacity: 4 + unit.count)
        var len = UInt32(unit.count).bigEndian
        withUnsafeBytes(of: &len) { out.append(contentsOf: $0) }
        out.append(contentsOf: unit)
        return out
    }

    private struct BitReader {
        let data: [UInt8]
        var pos = 0

        init(_ data: [UInt8]) { self.data = data }

        mutating func u(_ n: Int) -> Int? {
            var v = 0
            for _ in 0..<n {
                let byteIdx = pos >> 3
                guard byteIdx < data.count else { return nil }
                let bit = Int((data[byteIdx] >> (7 - (pos & 7))) & 1)
                v = (v << 1) | bit
                pos += 1
            }
            return v
        }

        mutating func ue() -> Int? {
            var zeros = 0
            while true {
                guard let bit = u(1) else { return nil }
                if bit != 0 { break }
                zeros += 1
                if zeros > 31 { return nil }
            }
            if zeros == 0 { return 0 }
            guard let suffix = u(zeros) else { return nil }
            return ((1 << zeros) - 1) + suffix
        }

        mutating func se() -> Int? {
            guard let k = ue() else { return nil }
            return (k & 1) != 0 ? (k + 1) / 2 : -(k / 2)
        }
    }
}
