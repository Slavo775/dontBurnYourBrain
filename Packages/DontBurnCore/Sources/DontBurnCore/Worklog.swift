import Foundation

/// What one worklog sends to a tracker.
public struct WorklogDraft: Hashable, Sendable {
    /// The time, in seconds.
    public let seconds: Int
    /// When the work started.
    public let start: Date
    /// The time zone `start` is written in, the Mac's.
    public let timeZone: TimeZone
    /// The comment, empty for none.
    public let comment: String
    /// Whether it is agents' time, for a tracker that keeps it apart, see
    /// ``TrackerCapability/keepAgentTime``. No other gets such a draft.
    public let isAgents: Bool

    /// A worklog of `seconds` from `start`, written in `timeZone`, with
    /// `comment`, of the owner's time or of agents'.
    public init(seconds: Int, start: Date, timeZone: TimeZone, comment: String, isAgents: Bool = false) {
        self.seconds = seconds
        self.start = start
        self.timeZone = timeZone
        self.comment = comment
        self.isAgents = isAgents
    }
}

/// One worklog as a tracker keeps it.
public struct Worklog: Hashable, Sendable {
    /// The tracker's id of the worklog.
    public let id: String
    /// The time, in seconds.
    public let seconds: Int
    /// The comment as plain text, empty for none.
    public let comment: String
    /// Whether an add found it there already and made none, as a tracker
    /// does that keeps the same stretch once.
    public let wasThere: Bool

    /// The worklog `id` of `seconds`, with `comment`, new unless it `wasThere`.
    public init(id: String, seconds: Int, comment: String, wasThere: Bool = false) {
        self.id = id
        self.seconds = seconds
        self.comment = comment
        self.wasThere = wasThere
    }
}
