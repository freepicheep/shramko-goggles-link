// Part of Shramko Goggles Link (AGPL-3.0-or-later).

/// Time as a session sees it. Every wait goes through it, so a Stop ends any of them and tests need
/// no real time.
public protocol SessionClock: Sendable {
    /// Seconds on a clock that only goes forward.
    var now: Double { get }
    /// Throws `Interrupted` when the session was asked to stop, before or during the wait.
    func sleep(_ seconds: Double) throws(Interrupted)
}

/// The user (or the end of the app) asked the session to stop. Never an error to report, and never to
/// be swallowed: whoever catches errors to go on must let this one through.
public struct Interrupted: Error, Equatable, Sendable {
    public init() {}
}
