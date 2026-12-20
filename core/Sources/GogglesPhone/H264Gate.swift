// H.264 Annex-B access-unit splitter, Exp-Golomb SPS/PPS/slice gate, and constant-time phone pairing.
// Ported from eyepiece-pc/phone_source.py & eyepiece-pc/annexb.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public enum PhoneConstants {
    public static let pairingMaxBytes = 4096
    public static let pairingTimeoutSeconds = 10.0
    public static let recvTimeoutSeconds = 30.0
    public static let acceptTimeoutSeconds = 300.0
    public static let fpsRange = 10...100
    public static let defaultMaxAUBytes = 4 * 1024 * 1024
}

public struct PhoneStreamError: Error, Equatable, Sendable, CustomStringConvertible {
    public let message: String
    public var description: String { message }
    public init(_ message: String) { self.message = message }
}

// MARK: - IPv4 Address Validation & Masking

public enum PhoneNetwork {
    /// Parses a dotted-quad IPv4 address into 4 octets (no leading/trailing junk, strict 0..255).
    static func parseIPv4(_ raw: String) -> (UInt8, UInt8, UInt8, UInt8)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var octets: [UInt8] = []
        for p in parts {
            guard !p.isEmpty, p.allSatisfy(\.isASCII), p.allSatisfy(\.isNumber),
                  let val = UInt8(p), (p.count == 1 || !p.hasPrefix("0")) else { return nil }
            octets.append(val)
        }
        return (octets[0], octets[1], octets[2], octets[3])
    }

    /// Validates that `addr` is loopback or a local-network IPv4 address (RFC1918 / link-local).
    /// Refuses `0.0.0.0` and public addresses.
    public static func checkListenAddress(_ addr: String) throws(PhoneStreamError) -> String {
        guard let (a, b, c, d) = parseIPv4(addr) else {
            throw PhoneStreamError("--phone-bind '\(addr)' is not an IPv4 address; give the PC's own local-network address (e.g. 192.168.1.20) or 127.0.0.1")
        }
        let normalized = "\(a).\(b).\(c).\(d)"
        if a == 0 && b == 0 && c == 0 && d == 0 {
            throw PhoneStreamError("--phone-bind 0.0.0.0 would listen on every network, VPN and public ones too; give the PC's own local-network address instead")
        }
        let isLoopback = a == 127
        let isPrivate = (a == 10)
            || (a == 172 && (16...31).contains(b))
            || (a == 192 && b == 168)
        let isLinkLocal = (a == 169 && b == 254)
        guard isLoopback || isPrivate || isLinkLocal else {
            throw PhoneStreamError("--phone-bind \(normalized) is not a local-network address; the phone listener stays on the local network")
        }
        return normalized
    }

    /// Masks the last octet of non-loopback IPv4 addresses for logs (`192.168.1.x`).
    public static func maskIP(_ addr: String) -> String {
        guard let (a, b, c, d) = parseIPv4(addr) else { return "an address that is not IPv4" }
        if a == 127 { return "\(a).\(b).\(c).\(d)" }
        return "\(a).\(b).\(c).x"
    }
}

// MARK: - Annex-B Access Unit Splitting & Per-Picture Check

public enum AnnexB {
    /// Returns all NAL unit types found in an Annex-B buffer.
    public static func nalTypes(_ data: [UInt8]) -> [UInt8] {
        var types: [UInt8] = []
        var i = 0
        while i + 3 < data.count {
            if data[i] == 0 && data[i + 1] == 0 {
                if data[i + 2] == 1 {
                    types.append(data[i + 3] & 0x1F)
                    i += 4
                    continue
                } else if i + 4 < data.count && data[i + 2] == 0 && data[i + 3] == 1 {
                    types.append(data[i + 4] & 0x1F)
                    i += 5
                    continue
                }
            }
            i += 1
        }
        return types
    }

    public static func isIDR(_ au: [UInt8]) -> Bool {
        nalTypes(au).contains(5)
    }

    public static func vclCount(_ au: [UInt8]) -> Int {
        nalTypes(au).reduce(0) { $0 + ((1...5).contains($1) ? 1 : 0) }
    }

    /// Splits an access unit into `(nalType, rbsp)` pairs with emulation-prevention bytes (`00 00 03 -> 00 00`) removed.
    public static func rbspNALs(_ au: [UInt8]) -> [(type: UInt8, rbsp: [UInt8])] {
        // Locate all start codes.
        var starts: [(codeStart: Int, payloadStart: Int)] = []
        var i = 0
        while i + 2 < au.count {
            if au[i] == 0 && au[i + 1] == 0 {
                if au[i + 2] == 1 {
                    starts.append((i, i + 3))
                    i += 3
                    continue
                } else if i + 3 < au.count && au[i + 2] == 0 && au[i + 3] == 1 {
                    starts.append((i, i + 4))
                    i += 4
                    continue
                }
            }
            i += 1
        }

        var out: [(UInt8, [UInt8])] = []
        for idx in 0..<starts.count {
            let pStart = starts[idx].payloadStart
            var pEnd = (idx + 1 < starts.count) ? starts[idx + 1].codeStart : au.count
            while pEnd > pStart && au[pEnd - 1] == 0 { pEnd -= 1 }
            guard pEnd - pStart >= 2 else { continue }
            let nalType = au[pStart] & 0x1F
            // Remove emulation prevention bytes 00 00 03 -> 00 00
            var rbsp: [UInt8] = []
            rbsp.reserveCapacity(pEnd - pStart - 1)
            var j = pStart + 1
            while j < pEnd {
                if j + 2 < pEnd && au[j] == 0 && au[j + 1] == 0 && au[j + 2] == 3 {
                    rbsp.append(0)
                    rbsp.append(0)
                    j += 3
                } else {
                    rbsp.append(au[j])
                    j += 1
                }
            }
            out.append((nalType, rbsp))
        }
        return out
    }
}

/// Cuts a streaming Annex-B H.264 byte stream into whole access units at AUD boundaries (NAL type 9).
public struct AccessUnitSplitter: Sendable {
    public let maxAUBytes: Int
    private var buffer: [UInt8] = []

    public init(maxAUBytes: Int = PhoneConstants.defaultMaxAUBytes) {
        self.maxAUBytes = maxAUBytes
    }

    private static func findAUD(in bytes: [UInt8], from start: Int) -> Int? {
        var i = start
        while i + 3 < bytes.count {
            if bytes[i] == 0 && bytes[i + 1] == 0 {
                if bytes[i + 2] == 1 && (bytes[i + 3] & 0x1F) == 9 {
                    return i
                }
                if i + 4 < bytes.count && bytes[i + 2] == 0 && bytes[i + 3] == 1 && (bytes[i + 4] & 0x1F) == 9 {
                    return i
                }
            }
            i += 1
        }
        return nil
    }

    public mutating func feed(_ data: [UInt8]) throws(PhoneStreamError) -> [[UInt8]] {
        guard !data.isEmpty else { return [] }
        buffer.append(contentsOf: data)
        var out: [[UInt8]] = []

        // Drop any leading bytes before the first AUD.
        guard let first = Self.findAUD(in: buffer, from: 0) else {
            if buffer.count > maxAUBytes {
                throw PhoneStreamError("stream exceeded \(maxAUBytes) bytes without an access unit delimiter")
            }
            return []
        }
        if first > 0 {
            buffer.removeFirst(first)
        }

        var searchFrom = 4
        while let next = Self.findAUD(in: buffer, from: searchFrom) {
            let au = Array(buffer[0..<next])
            if au.count > maxAUBytes {
                throw PhoneStreamError("access unit of \(au.count) bytes exceeds \(maxAUBytes) byte limit")
            }
            out.append(au)
            buffer.removeFirst(next)
            searchFrom = 4
        }

        if buffer.count > maxAUBytes {
            throw PhoneStreamError("access unit exceeded \(maxAUBytes) byte limit")
        }
        return out
    }

    public mutating func flush() throws(PhoneStreamError) -> [[UInt8]] {
        guard !buffer.isEmpty else { return [] }
        let rest = buffer
        buffer = []
        if rest.count > maxAUBytes {
            throw PhoneStreamError("access unit of \(rest.count) bytes exceeds \(maxAUBytes) byte limit")
        }
        guard Self.findAUD(in: rest, from: 0) == 0 else { return [] }
        return [rest]
    }
}

// MARK: - Exp-Golomb RBSP Bit Reader & Closed-by-Default StreamGate

private struct BitReader {
    let data: [UInt8]
    var pos: Int = 0

    mutating func u(_ count: Int) throws(PhoneStreamError) -> UInt64 {
        guard count >= 0, count <= 64 else { throw PhoneStreamError("invalid bit count") }
        var value: UInt64 = 0
        for _ in 0..<count {
            let byteIndex = pos >> 3
            guard byteIndex < data.count else { throw PhoneStreamError("unexpected end of RBSP") }
            let bit = (data[byteIndex] >> (7 - (pos & 7))) & 1
            value = (value << 1) | UInt64(bit)
            pos += 1
        }
        return value
    }

    mutating func ue() throws(PhoneStreamError) -> UInt64 {
        var zeros = 0
        while try u(1) == 0 {
            zeros += 1
            if zeros > 31 { throw PhoneStreamError("Exp-Golomb code overlong") }
        }
        let suffix = zeros > 0 ? try u(zeros) : 0
        return ((1 as UInt64) << zeros) - 1 + suffix
    }

    mutating func se() throws(PhoneStreamError) -> Int64 {
        let k = try ue()
        if (k & 1) == 1 {
            return Int64((k + 1) / 2)
        } else {
            return -Int64(k / 2)
        }
    }
}

private func skipScalingList(_ b: inout BitReader, size: Int) throws(PhoneStreamError) {
    var last = 8
    var next = 8
    for _ in 0..<size {
        if next != 0 {
            let delta = Int(try b.se())
            next = ((last + delta) % 256 + 256) % 256
        }
        if next != 0 { last = next }
    }
}

public enum H264Gate {
    /// Per-picture check: AUD first, exactly 1 slice, and IDR carries both SPS (7) and PPS (8).
    public static func checkAccessUnit(_ au: [UInt8]) -> (ok: Bool, reason: String) {
        let types = AnnexB.nalTypes(au)
        guard !types.isEmpty else { return (false, "empty access unit") }
        guard types[0] == 9 else { return (false, "access unit does not start with an AUD (NAL 9)") }
        let slices = AnnexB.vclCount(au)
        if slices == 0 { return (false, "access unit holds no slice") }
        if slices > 1 {
            return (false, "\(slices) slices in one frame, the goggles decoder takes one slice per frame")
        }
        if AnnexB.isIDR(au) {
            if !types.contains(7) { return (false, "keyframe (IDR) carries no SPS (NAL 7)") }
            if !types.contains(8) { return (false, "keyframe (IDR) carries no PPS (NAL 8)") }
        }
        return (true, "")
    }

    static func parseSPS(_ rbsp: [UInt8]) throws(PhoneStreamError) -> (spsID: UInt64, width: Int, height: Int, maxRef: UInt64, fps: Double?) {
        var b = BitReader(data: rbsp)
        let profile = try b.u(8)
        _ = try b.u(16) // constraint flags + level_idc
        let spsID = try b.ue()
        if spsID > 31 { throw PhoneStreamError("seq_parameter_set_id \(spsID) out of range") }
        let highProfiles: Set<UInt64> = [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135]
        if highProfiles.contains(profile) {
            let chroma = try b.ue()
            if chroma == 3 { _ = try b.u(1) }
            _ = try b.ue() // bit_depth_luma_minus8
            _ = try b.ue() // bit_depth_chroma_minus8
            _ = try b.u(1) // qpprime_y_zero_transform_bypass_flag
            if try b.u(1) == 1 {
                let count = (chroma == 3) ? 12 : 8
                for i in 0..<count {
                    if try b.u(1) == 1 {
                        try skipScalingList(&b, size: i < 6 ? 16 : 64)
                    }
                }
            }
        }
        _ = try b.ue() // log2_max_frame_num_minus4
        let pocType = try b.ue()
        if pocType == 0 {
            _ = try b.ue()
        } else if pocType == 1 {
            _ = try b.u(1)
            _ = try b.se()
            _ = try b.se()
            let cycle = Int(try b.ue())
            for _ in 0..<cycle { _ = try b.se() }
        }
        let maxRef = try b.ue()
        _ = try b.u(1) // gaps_in_frame_num_value_allowed_flag
        let wMbs = Int(try b.ue()) + 1
        let hMap = Int(try b.ue()) + 1
        let frameMbsOnly = Int(try b.u(1))
        if frameMbsOnly == 0 { _ = try b.u(1) }
        _ = try b.u(1) // direct_8x8_inference_flag
        var cropL = 0, cropR = 0, cropT = 0, cropB = 0
        if try b.u(1) == 1 {
            cropL = Int(try b.ue())
            cropR = Int(try b.ue())
            cropT = Int(try b.ue())
            cropB = Int(try b.ue())
        }
        let rows = 2 - frameMbsOnly
        let width = wMbs * 16 - (cropL + cropR) * 2
        let height = hMap * 16 * rows - (cropT + cropB) * 2 * rows
        var fps: Double?
        if try b.u(1) == 1 { // vui_parameters_present_flag
            if try b.u(1) == 1 { // aspect_ratio_info_present_flag
                if try b.u(8) == 255 {
                    _ = try b.u(16)
                    _ = try b.u(16)
                }
            }
            if try b.u(1) == 1 { _ = try b.u(1) }
            if try b.u(1) == 1 {
                _ = try b.u(3)
                _ = try b.u(1)
                if try b.u(1) == 1 { _ = try b.u(24) }
            }
            if try b.u(1) == 1 {
                _ = try b.ue()
                _ = try b.ue()
            }
            if try b.u(1) == 1 {
                let nut = try b.u(32)
                let scale = try b.u(32)
                _ = try b.u(1)
                if nut > 0 && scale > 0 {
                    fps = Double(scale) / (2.0 * Double(nut))
                }
            }
        }
        return (spsID, width, height, maxRef, fps)
    }

    static func parsePPS(_ rbsp: [UInt8]) throws(PhoneStreamError) -> (ppsID: UInt64, spsID: UInt64, activeMinus1: UInt64) {
        var b = BitReader(data: rbsp)
        let ppsID = try b.ue()
        let spsID = try b.ue()
        _ = try b.u(1)
        _ = try b.u(1)
        if try b.ue() != 0 { throw PhoneStreamError("slice groups in the PPS: not handled") }
        let activeMinus1 = try b.ue()
        return (ppsID, spsID, activeMinus1)
    }

    static func parseSlice(_ rbsp: [UInt8]) throws(PhoneStreamError) -> (sliceType: UInt64, ppsID: UInt64) {
        var b = BitReader(data: rbsp)
        _ = try b.ue() // first_mb_in_slice
        let st = try b.ue()
        if st > 9 { throw PhoneStreamError("slice_type \(st) out of range") }
        let ppsID = try b.ue()
        return (st, ppsID)
    }
}

/// Closed-by-default stream-level validator matching DJI Goggles 3 hardware decoder constraints.
public struct StreamGate: Sendable {
    public let expectedFPS: Int
    public private(set) var streamFPS: Double?
    private var seenFirst = false
    private var sinceKey = 0
    private var spsIDs: Set<UInt64> = []
    private var ppsIDs: Set<UInt64> = []

    public init(expectedFPS: Int = 30) {
        self.expectedFPS = expectedFPS
    }

    private var effectiveRate: Double { streamFPS ?? Double(expectedFPS) }

    public mutating func check(_ au: [UInt8]) throws(PhoneStreamError) {
        if !seenFirst {
            seenFirst = true
            if !AnnexB.isIDR(au) {
                throw PhoneStreamError("the phone stream does not start with a keyframe")
            }
        }
        for (nalType, rbsp) in AnnexB.rbspNALs(au) {
            if nalType == 7 {
                let sps: (spsID: UInt64, width: Int, height: Int, maxRef: UInt64, fps: Double?)
                do {
                    sps = try H264Gate.parseSPS(rbsp)
                } catch {
                    throw PhoneStreamError("the SPS cannot be read (\(error.message)); a stream the check cannot read is not sent to the goggles")
                }
                guard sps.width == 1920 && sps.height == 1080 else {
                    throw PhoneStreamError("the phone stream is \(sps.width)x\(sps.height); the goggles panel has no scaler and needs exactly 1920x1080")
                }
                guard sps.maxRef <= 2 else {
                    throw PhoneStreamError("the SPS allows \(sps.maxRef) reference frames; the goggles decoder needs at most 2")
                }
                if let f = sps.fps { streamFPS = f }
                spsIDs.insert(sps.spsID)
            } else if nalType == 8 {
                let pps: (ppsID: UInt64, spsID: UInt64, activeMinus1: UInt64)
                do {
                    pps = try H264Gate.parsePPS(rbsp)
                } catch {
                    throw PhoneStreamError("the PPS cannot be read (\(error.message)); a stream the check cannot read is not sent to the goggles")
                }
                guard spsIDs.contains(pps.spsID) else {
                    throw PhoneStreamError("the PPS refers to SPS \(pps.spsID), which the stream has not sent")
                }
                guard pps.activeMinus1 == 0 else {
                    throw PhoneStreamError("each frame uses \(pps.activeMinus1 + 1) reference pictures; the goggles need one reference picture per frame")
                }
                ppsIDs.insert(pps.ppsID)
            } else if nalType == 1 || nalType == 5 {
                let slice: (sliceType: UInt64, ppsID: UInt64)
                do {
                    slice = try H264Gate.parseSlice(rbsp)
                } catch {
                    throw PhoneStreamError("a slice header cannot be read (\(error.message)); the picture is not sent to the goggles")
                }
                guard ppsIDs.contains(slice.ppsID) else {
                    throw PhoneStreamError("a picture refers to PPS \(slice.ppsID), which the stream has not sent; the picture is not sent to the goggles")
                }
                if slice.sliceType % 5 == 1 {
                    throw PhoneStreamError("the stream holds a B-frame; the goggles decoder takes no B-frames")
                }
            }
        }

        let rate = effectiveRate
        if rate > 100.0 {
            throw PhoneStreamError("the phone stream runs at \(rate) fps; the goggles decode at most 100 fps")
        }
        if AnnexB.isIDR(au) {
            sinceKey = 0
        } else {
            sinceKey += 1
            if sinceKey > Int(rate) {
                throw PhoneStreamError("no keyframe for \(sinceKey) pictures; the goggles need one about every second")
            }
        }
    }
}

/// Constant-time byte comparison for pairing codes.
func constantTimeEqual(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    guard a.count == b.count else { return false }
    var diff: UInt8 = 0
    for i in 0..<a.count { diff |= a[i] ^ b[i] }
    return diff == 0
}

/// Pairs with a phone over TCP (constant-time code check) and validates every H.264 access unit.
public struct PhoneReceiver: Sendable {
    public let pairingCode: String
    public private(set) var isPaired = false
    private var splitter: AccessUnitSplitter
    private var gate: StreamGate

    public init(pairingCode: String, expectedFPS: Int = 30, maxAUBytes: Int = PhoneConstants.defaultMaxAUBytes) {
        self.pairingCode = pairingCode
        self.splitter = AccessUnitSplitter(maxAUBytes: maxAUBytes)
        self.gate = StreamGate(expectedFPS: expectedFPS)
    }

    public mutating func pair(line: [UInt8]) throws(PhoneStreamError) {
        let prefix = line.prefix { $0 != 0x0A }
        let trimmed = String(decoding: prefix, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard constantTimeEqual(Array(trimmed.utf8), Array(pairingCode.utf8)) else {
            throw PhoneStreamError("pairing code mismatch")
        }
        isPaired = true
    }

    private mutating func validate(_ aus: [[UInt8]]) throws(PhoneStreamError) -> [[UInt8]] {
        for au in aus {
            let (ok, reason) = H264Gate.checkAccessUnit(au)
            guard ok else { throw PhoneStreamError(reason) }
            try gate.check(au)
        }
        return aus
    }

    public mutating func feed(_ data: [UInt8]) throws(PhoneStreamError) -> [[UInt8]] {
        guard isPaired else { throw PhoneStreamError("stream before the pairing code") }
        return try validate(splitter.feed(data))
    }

    public mutating func flush() throws(PhoneStreamError) -> [[UInt8]] {
        guard isPaired else { return [] }
        return try validate(splitter.flush())
    }
}
