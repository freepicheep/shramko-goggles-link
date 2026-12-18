// Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// Watches whether the goggles really show what they are sent (#76). They confirm every picture they show.
struct PictureGuard {
    enum Verdict: Equatable {
        /// Enough pictures were shown: the stream works.
        case confirmed
        /// It worked, and then nothing new was shown for 5 s while pictures kept going out.
        case stopped
        /// Nothing was shown from the start.
        case blind
    }

    struct Limits {
        var confirmedAfter = 30
        var stall = 5.0
        /// A picture gets this long to be confirmed before it counts as not shown.
        var answer = 1.0
        var blind = 10.0
    }

    private let start: Double, fps: Int, limits: Limits
    private(set) var isConfirmed = false
    private var shownBefore = 0, sentBefore = 0
    /// When pictures went out that are not confirmed yet: the first one, and those of the last 5 s.
    private var firstUnshown: Double?
    private var unshown: [Double] = []

    init(start: Double, fps: Int, limits: Limits) { (self.start, self.fps, self.limits) = (start, fps, limits) }

    mutating func check(sent: Int, shown: Int, isPaused: Bool, at now: Double) -> Verdict? {
        if !isConfirmed, shown >= limits.confirmedAfter {
            isConfirmed = true
            (shownBefore, sentBefore) = (shown, sent)
            return .confirmed
        }
        if isPaused || !isConfirmed || shown > shownBefore {
            (shownBefore, sentBefore, firstUnshown) = (shown, sent, nil)
            unshown.removeAll(keepingCapacity: true)
        } else if sent > sentBefore {
            sentBefore = sent
            let first = firstUnshown ?? now
            firstUnshown = first
            unshown.append(now)
            unshown.removeAll { $0 < now - limits.stall }
            // A picture sent just now cannot be confirmed yet, and one from before a break says nothing about now.
            if now - first >= limits.stall, unshown[0] <= now - limits.answer { return .stopped }
        }
        return !isConfirmed && !isPaused && now - start > limits.blind && sent > fps * 3 ? .blind : nil
    }
}

/// When to ask for a key picture because of what the goggles say: at most once a second.
struct KeyRequests {
    private static let gap = 1.0, silence = 0.3
    /// Lines of the receiver's log after which it needs one and does not ask itself.
    private static let needLines = ["waiting for next keyframe", "hwdec: decoder error event"]

    private var last: Double?
    private var sentAt: Double?
    /// When pictures began to go out again after a break.
    private var runStart = 0.0

    static func isNeeded(after line: String) -> Bool { needLines.contains(where: line.contains) }

    mutating func ask(at now: Double) -> Bool {
        if let last, now - last < Self.gap { return false }
        last = now
        return true
    }

    /// A picture went out; true when the goggles have shown none for a while though they got some all the time.
    mutating func pictureSent(lastShown: Double?, at now: Double) -> Bool {
        if sentAt.map({ now - $0 > Self.silence }) ?? true { runStart = now }
        sentAt = now
        guard let lastShown, now - max(lastShown, runStart) > Self.silence else { return false }
        return ask(at: now)
    }
}
