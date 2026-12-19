// Pure-Swift ZIP security validator and extractor (stored & RFC 1951 deflate, CRC-32).
// Ported from gui/analog_channel.py (`member_problem`, `check_zip`). Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public struct PackageError: Error, Equatable, Sendable {
    public enum Kind: String, Sendable {
        case notAllowed = "not_allowed"
        case url, network, size, sha256, zip, member, entry, unpack, hash, missing, cancelled
    }
    public let why: Kind
    public let detail: String

    public init(_ why: Kind, _ detail: String = "") {
        self.why = why
        self.detail = detail
    }
}

public enum ZipArchive {
    public static let unpackFactor: Int64 = 10
    public static let maxMembers = 5000
    public static let maxMemberName = 240

    private static let badExtraIDs: Set<UInt16> = [0x7075, 0x6375] // Info-ZIP unicode path / comment
    private static let badNameChars: Set<UInt32> = Set("<>:\"|?*\\".unicodeScalars.map(\.value))
    private static let reservedNames: Set<String> = {
        var s: Set<String> = ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$", "CLOCK$"]
        for p in ["COM", "LPT"] {
            for n in ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "\u{00B9}", "\u{00B2}", "\u{00B3}"] {
                s.insert(p + n)
            }
        }
        return s
    }()

    public struct Entry: Equatable, Sendable {
        public let relativePath: String
        public let isDirectory: Bool
        public let compressionMethod: UInt16
        public let crc32: UInt32
        public let compressedSize: UInt32
        public let uncompressedSize: UInt32
        public let dataOffset: Int
    }

    /// Why zip member name `name` may not be written on Windows (nil = allowed). Folders end in '/'.
    public static func memberProblem(_ name: String) -> String? {
        guard !name.isEmpty, name.count <= maxMemberName else { return "empty or too long" }
        if name.hasPrefix("/") { return "absolute path" }
        let scalars = Array(name.unicodeScalars)
        if scalars.count > 1, scalars[1].value == 0x3A { return "drive letter" }
        if scalars.contains(where: { badNameChars.contains($0.value) || $0.value < 32 || $0.value == 127 }) {
            return "a backslash, colon or other character Windows refuses"
        }
        let trimmed = name.hasSuffix("/") ? String(name.dropLast()) : name
        for rawPart in trimmed.split(separator: "/", omittingEmptySubsequences: false) {
            let p = String(rawPart)
            if p.isEmpty || p == "." || p == ".." { return "an empty, . or .. part" }
            if p.hasSuffix(".") || p.hasSuffix(" ") { return "a part that ends in a dot or a space" }
            let stem = String(p.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)[0])
                .replacingOccurrences(of: #" +$"#, with: "", options: .regularExpression)
                .uppercased()
            if reservedNames.contains(stem) { return "a Windows device name" }
        }
        return nil
    }

    /// Validates a ZIP archive against every contract rule before anything is written to disk.
    public static func check(data: Data, size: Int64, entryPath: String) throws(PackageError) -> [Entry] {
        let bytes = Array(data)
        let eocd = try findEOCD(in: bytes)
        let entryCount = Int(u16(bytes, eocd + 10))
        let cdSize = Int(u32(bytes, eocd + 12))
        let cdOffset = Int(u32(bytes, eocd + 16))
        guard entryCount > 0, entryCount <= maxMembers else {
            throw PackageError(.zip, "\(entryCount) members")
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= bytes.count else {
            throw PackageError(.zip, "central directory out of bounds")
        }

        var out: [Entry] = []
        var seen: Set<String> = []
        var implied: Set<String> = []
        var files: Set<String> = []
        var total: Int64 = 0
        var pos = cdOffset

        for _ in 0..<entryCount {
            guard pos + 46 <= cdOffset + cdSize, u32(bytes, pos) == 0x0201_4B50 else {
                throw PackageError(.zip, "bad central directory header")
            }
            let flags = u16(bytes, pos + 8)
            let method = u16(bytes, pos + 10)
            let crc = u32(bytes, pos + 16)
            let compSize = u32(bytes, pos + 20)
            let uncompSize = u32(bytes, pos + 24)
            let nameLen = Int(u16(bytes, pos + 28))
            let extraLen = Int(u16(bytes, pos + 30))
            let commentLen = Int(u16(bytes, pos + 32))
            let extAttr = u32(bytes, pos + 38)
            let localOffset = Int(u32(bytes, pos + 42))
            guard pos + 46 + nameLen + extraLen + commentLen <= cdOffset + cdSize else {
                throw PackageError(.zip, "truncated central directory entry")
            }
            let nameBytes = bytes[(pos + 46)..<(pos + 46 + nameLen)]
            let extraBytes = bytes[(pos + 46 + nameLen)..<(pos + 46 + nameLen + extraLen)]
            pos += 46 + nameLen + extraLen + commentLen

            guard let name = decodeFilename(nameBytes, utf8: (flags & 0x0800) != 0) else {
                throw PackageError(.zip, "unreadable filename")
            }
            if let bad = memberProblem(name) {
                throw PackageError(.member, "\(name): \(bad)")
            }
            let isDir = name.hasSuffix("/")
            let unixMode = (extAttr >> 16) & 0o170000
            let sIfReg: UInt32 = 0o100000
            let sIfDir: UInt32 = 0o040000
            if (unixMode != 0 && unixMode != sIfReg && unixMode != sIfDir)
                || (extAttr & 0x400) != 0
                || (unixMode == sIfDir && !isDir)
                || (unixMode == sIfReg && isDir) {
                throw PackageError(.member, "\(name): not a plain file or folder")
            }
            if isDir && (uncompSize != 0 || compSize != 0) {
                throw PackageError(.member, "\(name): a folder with data")
            }
            if (flags & 0x1) != 0 {
                throw PackageError(.member, "\(name): encrypted")
            }
            if method != 0 && method != 8 {
                throw PackageError(.member, "\(name): compression \(method)")
            }

            // Local file header check
            guard localOffset >= 0, localOffset + 30 <= bytes.count, u32(bytes, localOffset) == 0x0403_4B50 else {
                throw PackageError(.zip, "no local header for \(name)")
            }
            let lNameLen = Int(u16(bytes, localOffset + 26))
            let lExtraLen = Int(u16(bytes, localOffset + 28))
            let dataStart = localOffset + 30 + lNameLen + lExtraLen
            guard dataStart <= bytes.count, dataStart + Int(compSize) <= bytes.count else {
                throw PackageError(.zip, "cut local header for \(name)")
            }
            let lNameBytes = bytes[(localOffset + 30)..<(localOffset + 30 + lNameLen)]
            let lExtraBytes = bytes[(localOffset + 30 + lNameLen)..<dataStart]
            let lName = decodeFilename(lNameBytes, utf8: (flags & 0x0800) != 0)
            if lName != name {
                throw PackageError(.member, "\(name): the local header names \(lName ?? "nil")")
            }
            if hasBadExtra(extraBytes) || hasBadExtra(lExtraBytes) {
                throw PackageError(.member, "\(name): an Info-ZIP unicode field")
            }

            let rel = isDir ? String(name.dropLast()) : name
            let folded = rel.precomposedStringWithCanonicalMapping.lowercased()
            if !seen.insert(folded).inserted {
                throw PackageError(.member, "\(name): two names for one file on Windows")
            }
            let parts = folded.split(separator: "/").map(String.init)
            if parts.count > 1 {
                for i in 1..<parts.count {
                    implied.insert(parts[0..<i].joined(separator: "/"))
                }
            }
            if !isDir { files.insert(folded) }
            total += Int64(uncompSize)
            out.append(Entry(
                relativePath: rel, isDirectory: isDir, compressionMethod: method,
                crc32: crc, compressedSize: compSize, uncompressedSize: uncompSize, dataOffset: dataStart
            ))
        }

        let conflicts = files.intersection(implied)
        if let first = conflicts.sorted().first {
            throw PackageError(.member, "a file and a folder with one name: \(first)")
        }
        if total > unpackFactor * size {
            throw PackageError(.zip, "unpacks to \(total) bytes, more than \(unpackFactor) x \(size)")
        }
        let filePaths = Set(out.filter { !$0.isDirectory }.map(\.relativePath))
        if !filePaths.contains(entryPath) {
            throw PackageError(.entry, "\(entryPath) is not a file in the zip")
        }
        return out
    }

    public static func check(url: URL, size: Int64, entryPath: String) throws(PackageError) -> [Entry] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw PackageError(.zip, "\(error)")
        }
        return try check(data: data, size: size, entryPath: entryPath)
    }

    /// Extracts one validated entry from `archiveData`, checking CRC-32 and exact uncompressed length.
    public static func extract(_ entry: Entry, from archiveData: Data) throws(PackageError) -> Data {
        guard !entry.isDirectory else { return Data() }
        let end = entry.dataOffset + Int(entry.compressedSize)
        guard entry.dataOffset >= 0, end <= archiveData.count else {
            throw PackageError(.zip, "entry data out of bounds")
        }
        let slice = Array(archiveData[entry.dataOffset..<end])
        let raw: [UInt8]
        switch entry.compressionMethod {
        case 0:
            raw = slice
        case 8:
            raw = try inflateRaw(slice, maxOutput: Int(entry.uncompressedSize))
        default:
            throw PackageError(.zip, "unsupported compression \(entry.compressionMethod)")
        }
        guard raw.count == Int(entry.uncompressedSize) else {
            throw PackageError(.zip, "size mismatch for \(entry.relativePath)")
        }
        guard crc32(raw) == entry.crc32 else {
            throw PackageError(.zip, "CRC mismatch for \(entry.relativePath)")
        }
        return Data(raw)
    }

    // MARK: - ZIP helpers

    private static func findEOCD(in bytes: [UInt8]) throws(PackageError) -> Int {
        guard bytes.count >= 22 else { throw PackageError(.zip, "too small to be a zip") }
        let minStart = max(0, bytes.count - 22 - 65535)
        for i in stride(from: bytes.count - 22, through: minStart, by: -1) {
            if u32(bytes, i) == 0x0605_4B50 {
                let commentLen = Int(u16(bytes, i + 20))
                if i + 22 + commentLen == bytes.count {
                    return i
                }
            }
        }
        throw PackageError(.zip, "no end-of-central-directory record")
    }

    private static func hasBadExtra(_ extra: ArraySlice<UInt8>) -> Bool {
        var i = extra.startIndex
        while i + 4 <= extra.endIndex {
            let hid = UInt16(extra[i]) | (UInt16(extra[i + 1]) << 8)
            let len = Int(UInt16(extra[i + 2]) | (UInt16(extra[i + 3]) << 8))
            if badExtraIDs.contains(hid) { return true }
            i += 4 + len
        }
        return i != extra.endIndex
    }

    private static func u16(_ b: [UInt8], _ i: Int) -> UInt16 {
        UInt16(b[i]) | (UInt16(b[i + 1]) << 8)
    }

    private static func u32(_ b: [UInt8], _ i: Int) -> UInt32 {
        UInt32(b[i]) | (UInt32(b[i + 1]) << 8) | (UInt32(b[i + 2]) << 16) | (UInt32(b[i + 3]) << 24)
    }

    private static func decodeFilename(_ bytes: ArraySlice<UInt8>, utf8: Bool) -> String? {
        if utf8 { return String(bytes: bytes, encoding: .utf8) }
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(bytes.count)
        for b in bytes {
            let code = b < 0x80 ? UInt32(b) : cp437High[Int(b - 0x80)]
            guard let scalar = UnicodeScalar(code) else { return nil }
            scalars.append(scalar)
        }
        return String(scalars)
    }

    private static let cp437High: [UInt32] = [
        0x00C7, 0x00FC, 0x00E9, 0x00E2, 0x00E4, 0x00E0, 0x00E5, 0x00E7, 0x00EA, 0x00EB, 0x00E8, 0x00EF, 0x00EE, 0x00EC, 0x00C4, 0x00C5,
        0x00C9, 0x00E6, 0x00C6, 0x00F4, 0x00F6, 0x00F2, 0x00FB, 0x00F9, 0x00FF, 0x00D6, 0x00DC, 0x00A2, 0x00A3, 0x00A5, 0x20A7, 0x0192,
        0x00E1, 0x00ED, 0x00F3, 0x00FA, 0x00F1, 0x00D1, 0x00AA, 0x00BA, 0x00BF, 0x2310, 0x00AC, 0x00BD, 0x00BC, 0x00A1, 0x00AB, 0x00BB,
        0x2591, 0x2592, 0x2593, 0x2502, 0x2524, 0x2561, 0x2562, 0x2556, 0x2555, 0x2563, 0x2551, 0x2557, 0x255D, 0x255C, 0x255B, 0x2510,
        0x2514, 0x2534, 0x252C, 0x251C, 0x2500, 0x253C, 0x255E, 0x255F, 0x255A, 0x2554, 0x2569, 0x2566, 0x2560, 0x2550, 0x256C, 0x2567,
        0x2568, 0x2564, 0x2565, 0x2559, 0x2558, 0x2552, 0x2553, 0x256B, 0x256A, 0x2518, 0x250C, 0x2588, 0x2584, 0x258C, 0x2590, 0x2580,
        0x03B1, 0x00DF, 0x0393, 0x03C0, 0x03A3, 0x03C3, 0x00B5, 0x03C4, 0x03A6, 0x0398, 0x03A9, 0x03B4, 0x221E, 0x03C6, 0x03B5, 0x2229,
        0x2261, 0x00B1, 0x2265, 0x2264, 0x2320, 0x2321, 0x00F7, 0x2248, 0x00B0, 0x2219, 0x00B7, 0x221A, 0x207F, 0x00B2, 0x25A0, 0x00A0,
    ]

    // MARK: - IEEE 802.3 CRC-32

    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            crc = crcTable[Int((crc ^ UInt32(b)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1) }
        return c
    }

    // MARK: - RFC 1951 raw DEFLATE decompressor

    private struct BitReader {
        let bytes: [UInt8]
        var bytePos = 0
        var bitBuf: UInt32 = 0
        var bitCount = 0

        mutating func readBits(_ n: Int) throws(PackageError) -> Int {
            while bitCount < n {
                guard bytePos < bytes.count else { throw PackageError(.zip, "unexpected EOF in deflate stream") }
                bitBuf |= UInt32(bytes[bytePos]) << bitCount
                bytePos += 1
                bitCount += 8
            }
            let val = Int(bitBuf & ((UInt32(1) << n) - 1))
            bitBuf >>= n
            bitCount -= n
            return val
        }

        mutating func alignToByte() {
            let drop = bitCount & 7
            bitBuf >>= drop
            bitCount -= drop
        }

        mutating func readAlignedBytes(_ n: Int) throws(PackageError) -> [UInt8] {
            alignToByte()
            var out: [UInt8] = []
            out.reserveCapacity(n)
            while bitCount >= 8, out.count < n {
                out.append(UInt8(bitBuf & 0xFF))
                bitBuf >>= 8
                bitCount -= 8
            }
            let rem = n - out.count
            guard bytePos + rem <= bytes.count else { throw PackageError(.zip, "truncated stored block") }
            out.append(contentsOf: bytes[bytePos..<(bytePos + rem)])
            bytePos += rem
            return out
        }
    }

    private struct Huffman {
        var counts: [Int]
        var symbols: [Int]

        init(lengths: [Int]) throws(PackageError) {
            var counts = Array(repeating: 0, count: 16)
            for l in lengths {
                guard l >= 0, l <= 15 else { throw PackageError(.zip, "bad huffman code length") }
                if l > 0 { counts[l] += 1 }
            }
            var offsets = Array(repeating: 0, count: 16)
            var total = 0
            for bits in 1...15 {
                offsets[bits] = total
                total += counts[bits]
            }
            var symbols = Array(repeating: 0, count: total)
            for (sym, l) in lengths.enumerated() where l > 0 {
                symbols[offsets[l]] = sym
                offsets[l] += 1
            }
            self.counts = counts
            self.symbols = symbols
        }

        func decode(_ reader: inout BitReader) throws(PackageError) -> Int {
            var code = 0, first = 0, index = 0
            for len in 1...15 {
                code |= try reader.readBits(1)
                let count = counts[len]
                if code - count < first {
                    return symbols[index + (code - first)]
                }
                index += count
                first = (first + count) << 1
                code <<= 1
            }
            throw PackageError(.zip, "invalid huffman code")
        }
    }

    private static let fixedLitLen: Huffman = {
        var lengths = Array(repeating: 8, count: 288)
        for i in 144..<256 { lengths[i] = 9 }
        for i in 256..<280 { lengths[i] = 7 }
        return try! Huffman(lengths: lengths)
    }()

    private static let fixedDist: Huffman = try! Huffman(lengths: Array(repeating: 5, count: 32))
    private static let lenBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
                                  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lenExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
                                   3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
                                   257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
                                    7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let clOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    static func inflateRaw(_ compressed: [UInt8], maxOutput: Int) throws(PackageError) -> [UInt8] {
        var reader = BitReader(bytes: compressed)
        var out: [UInt8] = []
        out.reserveCapacity(min(maxOutput, 65536))
        var isFinal = 0
        while isFinal == 0 {
            isFinal = try reader.readBits(1)
            let btype = try reader.readBits(2)
            if btype == 0 {
                let hdr = try reader.readAlignedBytes(4)
                let len = Int(hdr[0]) | (Int(hdr[1]) << 8)
                let nlen = Int(hdr[2]) | (Int(hdr[3]) << 8)
                guard (len ^ 0xFFFF) == nlen else { throw PackageError(.zip, "bad stored block length") }
                guard out.count + len <= maxOutput else { throw PackageError(.zip, "deflate output exceeds declared size") }
                out.append(contentsOf: try reader.readAlignedBytes(len))
            } else if btype == 1 || btype == 2 {
                let litTree: Huffman
                let distTree: Huffman
                if btype == 1 {
                    litTree = fixedLitLen
                    distTree = fixedDist
                } else {
                    let hlit = try reader.readBits(5) + 257
                    let hdist = try reader.readBits(5) + 1
                    let hclen = try reader.readBits(4) + 4
                    guard hlit <= 286, hdist <= 30 else { throw PackageError(.zip, "bad dynamic huffman counts") }
                    var clLengths = Array(repeating: 0, count: 19)
                    for i in 0..<hclen { clLengths[clOrder[i]] = try reader.readBits(3) }
                    let clTree = try Huffman(lengths: clLengths)
                    var lengths: [Int] = []
                    lengths.reserveCapacity(hlit + hdist)
                    while lengths.count < hlit + hdist {
                        let sym = try clTree.decode(&reader)
                        if sym < 16 {
                            lengths.append(sym)
                        } else if sym == 16 {
                            guard let prev = lengths.last else { throw PackageError(.zip, "repeat with no previous length") }
                            let rep = try reader.readBits(2) + 3
                            lengths.append(contentsOf: repeatElement(prev, count: rep))
                        } else if sym == 17 {
                            let rep = try reader.readBits(3) + 3
                            lengths.append(contentsOf: repeatElement(0, count: rep))
                        } else if sym == 18 {
                            let rep = try reader.readBits(7) + 11
                            lengths.append(contentsOf: repeatElement(0, count: rep))
                        } else {
                            throw PackageError(.zip, "bad code-length symbol")
                        }
                    }
                    guard lengths.count == hlit + hdist else { throw PackageError(.zip, "code-length overrun") }
                    litTree = try Huffman(lengths: Array(lengths[0..<hlit]))
                    distTree = try Huffman(lengths: Array(lengths[hlit..<(hlit + hdist)]))
                }
                while true {
                    let sym = try litTree.decode(&reader)
                    if sym < 256 {
                        guard out.count < maxOutput else { throw PackageError(.zip, "deflate output exceeds declared size") }
                        out.append(UInt8(sym))
                    } else if sym == 256 {
                        break
                    } else {
                        let lenIdx = sym - 257
                        guard lenIdx >= 0, lenIdx < lenBase.count else { throw PackageError(.zip, "bad length symbol") }
                        let length = lenBase[lenIdx] + (lenExtra[lenIdx] > 0 ? try reader.readBits(lenExtra[lenIdx]) : 0)
                        let distSym = try distTree.decode(&reader)
                        guard distSym >= 0, distSym < distBase.count else { throw PackageError(.zip, "bad distance symbol") }
                        let dist = distBase[distSym] + (distExtra[distSym] > 0 ? try reader.readBits(distExtra[distSym]) : 0)
                        guard dist <= out.count else { throw PackageError(.zip, "distance before start of output") }
                        guard out.count + length <= maxOutput else { throw PackageError(.zip, "deflate output exceeds declared size") }
                        for _ in 0..<length {
                            out.append(out[out.count - dist])
                        }
                    }
                }
            } else {
                throw PackageError(.zip, "reserved deflate block type 3")
            }
        }
        return out
    }
}
