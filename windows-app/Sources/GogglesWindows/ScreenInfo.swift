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
