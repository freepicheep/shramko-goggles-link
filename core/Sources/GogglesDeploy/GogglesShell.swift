// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol

/// The goggles' root shell over adb. A command never fails as such: no answer, a timeout and adb's own
/// error words all come back as text, and the caller decides what doubt means. The only thing thrown is
/// the user's Stop, so no error handler can mistake it for a failure and go on.
public protocol GogglesShell: Sendable {
    func run(_ command: String, timeout: Double) throws(Interrupted) -> String
    func readBytes(_ command: String, timeout: Double) throws(Interrupted) -> [UInt8]
    func push(_ file: URL, to remote: String) throws(TransferError)
    func forward(port: UInt16) throws(TransferError)
}

extension GogglesShell {
    func run(_ command: String) throws(Interrupted) -> String { try run(command, timeout: 60) }
}

public enum TransferError: Error, Equatable, Sendable {
    case interrupted
    case failed(String)
}

/// Why an installation, a stop or a removal ended early. `message` is for the user.
public struct SetupFailure: Error, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A check said no before this step wrote anything.
        case refused
        /// The one SELinux write did not read back: nothing more may be written, by nobody.
        case stoppedForSafety
        /// The goggles refused the first file of all. `message` is a short form of what they say about themselves.
        case firstFileRefused
        /// Analog FPV (tinkerglass) is, or may be, on these goggles.
        case tinkerglass
        case failed
    }

    public let kind: Kind
    public let message: String

    public init(_ kind: Kind, _ message: String) {
        self.kind = kind
        self.message = message
    }
}

// MARK: - Reading answers

extension String {
    /// Lines without their ends; none for an empty string. (What Python's splitlines gives.)
    var lines: [String] {
        var parts = split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var words: [String] { split(whereSeparator: \.isWhitespace).map(String.init) }

    /// The text behind `key=` when the line starts with it.
    func value(of key: String) -> String? {
        hasPrefix(key + "=") ? String(dropFirst(key.count + 1)) : nil
    }
}

/// adb's own words for a device it lost. A shell's "not found" for a missing program is not one of
/// them: that is the goggles answering.
enum AdbLost {
    private static let starts = ["error: closed", "error: device offline", "error: no device with transport id",
                                 "error: no devices/emulators found"]

    /// The first line that says adb lost the goggles, or nil.
    static func line(in answer: String) -> String? {
        answer.lines.first { line in
            if line.hasPrefix("adb timed out after ") { return true }
            let rest = line.hasPrefix("adb: ") ? String(line.dropFirst(5)) : line
            return starts.contains(where: rest.hasPrefix) || rest.firstMatch(of: /^error: device '[^']*' not found/) != nil
        }?.trimmed
    }

    static func isNoAnswer(_ answer: String) -> Bool { answer.trimmed.isEmpty || line(in: answer) != nil }
}

func hex(_ value: UInt64?, digits: Int = 0) -> String {
    guard let value else { return "unreadable" }
    let text = String(value, radix: 16, uppercase: true)
    return "0x" + String(repeating: "0", count: max(0, digits - text.count)) + text
}
