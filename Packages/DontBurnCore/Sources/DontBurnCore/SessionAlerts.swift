import Foundation

/// What the app alerts about between two looks at the sessions: those that
/// started waiting for the user, and those whose turn finished.
///
/// Pure: both looks' sessions and times are passed in. An alert comes on a
/// change of state, never on an event, so the `PermissionRequest` and the
/// `permission_prompt` of one prompt alert once, and an `idle_prompt` after a
/// finished turn alerts no second time. A finish counts only once
/// ``AgentSession/finishDelay`` has passed with the session still finished,
/// so a turn that starts again within it alerts nothing. It depends on
/// nothing but the sessions, so a running block and a project whose time is
/// not tracked change nothing.
public struct SessionChange: Equatable, Sendable {
    /// The sessions that wait at the later look and did not at the earlier
    /// one, oldest first. A session the earlier look did not have counts.
    public let startedWaiting: [AgentSession.ID]
    /// The sessions that are finished at the later look and were working or
    /// waiting at the earlier one, oldest first. A session the earlier look
    /// did not have does not count.
    public let finished: [AgentSession.ID]
    /// The sessions that waited at the earlier look and no longer do at the
    /// later one, or are not there any more, oldest first.
    public let stoppedWaiting: [AgentSession.ID]
    /// When to look again with no event, so a stopped turn is seen to finish:
    /// the earliest ``AgentSession/nextStateChange(after:)`` of the later
    /// look's sessions, or `nil` when none is coming.
    public let nextLook: Date?

    /// The change from `old`, the sessions looked at at `then`, to `new`, the
    /// sessions looked at at `now`.
    public init(from old: [AgentSession], at then: Date, to new: [AgentSession], at now: Date) {
        let before = Dictionary(old.map { ($0.id, $0.state(at: then)) }) { first, _ in first }
        let after = new.map { (id: $0.id, state: $0.state(at: now)) }
        startedWaiting = after.filter { $0.state == .waitingForYou && before[$0.id] != .waitingForYou }.map(\.id)
        finished = after.filter { session in
            session.state == .finished && (before[session.id] == .working || before[session.id] == .waitingForYou)
        }.map(\.id)
        let waiting = Set(after.filter { $0.state == .waitingForYou }.map(\.id))
        stoppedWaiting = old.map(\.id).filter { before[$0] == .waitingForYou && !waiting.contains($0) }
        nextLook = new.compactMap { $0.nextStateChange(after: now) }.min()
    }
}

public extension AgentSession {
    /// The longest session id ``isPlainID(_:)`` accepts.
    static let maximumPlainIDLength = 64

    /// Whether `id` may go into a name the app makes, such as a notification's
    /// identifier: 1 to ``maximumPlainIDLength`` ASCII letters, digits, `-` and
    /// `_`. Claude Code's session ids are UUIDs. The id comes from outside the
    /// app, through the hook, so anything else is refused.
    static func isPlainID(_ id: String) -> Bool {
        (1 ... maximumPlainIDLength).contains(id.utf8.count) && id.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "A") ... UInt8(ascii: "Z"),
                 UInt8(ascii: "0") ... UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"): true
            default: false
            }
        }
    }
}
