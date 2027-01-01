import Foundation

/// Lets at most so many messages through in a second and counts the ones it
/// drops, so a flood from another program costs the app no more than a busy
/// second. Pure: the time is passed in.
///
/// The seconds follow each other from the first message on, so a burst over
/// the end of one can bring up to twice as many.
public struct RateLimit: Equatable, Sendable {
    /// How many pass in one second, at least one.
    public let mostPerSecond: Int
    /// When the second that runs began, or `nil` before the first message.
    private var began: Date?
    /// How many passed since then.
    private var passed = 0
    /// How many were dropped since ``takeDropped()`` last told.
    public private(set) var dropped = 0

    /// A limit of `mostPerSecond` messages in a second.
    public init(mostPerSecond: Int) {
        self.mostPerSecond = max(1, mostPerSecond)
    }

    /// Whether the message that came at `now` passes. One that does not is
    /// dropped and counted. A clock that was set back begins a new second.
    public mutating func take(at now: Date) -> Bool {
        guard let began, now >= began, now.timeIntervalSince(began) < 1 else {
            began = now
            passed = 1
            return true
        }
        guard passed < mostPerSecond else {
            dropped += 1
            return false
        }
        passed += 1
        return true
    }

    /// How many were dropped since this was last asked, for the log.
    public mutating func takeDropped() -> Int {
        defer { dropped = 0 }
        return dropped
    }
}
