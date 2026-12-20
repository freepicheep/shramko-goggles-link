// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import CWindowsScreens

/// One of this PC's screens.
public struct ScreenInfo: Equatable, Sendable, Identifiable {
    public let id: ScreenID
    /// As in Windows' display settings.
    public let number: Int
    public let width, height: Int
    public let isMain: Bool

    public init(id: ScreenID, number: Int, width: Int, height: Int, isMain: Bool) {
        (self.id, self.number, self.width, self.height, self.isMain) = (id, number, width, height, isMain)
    }

    public var name: String { "Screen \(number), \(width) × \(height)" + (isMain ? ", main" : "") }

    public static func all() -> [ScreenInfo] {
        var found = [sgl_screen](repeating: sgl_screen(), count: 16)
        let count = Int(sgl_screens(&found, Int32(found.count)))
        return found.prefix(count).map {
            ScreenInfo(id: ScreenID(adapter: Int($0.adapter), output: Int($0.output)), number: Int($0.number),
                       width: Int($0.width), height: Int($0.height), isMain: $0.is_main)
        }
    }
}

/// One visible top-level window on Windows.
public struct WindowInfo: Equatable, Sendable, Identifiable {
    public let id: UInt64
    public let title: String
    public let width: Int
    public let height: Int

    public init(id: UInt64, title: String, width: Int, height: Int) {
        self.id = id
        self.title = title
        self.width = width
        self.height = height
    }

    public var label: String { "\(title) (\(width) × \(height))" }

    public static func all() -> [WindowInfo] {
        var found = [sgl_window](repeating: sgl_window(), count: 64)
        let count = Int(sgl_windows(&found, Int32(found.count)))
        return found.prefix(count).compactMap { item in
            let title = withUnsafeBytes(of: item.title) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
            guard !title.isEmpty else { return nil }
            return WindowInfo(id: item.hwnd, title: title, width: Int(item.width), height: Int(item.height))
        }
    }
}
