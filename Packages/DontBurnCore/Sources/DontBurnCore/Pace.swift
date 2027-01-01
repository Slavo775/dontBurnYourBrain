import Foundation

/// Lets something happen at most once in a while, such as a save that a burst
/// of events asks for again and again. Pure: the time is passed in.
public struct Pace: Equatable, Sendable {
    /// The least time between two times, in seconds.
    public let interval: TimeInterval
    /// The last time it happened, or `nil` when it never did.
    private var last: Date?

    /// A pace that lets the first one through at once, and the next ones no
    /// sooner than `interval` seconds after the one before.
    public init(atMostEvery interval: TimeInterval) {
        self.interval = interval
    }

    /// How long the next one still has to wait at `now`, in seconds, or 0
    /// when it may happen. A clock that was set back never holds it up.
    public func wait(at now: Date) -> TimeInterval {
        guard let last, now >= last else { return 0 }
        return max(0, interval - now.timeIntervalSince(last))
    }

    /// Whether it may happen at `now`. When it may, that counts as the last time.
    public mutating func take(at now: Date) -> Bool {
        guard wait(at: now) == 0 else { return false }
        last = now
        return true
    }
}
