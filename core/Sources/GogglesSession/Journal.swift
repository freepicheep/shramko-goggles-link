// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation
import GogglesProtocol
#if os(Windows)
import ucrt
#endif

/// The log of the runs on this computer, each line with the local time in front. One older file is kept next to it.
public final class Journal: Sendable {
    /// The C library's file: it adds at the end also when a second program writes to the same file.
    private struct File: @unchecked Sendable { var stream: UnsafeMutablePointer<FILE>? }

    private static let largest = 2 << 20

    private let file: Locked<File>

    public init(_ place: URL) {
        let files = FileManager.default
        try? files.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = (try? files.attributesOfItem(atPath: place.path))?[.size] as? Int, size > Self.largest {
            let older = place.deletingPathExtension().appendingPathExtension("1.log")
            try? files.removeItem(at: older)
            try? files.moveItem(at: place, to: older)
        }
        // Not for the programs started from here: adb's server outlives them.
        #if os(Windows)
        let stream = place.withUnsafeFileSystemRepresentation { path in
            path.flatMap { String(cString: $0).withCString(encodedAs: UTF16.self) { _wfopen($0, [0x61, 0x62, 0x4E, 0]) } }   // "abN"
        }
        #else
        let stream = fopen(place.path, "ae")
        #endif
        file = Locked(File(stream: stream))
    }

    deinit { file.with { if let stream = $0.stream { fclose(stream) } } }

    public func write(_ line: some Collection<UInt8>) {
        let bytes = [UInt8](Self.stamp(Date()).utf8) + [UInt8](line) + [UInt8(ascii: "\n")]
        file.with { file in
            guard let stream = file.stream else { return }
            if fwrite(bytes, 1, bytes.count, stream) != bytes.count || fflush(stream) != 0 {
                fclose(stream)          // disk full: the run goes on without it
                file.stream = nil
            }
        }
    }

    public static func stamp(_ date: Date) -> String {
        let milliseconds = Int((date.timeIntervalSince1970 * 1000).rounded(.down))
        let whole = Date(timeIntervalSince1970: Double(milliseconds / 1000))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: whole)
        func digits(_ number: Int?, _ count: Int) -> String {
            let text = String(number ?? 0)
            return String(repeating: "0", count: max(count - text.count, 0)) + text
        }
        return "\(digits(parts.year, 4))-\(digits(parts.month, 2))-\(digits(parts.day, 2)) \(digits(parts.hour, 2)):"
            + "\(digits(parts.minute, 2)):\(digits(parts.second, 2)).\(digits(milliseconds % 1000, 3)) "
    }
}
