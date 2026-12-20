import CoreGraphics
import Foundation

/// Where a window is right now, from the system's window list. Needs no permission: titles are not read.
public enum WindowPresence: Equatable, Sendable {
    /// Visible on a screen.
    case onScreen
    /// Open, but minimised, hidden or on a Space that is not shown.
    case away
    /// The list does not have it any more.
    case closed

    /// - Parameter entry: the window's entry in the list, or nil when the list does not have it.
    public init(entry: [String: Any]?) {
        guard let entry else {
            self = .closed
            return
        }
        self = entry[kCGWindowIsOnscreen as String] as? Bool == true ? .onScreen : .away
    }

    /// An ordinary window (layer 0), not a menu or a system panel. Window ids start again with every
    /// login, so a stored one may by now belong to something else.
    public static func isOrdinary(_ entry: [String: Any]) -> Bool {
        entry[kCGWindowLayer as String] as? Int == 0
    }

    /// The window's entry in the list; `unknown` when the system gives no list.
    public static func entry(of id: UInt32) -> Lookup {
        if let found = list(.optionIncludingWindow, id)?.first(where: { number($0) == id }) {
            return .found(found)
        }
        guard let all = list(.optionAll, kCGNullWindowID), !all.isEmpty else { return .unknown }
        return all.first { number($0) == id }.map(Lookup.found) ?? .missing
    }

    public enum Lookup {
        case found([String: Any]), missing, unknown
    }

    /// A window the system says nothing about counts as visible: no hint and no end of a stream on a guess.
    public static func now(_ id: UInt32) -> WindowPresence {
        switch entry(of: id) {
        case .found(let entry): return WindowPresence(entry: entry)
        case .missing: return .closed
        case .unknown: return .onScreen
        }
    }

    private static func list(_ option: CGWindowListOption, _ id: UInt32) -> [[String: Any]]? {
        CGWindowListCopyWindowInfo([option], id) as? [[String: Any]]
    }

    private static func number(_ entry: [String: Any]) -> UInt32? {
        entry[kCGWindowNumber as String] as? UInt32
    }
}

/// Which picture the goggles get when the capture has no new one.
public enum PictureHold: Equatable, Sendable {
    /// The last one again: nothing changed on the screen.
    case last
    /// Black: the window is minimised or hidden, and an old picture would pass for a live one.
    case black
    /// Nothing yet.
    case nothing

    /// A window that is away may still draw (full screen on another Space); after this long without a
    /// new picture it does not.
    public static let patience = 1.0

    public static func next(isWindowAway: Bool, secondsWithoutNew: Double, hasPicture: Bool) -> PictureHold {
        if isWindowAway, secondsWithoutNew > patience {
            return .black
        }
        return hasPicture ? .last : .nothing
    }
}

/// Enforces a minimum interval (`1 / fps`) between consecutive frames handed to the encoder.
///
/// The Goggles 3 OLED VOP scans out at a fixed 100.00 Hz with a small buffer pool; feeding even
/// 101–104 fps (from a 120 Hz ProMotion display or an uncoordinated repeat timer) fills that pool,
/// triggers `dispout: push_frame vop#0: -1001`, and causes `decode queue overflow` freezes.
public struct FramePacer: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        /// Send the latest captured picture now, and arm the pace timer for `nextDelay` seconds.
        case sendLatest(nextDelay: Double)
        /// Send a blank black picture now, and arm the pace timer for `nextDelay` seconds.
        case sendBlack(nextDelay: Double)
        /// Do not send now; arm the pace timer for `nextDelay` seconds.
        case wait(nextDelay: Double)
    }

    public let period: Double
    public private(set) var lastSentAt: Double?
    public private(set) var hasFresh = false

    public init(fps: Int) {
        self.period = 1.0 / Double(max(fps, 1))
    }

    /// A fresh picture just arrived from ScreenCaptureKit at `now` (monotonic seconds).
    public mutating func arrived(at now: Double) -> Action {
        hasFresh = true
        if let last = lastSentAt {
            let remaining = (last + period) - now
            if remaining > 0 {
                return .wait(nextDelay: remaining)
            }
        }
        lastSentAt = now
        hasFresh = false
        return .sendLatest(nextDelay: period)
    }

    /// The pace timer fired at `now` (monotonic seconds).
    public mutating func tick(at now: Double, isWindowAway: Bool, secondsWithoutNew: Double,
                              hasPicture: Bool) -> Action {
        if let last = lastSentAt {
            let remaining = (last + period) - now
            if remaining > 0 {
                return .wait(nextDelay: remaining)
            }
        }
        if hasFresh, hasPicture {
            lastSentAt = now
            hasFresh = false
            return .sendLatest(nextDelay: period)
        }
        switch PictureHold.next(isWindowAway: isWindowAway, secondsWithoutNew: secondsWithoutNew,
                                hasPicture: hasPicture) {
        case .last:
            lastSentAt = now
            return .sendLatest(nextDelay: period)
        case .black:
            lastSentAt = now
            return .sendBlack(nextDelay: period)
        case .nothing:
            return .wait(nextDelay: period)
        }
    }
}
