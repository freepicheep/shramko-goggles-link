// The two reasons to show a dark still picture instead of the stream.
// Ported from eyepiece-pc/health.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// The goggles are too hot or their battery is low.
struct HealthPause {
    enum State: String { case ok, warn, stop, unknown }

    /// Has to stay well this long before the picture comes back.
    static let resumeAfter = 60.0

    static let cannotTell = "No heat or battery pause: the goggles do not report their temperature or battery "
        + "level on this firmware. Take breaks and stop if they feel hot."

    private(set) var state = State.ok
    private(set) var isPaused = false
    private var wellSince: Double?
    private var hasWarned = false
    private var saidCannotTell = false

    /// Takes one reading. Returns what to log.
    mutating func take(_ new: State, why: String, at now: Double) -> String? {
        state = new
        defer { hasWarned = new == .warn }
        switch new {
        case .stop:
            wellSince = nil
            guard !isPaused else { return nil }
            isPaused = true
            return "Pausing the picture: goggles report \(why.isEmpty ? "stop" : why)"
        case .ok:
            guard isPaused else { return nil }
            let since = wellSince ?? now
            wellSince = since
            guard now - since >= Self.resumeAfter else { return nil }
            (isPaused, wellSince) = (false, nil)
            return "Goggles health is back to normal, resuming the picture."
        case .warn:
            wellSince = nil
            return hasWarned ? nil : "Goggles health warning: \(why)"
        case .unknown:
            wellSince = nil
            guard !saidCannotTell else { return nil }
            saidCannotTell = true
            return "\(Self.cannotTell) (\(why.isEmpty ? "no reason given" : why))"
        }
    }
}

/// The picture has not changed for minutes: dimmed, to protect the goggles' OLED panels. It looks at the picture
/// itself, not at mouse and keyboard: a pilot with a radio and a still head is not idle.
struct IdleDim {
    static let thumbnailWidth = 64, thumbnailHeight = 36
    /// One cell this much different and the picture has changed. Encoder noise is 2-3, the mouse pointer 17-26.
    private static let changeLevel = 10
    /// Without a thumbnail for this long it never dims.
    private static let freshSeconds = 5.0

    private let limit: Double
    private(set) var isPaused = false
    /// The last picture that counted as a change. Not the previous one, so a slow fade still adds up.
    private var anchor: [UInt8]?
    private var changedAt: Double?
    private var seenAt: Double?

    init(minutes: Double) { limit = minutes * 60 }

    mutating func see(_ thumbnail: [UInt8], at now: Double) {
        seenAt = now
        if let anchor, anchor.count == thumbnail.count,
           !zip(thumbnail, anchor).contains(where: { abs(Int($0) - Int($1)) >= Self.changeLevel }) { return }
        (anchor, changedAt) = (thumbnail, now)
    }

    /// Returns what to log when the state changed.
    mutating func update(at now: Double) -> String? {
        let was = isPaused
        isPaused = if limit > 0, let seenAt, now - seenAt <= Self.freshSeconds, let changedAt { now - changedAt >= limit }
            else { false }
        guard isPaused != was else { return nil }
        guard isPaused else { return "The picture changed, resuming it." }
        let time = limit >= 60 ? "\(Int((limit / 60).rounded(.toNearestOrEven))) min"
            : "\(Int(limit.rounded(.toNearestOrEven))) s"
        return "The picture has not changed for \(time), dimming it (protects the goggles' screens)."
    }
}
