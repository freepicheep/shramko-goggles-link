// A dark picture with a line of text, made without any encoder: for systems whose encoder only takes the screen.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// H.264 allows a block of 16 x 16 pixels to be sent as it is, and one without any difference to its dark neighbours in a few
/// bits. A still picture of text needs no more than these two.
struct StillPicture {
    static let width = 1920, height = 1080
    static let background: UInt8 = 16, ink: UInt8 = 110
    private static let block = 16, columns = width / block, rows = (height + block - 1) / block
    private static let grey: UInt8 = 128

    /// Brightness, row after row, up to the full last block.
    private(set) var pixels = [UInt8](repeating: background, count: width * rows * block)

    init(saying text: String) {
        let size = 6, advance = 6 * size, lineHeight = 14 * size
        let lines = Self.wrap(text, at: 40)
        var y = (Self.height - lines.count * lineHeight) / 2
        for line in lines {
            var x = (Self.width - line.count * advance) / 2
            for letter in line {
                for (row, dots) in (Letters.shapes[letter] ?? []).enumerated() {
                    for (column, dot) in dots.enumerated() where dot == "#" { fill(x + column * size, y + row * size, size) }
                }
                x += advance
            }
            y += lineHeight
        }
    }

    static func wrap(_ text: String, at most: Int) -> [String] {
        text.split(separator: " ").reduce(into: []) { lines, word in
            if let last = lines.last, last.count + 1 + word.count <= most {
                lines[lines.count - 1] = last + " " + word
            } else {
                lines.append(String(word))
            }
        }
    }

    private mutating func fill(_ x: Int, _ y: Int, _ size: Int) {
        guard x >= 0, y >= 0, x + size <= Self.width, y + size <= Self.height else { return }
        for row in y..<(y + size) {
            for column in x..<(x + size) { pixels[row * Self.width + column] = Self.ink }
        }
    }

    // MARK: - H.264

    /// One key picture as the goggles take it: High profile, one reference picture, BT.709.
    var accessUnit: [UInt8] {
        var out: [UInt8] = [0, 0, 0, 1, 0x09, 0xF0]
        for (type, payload) in [(UInt8(0x67), Self.sequence), (0x68, Self.picture), (0x65, slice)] {
            out += [0, 0, 0, 1, type]
            var zeros = 0
            for byte in payload {
                // Three bytes that look like the start of a unit get a 3 in between.
                if zeros >= 2, byte <= 3 {
                    out.append(3)
                    zeros = 0
                }
                out.append(byte)
                zeros = byte == 0 ? zeros + 1 : 0
            }
        }
        return out
    }

    private static var sequence: [UInt8] {
        var bits = Bits()
        bits.put(100, 8)                                            // High
        bits.put(0, 8)
        bits.put(42, 8)                                             // level 4.2
        for value in [0, 1, 0, 0] { bits.code(value) }              // id, 4:2:0, 8 bits, 8 bits
        bits.put(0, 2)
        for value in [0, 2, 1] { bits.code(value) }                 // numbers of 4 bits, shown in the order sent, one reference
        bits.put(0, 1)
        bits.code(columns - 1)
        bits.code(rows - 1)
        bits.put(0b111, 3)                                          // whole frames, 8x8 direct, cropped
        for value in [0, 0, 0, (rows * block - height) / 2] { bits.code(value) }
        bits.put(1, 1)                                              // what follows is about showing it
        bits.put(0b001_101_0_1, 8)                                  // any format, limited range, colours named:
        for _ in 0..<3 { bits.put(1, 8) }                           // BT.709
        bits.put(0b00_0001_1, 7)                                    // no more of it but the limits
        for value in [0, 0, 10, 10, 0, 1] { bits.code(value) }      // no reordering, one picture kept
        return bits.ended
    }

    private static var picture: [UInt8] {
        var bits = Bits()
        for _ in 0..<2 { bits.code(0) }                             // ids
        bits.put(0, 2)                                              // plain codes
        for _ in 0..<3 { bits.code(0) }
        bits.put(0, 3)
        for _ in 0..<3 { bits.code(0) }
        bits.put(0b100, 3)                                          // a slice can switch the smoothing off
        return bits.ended
    }

    private var slice: [UInt8] {
        var bits = Bits()
        for value in [0, 7, 0] { bits.code(value) }                 // from the first block, all I, picture parameters 0
        bits.put(0, 4)
        bits.code(0)
        bits.put(0, 2)
        bits.code(0)
        bits.code(1)                                                // no smoothing
        var above = [Bool](repeating: false, count: Self.columns)   // which of them were sent as they are
        for row in 0..<Self.rows {
            var left = false
            for column in 0..<Self.columns {
                let isFull = (row == 0 && column == 0) || needsPixels(row, column)
                if isFull {
                    bits.code(25)
                    bits.align()
                    for y in (row * Self.block)..<((row + 1) * Self.block) {
                        let start = y * Self.width + column * Self.block
                        bits.bytes += pixels[start..<(start + Self.block)]
                    }
                    bits.bytes += repeatElement(Self.grey, count: Self.block * Self.block / 2)
                } else {
                    bits.code(3)                                    // as the average of what is left and above
                    bits.put(0b11, 2)                               // the colour too, same quality
                    // No difference. How that is written depends on the blocks beside it: 16 for one that was sent as it is.
                    let beside = (row > 0 ? [above[column]] : []) + (column > 0 ? [left] : [])
                    beside.contains(true) ? bits.put(0b000011, 6) : bits.put(1, 1)
                }
                (left, above[column]) = (isFull, isFull)
            }
        }
        return bits.ended
    }

    /// Something is drawn in this block, or at the edges it would be taken from.
    private func needsPixels(_ row: Int, _ column: Int) -> Bool {
        let top = row * Self.block, start = column * Self.block
        for y in max(top - 1, 0)..<(top + Self.block) {
            for x in max(start - 1, 0)..<(start + Self.block) where pixels[y * Self.width + x] != Self.background { return true }
        }
        return false
    }
}

private struct Bits {
    var bytes: [UInt8] = []
    private var free = 0

    mutating func put(_ value: Int, _ count: Int) {
        for bit in (0..<count).reversed() {
            if free == 0 {
                bytes.append(0)
                free = 8
            }
            free -= 1
            if value >> bit & 1 == 1 { bytes[bytes.count - 1] |= 1 << free }
        }
    }

    /// Exp-Golomb.
    mutating func code(_ value: Int) {
        let length = Int.bitWidth - (value + 1).leadingZeroBitCount
        put(0, length - 1)
        put(value + 1, length)
    }

    mutating func align() { free = 0 }

    var ended: [UInt8] {
        var copy = self
        copy.put(1, 1)
        return copy.bytes
    }
}

extension H264 {
    /// One dark key picture with this text on it. Only the letters of `Letters` show.
    public static func stillPicture(saying text: String) -> [UInt8] { StillPicture(saying: text).accessUnit }
}

/// 5 x 7 dots, and two more rows below the line. What the texts in the goggles need.
enum Letters {
    static let shapes: [Character: [String]] = {
        var shapes: [Character: [String]] = [" ": []]
        for (letters, rows) in pages {
            for (i, letter) in letters.enumerated() {
                shapes[letter] = rows.map { row in String(Array(row)[(i * 6)..<(i * 6 + 5)]) }
            }
        }
        return shapes
    }()

    private static let pages: [(String, [String])] = [
        ("abcdefghi", [
            "..... #.... ..... ....# ..... ..##. ..... #.... ..#..",
            "..... #.... ..... ....# ..... .#... ..... #.... .....",
            ".###. ####. .###. .#### .###. ####. .#### #.##. .##..",
            "....# #...# #...# #...# #...# .#... #...# ##..# ..#..",
            ".#### #...# #.... #...# ##### .#... #...# #...# ..#..",
            "#...# #...# #...# #...# #.... .#... #...# #...# ..#..",
            ".#### ####. .###. .#### .###. .#... .#### #...# .###.",
            "..... ..... ..... ..... ..... ..... ....# ..... .....",
            "..... ..... ..... ..... ..... ..... .###. ..... .....",
        ]),
        ("jklmnopqr", [
            "...#. #.... .##.. ..... ..... ..... ..... ..... .....",
            "..... #.... ..#.. ..... ..... ..... ..... ..... .....",
            "..##. #..#. ..#.. ##.#. #.##. .###. ####. .#### #.##.",
            "...#. #.#.. ..#.. #.#.# ##..# #...# #...# #...# ##..#",
            "...#. ##... ..#.. #.#.# #...# #...# #...# #...# #....",
            "...#. #.#.. ..#.. #.#.# #...# #...# #...# #...# #....",
            "...#. #..#. .###. #.#.# #...# .###. ####. .#### #....",
            "#..#. ..... ..... ..... ..... ..... #.... ....# .....",
            ".##.. ..... ..... ..... ..... ..... #.... ....# .....",
        ]),
        ("stuvwxyzP", [
            "..... .#... ..... ..... ..... ..... ..... ..... ####.",
            "..... .#... ..... ..... ..... ..... ..... ..... #...#",
            ".#### ####. #...# #...# #...# #...# #...# ##### #...#",
            "#.... .#... #...# #...# #.#.# .#.#. #...# ...#. ####.",
            ".###. .#... #...# #...# #.#.# ..#.. #...# ..#.. #....",
            "....# .#..# #..## .#.#. #.#.# .#.#. #...# .#... #....",
            "####. ..##. .##.# ..#.. .#.#. #...# .#### ##### #....",
            "..... ..... ..... ..... ..... ..... ....# ..... .....",
            "..... ..... ..... ..... ..... ..... .###. ..... .....",
        ]),
        (":/-.,", [
            "..... ....# ..... ..... .....",
            "..#.. ....# ..... ..... .....",
            "..#.. ...#. ..... ..... .....",
            "..... ..#.. ##### ..... .....",
            "..#.. .#... ..... ..... .....",
            "..#.. #.... ..... .##.. .##..",
            "..... #.... ..... .##.. .##..",
            "..... ..... ..... ..... ..#..",
            "..... ..... ..... ..... .#...",
        ]),
    ]
}
