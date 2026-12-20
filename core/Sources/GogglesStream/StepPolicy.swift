// Part of Shramko Goggles Link (AGPL-3.0-or-later).
import Foundation

/// Takes frames, then bitrate, off a computer that cannot keep up, and gives them back when it can again.
/// Ported from StepPolicy in eyepiece-pc/autotune.py, for a screen capture with Apple's encoder and for the Windows
/// capture helper.
struct StepPolicy {
    struct Step: Equatable {
        let fps: Int
        let megabits: Double
        let reason: String
    }

    /// One 3 s window of the stream.
    struct Window {
        let sendFPS: Double
        let lateDropped: Int
        let isPaused: Bool
        /// `PictureSource.keptUp`.
        var keptUp: Bool?
    }

    private enum Rule {
        static let windowSeconds = 3.0
        static let lowFPS = 50
        /// A window is low under this part of the wanted rate; with late pictures in it, under the second one.
        static let lowShare = 0.80, lowShareWhenLate = 0.95
        static let lowWindows = 2
        static let megabitShare = 0.75
        static let warmUp = 15.0, gap = 30.0, stable = 60.0
        /// A step up that fails within `holds` is tried again after `retry`, and not a third time.
        static let holds = 60.0, retry = 300.0, tries = 2
        static let bigPictureShare = 0.9, bigPictureFloor = 0.5
    }

    private let levels: [(fps: Int, megabits: Double)]
    private var level = 0
    private var bigPictureFactor = 1.0
    private var lastChange: Double?
    private var lowRates: [Double] = []
    private var lowBar = 0.0, lowHadLate = false, lowWasBusy = false
    private var stableSince: Double?
    private var pictureConfirmed = false
    private var holdUntil = 0.0
    private var lateSeen = 0
    private var lastUp: (time: Double, from: Int)?
    private var failedUps: [Int: Int] = [:], retryAt: [Int: Double] = [:]

    init(fps: Int, megabits: Double) {
        var levels = [(fps, megabits)]
        if fps > Rule.lowFPS { levels.append((Rule.lowFPS, megabits)) }
        levels.append((min(fps, Rule.lowFPS), megabits * Rule.megabitShare))
        self.levels = levels
    }

    private var numbers: (fps: Int, megabits: Double) {
        (levels[level].fps, levels[level].megabits * bigPictureFactor)
    }

    /// A new session: nothing is judged until its picture is confirmed, nor in its first seconds.
    mutating func sessionStarted(at now: Double) {
        pictureConfirmed = false
        hold(until: now + Rule.warmUp)
    }

    mutating func pictureConfirmed(at now: Double) {
        guard !pictureConfirmed else { return }
        pictureConfirmed = true
        hold(until: now)
    }

    private mutating func hold(until time: Double) {
        holdUntil = max(holdUntil, time)
        (lowRates, stableSince) = ([], nil)
    }

    /// A picture over the goggles' size limit: less bitrate, down to half.
    mutating func pictureWasTooBig(at now: Double) -> Step? {
        guard bigPictureFactor > Rule.bigPictureFloor else { return nil }
        bigPictureFactor = max(bigPictureFactor * Rule.bigPictureShare, Rule.bigPictureFloor)
        changed(at: now)
        let rate = decimal(numbers.megabits, 1)
        return step(bigPictureFactor <= Rule.bigPictureFloor
            ? "picture over the 1 MiB cap, bitrate -> \(rate) Mbit/s: the floor (x0.5), no further bitrate step for big pictures"
            : "picture over the 1 MiB cap, bitrate -10 %")
    }

    /// Judges one window. Nil when the numbers stay.
    mutating func judge(_ window: Window, at now: Double) -> Step? {
        observe(window, at: now)
        guard lastChange.map({ now - $0 >= Rule.gap }) ?? true else { return nil }
        return stepDown(at: now) ?? stepUp(at: now)
    }

    private mutating func observe(_ window: Window, at now: Double) {
        let hasLate = window.lateDropped > (window.lateDropped >= lateSeen ? lateSeen : 0)
        lateSeen = window.lateDropped
        guard !window.isPaused, pictureConfirmed, now - Rule.windowSeconds >= holdUntil else {
            (lowRates, stableSince) = ([], nil)
            return
        }
        let fps = Double(numbers.fps), isAtBottomRate = numbers.fps <= Rule.lowFPS
        let bar = switch window.keptUp {
        case true?: 0.0
        case false?: Rule.lowShareWhenLate * fps
        case nil: hasLate ? Rule.lowShareWhenLate * fps : isAtBottomRate ? 0 : Rule.lowShare * fps
        }
        let isLow = window.sendFPS < bar
        if isLow {
            (lowBar, lowHadLate, lowWasBusy) = (bar, hasLate, window.keptUp == false)
            lowRates.append(window.sendFPS)
        } else {
            lowRates = []
        }
        if isLow || (window.keptUp == nil && isAtBottomRate && window.sendFPS < Rule.lowShareWhenLate * fps) {
            stableSince = nil
        } else if stableSince == nil {
            stableSince = now
        }
    }

    private mutating func stepDown(at now: Double) -> Step? {
        guard level < levels.count - 1, lowRates.count >= Rule.lowWindows else { return nil }
        let rates = lowRates.suffix(Rule.lowWindows), old = numbers, left = level
        let why = "low send fps \(decimal(rates.reduce(0, +) / Double(rates.count), 1))/\(decimal(lowBar, 0))"
            + (lowHadLate ? " with late pictures" : "") + " over \(Rule.lowWindows) windows of \(decimal(Rule.windowSeconds, 0)) s"
            + (lowWasBusy ? ", the capture helper busy (>= 85 % of the time)" : "")
        level += 1
        var fails = 0
        if let up = lastUp {
            if now - up.time > Rule.holds {
                failedUps[up.from - 1] = nil                // that one held: a later failure counts from the start
            } else if up.from == level {
                fails = failedUps[left, default: 0] + 1
                failedUps[left] = fails
                retryAt[left] = now + Rule.retry
            }
        }
        lastUp = nil
        changed(at: now)
        let new = numbers, changesRate = new.fps != old.fps
        var what = changesRate ? "fps \(old.fps) to \(new.fps)" : "bitrate x\(decimal(Rule.megabitShare, 2))"
        if fails > 0 {
            let was = changesRate ? "\(old.fps) fps" : "\(decimal(old.megabits, 1)) Mbit/s"
            let stays = changesRate ? "\(new.fps) fps" : "\(decimal(new.megabits, 1)) Mbit/s"
            what += fails < Rule.tries ? "; \(was) did not hold; next try in \(decimal(Rule.retry / 60, 0)) min"
                : "; \(was) did not hold twice, staying at \(stays) for this connection"
        }
        return step("\(why); \(what)")
    }

    private mutating func stepUp(at now: Double) -> Step? {
        guard level > 0, let stableSince, now - stableSince >= Rule.stable else { return nil }
        let fails = failedUps[level - 1, default: 0]
        guard fails == 0 || (fails < Rule.tries && now >= retryAt[level - 1, default: 0]) else { return nil }
        lastUp = (now, level)
        level -= 1
        changed(at: now)
        return step("\(decimal(Rule.stable, 0)) s stable")
    }

    private mutating func changed(at now: Double) {
        lastChange = now
        (lowRates, stableSince) = ([], nil)
    }

    private func step(_ reason: String) -> Step { Step(fps: numbers.fps, megabits: numbers.megabits, reason: reason) }
}

func decimal(_ value: Double, _ places: Int) -> String { String(format: "%.\(places)f", value) }
