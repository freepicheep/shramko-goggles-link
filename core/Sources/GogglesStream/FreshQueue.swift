// Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// Pictures between the encoder and the sender. Late ones are dropped, so the goggles show now, not a while ago.
///
/// Every picture but a key picture builds on the one before it. So after a drop nothing goes out until the next
/// key picture, and the encoder is asked for one: at once, again if that one came too late itself, and then
/// once a second. The same rules as FreshQueue in eyepiece_pc.py with the Windows capture helper; the tests
/// compare the two. Pure: the caller brings the time and the lock.
struct FreshQueue<Picture: Sendable>: Sendable {
    private struct Entry: Sendable {
        let picture: Picture
        let isKey: Bool
        let time: Double
    }

    /// Waiting for a key picture.
    private struct Wait {
        var since: Double
        var pictures = 0
        var askedAt: Double
        var askedAgain = false
        /// Started by a pause: what it drops was held back, not late.
        let isPause: Bool
    }

    private static var latePeriods: Double { 2 }
    private static var askAgainEvery: Double { 1 }

    private var period: Double
    private let picturesPerKey: Int
    private let longestWait: Double
    private var entries: [Entry] = []
    private var wait: Wait?
    private(set) var lastPut: Double
    /// Dropped because they were late, and the ones behind them up to the next key picture.
    private(set) var dropped = 0
    /// Held back by a pause.
    private(set) var held = 0
    /// How often a key picture was asked for; the caller passes each request on to the encoder.
    private(set) var keyRequests = 0

    var isEmpty: Bool { entries.isEmpty }

    init(fps: Int, keyframeSeconds: Double, now: Double) {
        period = 1 / Double(fps)
        picturesPerKey = max(1, Int((Double(fps) * max(keyframeSeconds, 1)).rounded()))
        longestWait = 2 * max(keyframeSeconds, 1)
        lastPut = now
    }

    /// Another distance between pictures, which decides what is late.
    mutating func expect(fps: Int) { period = 1 / Double(fps) }

    mutating func put(_ picture: Picture, isKey: Bool, at time: Double) {
        lastPut = time
        wait?.pictures += 1
        entries.append(Entry(picture: picture, isKey: isKey, time: time))
    }

    /// The picture to send now, if there is one.
    mutating func pick(at now: Double) -> (picture: Picture, isKey: Bool)? {
        if let asked = wait?.askedAt, now - asked >= Self.askAgainEvery { ask(at: now) }
        while !entries.isEmpty {
            let newest = entries[entries.count - 1].time
            let entry = entries.removeFirst(), newer = entries.count
            // Pictures are at least one period apart, so each newer one makes this one a period older.
            let age = max(now - entry.time, now - newest + Double(newer) * period)
            // With nothing newer behind it a late picture is still the freshest there is.
            let isLate = age > Self.latePeriods * period + 1e-9 && newer > 0
            guard isLate || (wait != nil && !entry.isKey) else {
                if entry.isKey { wait = nil }
                return (entry.picture, entry.isKey)
            }
            if wait?.isPause == true { held += 1 } else { dropped += 1 }
            if wait == nil {
                wait = Wait(since: now, askedAt: now, isPause: false)
                keyRequests += 1
            } else if entry.isKey, wait?.askedAgain == false {
                // At once only one time: a sender that stays behind must not get a key picture for each it throws away.
                wait?.askedAgain = true
                ask(at: now)
            }
        }
        return nil
    }

    private mutating func ask(at now: Double) {
        wait?.askedAt = now
        keyRequests += 1
    }

    /// Holds everything back up to the next key picture. Called on every tick of a pause.
    mutating func hold(at now: Double) { wait = Wait(since: now, askedAt: now, isPause: true) }

    /// A pause ended and the caller has asked the encoder itself.
    mutating func askedByCaller(at now: Double) { wait?.askedAt = now }

    /// The wait is a real stall, not just a slow capture: long, and either full of pictures without a key
    /// picture among them, or silent.
    func needsRestart(at now: Double) -> Bool {
        guard let wait, now - wait.since > longestWait else { return false }
        let silentSince = wait.pictures > 0 ? lastPut : wait.since
        return wait.pictures > 2 * picturesPerKey || now - silentSince > longestWait
    }
}
