// Strict RFC 8259 JSON parser and deterministic encoder: rejects BOM, duplicate keys, non-finite numbers and
// (when required) non-ASCII bytes. Used by the signed analog channel and the runner's final-line parser.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public var stringValue: String? { if case .string(let s) = self { s } else { nil } }
    public var boolValue: Bool? { if case .bool(let b) = self { b } else { nil } }
    public var intValue: Int64? { if case .int(let i) = self { i } else { nil } }
    public var doubleValue: Double? {
        switch self {
        case .int(let i): Double(i)
        case .double(let d): d
        default: nil
        }
    }
    public var arrayValue: [JSONValue]? { if case .array(let a) = self { a } else { nil } }
    public var objectValue: [String: JSONValue]? { if case .object(let o) = self { o } else { nil } }

    public subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { o[key] } else { nil }
    }
}

public enum StrictJSONError: Error, Equatable, Sendable {
    case byteOrderMark
    case notASCII
    case duplicateKey(String)
    case invalid(String)
}

public enum StrictJSON {
    private static let maxDepth = 64

    /// Parses strict RFC 8259 JSON, rejecting BOM, duplicate keys and NaN/Infinity.
    /// When `asciiOnly` is true (signed channel files), any byte >= 0x80 is rejected.
    public static func parse(_ data: Data, asciiOnly: Bool = true) throws(StrictJSONError) -> JSONValue {
        let bytes = Array(data)
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            throw .byteOrderMark
        }
        if asciiOnly, bytes.contains(where: { $0 >= 0x80 }) {
            throw .notASCII
        }
        var parser = Parser(bytes: bytes)
        let value = try parser.parseValue(depth: 0)
        parser.skipWhitespace()
        guard parser.index == bytes.count else {
            throw .invalid("trailing data at byte \(parser.index)")
        }
        return value
    }

    public static func parse(_ text: String, asciiOnly: Bool = false) throws(StrictJSONError) -> JSONValue {
        try parse(Data(text.utf8), asciiOnly: asciiOnly)
    }

    /// Deterministic JSON encoding with sorted object keys. When `asciiOnly` is true, non-ASCII characters are escaped.
    public static func encode(_ value: JSONValue, pretty: Bool = false, asciiOnly: Bool = true) -> Data {
        var out = ""
        write(value, to: &out, indent: pretty ? 0 : nil, asciiOnly: asciiOnly)
        return Data(out.utf8)
    }

    private static func write(_ value: JSONValue, to out: inout String, indent: Int?, asciiOnly: Bool) {
        switch value {
        case .null:
            out.append("null")
        case .bool(let b):
            out.append(b ? "true" : "false")
        case .int(let i):
            out.append(String(i))
        case .double(let d):
            out.append(d.isFinite ? String(d) : "null")
        case .string(let s):
            writeString(s, to: &out, asciiOnly: asciiOnly)
        case .array(let items):
            if items.isEmpty {
                out.append("[]")
                return
            }
            out.append("[")
            let next = indent.map { $0 + 1 }
            for (i, item) in items.enumerated() {
                if i > 0 { out.append(indent == nil ? ", " : ",") }
                if let next { out.append("\n" + String(repeating: " ", count: next)) }
                write(item, to: &out, indent: next, asciiOnly: asciiOnly)
            }
            if let indent { out.append("\n" + String(repeating: " ", count: indent)) }
            out.append("]")
        case .object(let map):
            if map.isEmpty {
                out.append("{}")
                return
            }
            out.append("{")
            let next = indent.map { $0 + 1 }
            for (i, key) in map.keys.sorted().enumerated() {
                if i > 0 { out.append(indent == nil ? ", " : ",") }
                if let next { out.append("\n" + String(repeating: " ", count: next)) }
                writeString(key, to: &out, asciiOnly: asciiOnly)
                out.append(": ")
                write(map[key]!, to: &out, indent: next, asciiOnly: asciiOnly)
            }
            if let indent { out.append("\n" + String(repeating: " ", count: indent)) }
            out.append("}")
        }
    }

    private static func writeString(_ text: String, to out: inout String, asciiOnly: Bool) {
        out.append("\"")
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x22: out.append("\\\"")
            case 0x5C: out.append("\\\\")
            case 0x08: out.append("\\b")
            case 0x0C: out.append("\\f")
            case 0x0A: out.append("\\n")
            case 0x0D: out.append("\\r")
            case 0x09: out.append("\\t")
            case 0x00..<0x20:
                out.append(String(format: "\\u%04x", scalar.value))
            case 0x20..<0x7F:
                out.unicodeScalars.append(scalar)
            default:
                if asciiOnly {
                    if scalar.value <= 0xFFFF {
                        out.append(String(format: "\\u%04x", scalar.value))
                    } else {
                        let v = scalar.value - 0x10000
                        let hi = 0xD800 + (v >> 10), lo = 0xDC00 + (v & 0x3FF)
                        out.append(String(format: "\\u%04x\\u%04x", hi, lo))
                    }
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out.append("\"")
    }

    // MARK: - Parser

    private struct Parser {
        let bytes: [UInt8]
        var index = 0

        mutating func skipWhitespace() {
            while index < bytes.count {
                switch bytes[index] {
                case 0x20, 0x09, 0x0A, 0x0D: index += 1
                default: return
                }
            }
        }

        mutating func parseValue(depth: Int) throws(StrictJSONError) -> JSONValue {
            guard depth <= StrictJSON.maxDepth else { throw .invalid("nesting too deep") }
            skipWhitespace()
            guard index < bytes.count else { throw .invalid("unexpected end of input") }
            switch bytes[index] {
            case 0x7B: return try parseObject(depth: depth + 1)     // {
            case 0x5B: return try parseArray(depth: depth + 1)      // [
            case 0x22: return .string(try parseString())            // "
            case 0x74: try expect("true"); return .bool(true)
            case 0x66: try expect("false"); return .bool(false)
            case 0x6E: try expect("null"); return .null
            case 0x2D, 0x30...0x39: return try parseNumber()
            default: throw .invalid("unexpected byte 0x\(String(bytes[index], radix: 16)) at \(index)")
            }
        }

        private mutating func expect(_ word: StaticString) throws(StrictJSONError) {
            let expected = Array(word.description.utf8)
            guard index + expected.count <= bytes.count,
                  Array(bytes[index..<(index + expected.count)]) == expected else {
                throw .invalid("expected \(word) at \(index)")
            }
            index += expected.count
        }

        private mutating func parseObject(depth: Int) throws(StrictJSONError) -> JSONValue {
            index += 1 // {
            skipWhitespace()
            var map: [String: JSONValue] = [:]
            if index < bytes.count, bytes[index] == 0x7D {
                index += 1
                return .object(map)
            }
            while true {
                skipWhitespace()
                guard index < bytes.count, bytes[index] == 0x22 else {
                    throw .invalid("expected object key at \(index)")
                }
                let key = try parseString()
                if map[key] != nil { throw .duplicateKey(key) }
                skipWhitespace()
                guard index < bytes.count, bytes[index] == 0x3A else {
                    throw .invalid("expected ':' at \(index)")
                }
                index += 1
                map[key] = try parseValue(depth: depth)
                skipWhitespace()
                guard index < bytes.count else { throw .invalid("unterminated object") }
                if bytes[index] == 0x7D {
                    index += 1
                    return .object(map)
                }
                guard bytes[index] == 0x2C else { throw .invalid("expected ',' or '}' at \(index)") }
                index += 1
            }
        }

        private mutating func parseArray(depth: Int) throws(StrictJSONError) -> JSONValue {
            index += 1 // [
            skipWhitespace()
            var items: [JSONValue] = []
            if index < bytes.count, bytes[index] == 0x5D {
                index += 1
                return .array(items)
            }
            while true {
                items.append(try parseValue(depth: depth))
                skipWhitespace()
                guard index < bytes.count else { throw .invalid("unterminated array") }
                if bytes[index] == 0x5D {
                    index += 1
                    return .array(items)
                }
                guard bytes[index] == 0x2C else { throw .invalid("expected ',' or ']' at \(index)") }
                index += 1
            }
        }

        private mutating func parseString() throws(StrictJSONError) -> String {
            index += 1 // opening "
            var scalars = String.UnicodeScalarView()
            var rawStart = index
            func flushRaw(upTo end: Int) throws(StrictJSONError) {
                guard end > rawStart else { return }
                guard let piece = String(bytes: bytes[rawStart..<end], encoding: .utf8) else {
                    throw .invalid("invalid UTF-8 in string")
                }
                scalars.append(contentsOf: piece.unicodeScalars)
            }
            while index < bytes.count {
                let b = bytes[index]
                if b == 0x22 {
                    try flushRaw(upTo: index)
                    index += 1
                    return String(scalars)
                }
                if b < 0x20 { throw .invalid("unescaped control character in string") }
                if b == 0x5C {
                    try flushRaw(upTo: index)
                    index += 1
                    guard index < bytes.count else { throw .invalid("unterminated escape") }
                    let esc = bytes[index]
                    index += 1
                    switch esc {
                    case 0x22: scalars.append("\"")
                    case 0x5C: scalars.append("\\")
                    case 0x2F: scalars.append("/")
                    case 0x62: scalars.append("\u{08}")
                    case 0x66: scalars.append("\u{0C}")
                    case 0x6E: scalars.append("\n")
                    case 0x72: scalars.append("\r")
                    case 0x74: scalars.append("\t")
                    case 0x75:
                        let unit = try parseHex4()
                        if (0xD800...0xDBFF).contains(unit) {
                            guard index + 2 <= bytes.count, bytes[index] == 0x5C, bytes[index + 1] == 0x75 else {
                                throw .invalid("unpaired high surrogate")
                            }
                            index += 2
                            let low = try parseHex4()
                            guard (0xDC00...0xDFFF).contains(low) else {
                                throw .invalid("invalid low surrogate")
                            }
                            let combined = 0x10000 + ((UInt32(unit) - 0xD800) << 10) + (UInt32(low) - 0xDC00)
                            guard let scalar = UnicodeScalar(combined) else { throw .invalid("invalid scalar") }
                            scalars.append(scalar)
                        } else if (0xDC00...0xDFFF).contains(unit) {
                            throw .invalid("unexpected low surrogate")
                        } else if let scalar = UnicodeScalar(unit) {
                            scalars.append(scalar)
                        } else {
                            throw .invalid("invalid unicode escape")
                        }
                    default:
                        throw .invalid("unknown escape at \(index - 1)")
                    }
                    rawStart = index
                } else {
                    index += 1
                }
            }
            throw .invalid("unterminated string")
        }

        private mutating func parseHex4() throws(StrictJSONError) -> UInt16 {
            guard index + 4 <= bytes.count else { throw .invalid("short \\u escape") }
            var value: UInt16 = 0
            for _ in 0..<4 {
                let b = bytes[index]
                index += 1
                let digit: UInt16
                switch b {
                case 0x30...0x39: digit = UInt16(b - 0x30)
                case 0x41...0x46: digit = UInt16(b - 0x41 + 10)
                case 0x61...0x66: digit = UInt16(b - 0x61 + 10)
                default: throw .invalid("bad hex digit in \\u escape")
                }
                value = (value << 4) | digit
            }
            return value
        }

        private mutating func parseNumber() throws(StrictJSONError) -> JSONValue {
            let start = index
            if bytes[index] == 0x2D { index += 1 }
            guard index < bytes.count else { throw .invalid("bare minus") }
            if bytes[index] == 0x30 {
                index += 1
            } else if (0x31...0x39).contains(bytes[index]) {
                while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
            } else {
                throw .invalid("bad number at \(start)")
            }
            var isFloat = false
            if index < bytes.count, bytes[index] == 0x2E {
                isFloat = true
                index += 1
                let fracStart = index
                while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
                guard index > fracStart else { throw .invalid("missing fraction digits") }
            }
            if index < bytes.count, bytes[index] == 0x65 || bytes[index] == 0x45 {
                isFloat = true
                index += 1
                if index < bytes.count, bytes[index] == 0x2B || bytes[index] == 0x2D { index += 1 }
                let expStart = index
                while index < bytes.count, (0x30...0x39).contains(bytes[index]) { index += 1 }
                guard index > expStart else { throw .invalid("missing exponent digits") }
            }
            let text = String(decoding: bytes[start..<index], as: UTF8.self)
            if !isFloat, let i = Int64(text) {
                return .int(i)
            }
            guard let d = Double(text), d.isFinite else {
                throw .invalid("number out of range: \(text)")
            }
            return .double(d)
        }
    }
}
