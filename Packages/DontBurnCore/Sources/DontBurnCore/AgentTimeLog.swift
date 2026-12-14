import Foundation

// What the agents worked on belongs to this Mac, as the sessions it comes
// from do, so it lives in a JSON file next to the local store and never
// syncs. A file that cannot be read gives no stretch and no proposal.

/// A stretch of time one agent session was working on one issue, in one project.
public struct WorkStretch: Codable, Equatable, Sendable {
    /// The session's id.
    public let sessionID: String
    /// The ``SchemaV3/Project/id`` of the project whose folder held the
    /// session's folder when the stretch began.
    public let projectID: UUID
    /// The issue's key, such as `ACM-412`.
    public let issueKey: String
    /// The issue's title when the stretch began, or `nil` for none. Never logged.
    public let issueTitle: String?
    /// When the session began working on the issue.
    public let start: Date
    /// The session's last event while it worked on the issue.
    public internal(set) var end: Date
    /// Whether the stretch ended with no event that said so: after
    /// ``AgentTimeLog/silenceLimit`` with no event, at an `idle_prompt`, or
    /// when its session went. It ends at its last event, so the agent may
    /// have stopped earlier.
    public internal(set) var isCut = false
    /// Whether the session may still be working on it, so its next event goes on with it.
    var isOpen = true
}

/// One proposal: a project's agent time on one issue on one day.
public struct ProposalID: Codable, Hashable, Sendable {
    /// Midnight at the start of the day.
    public let day: Date
    /// The ``SchemaV3/Project/id`` of the project.
    public let projectID: UUID
    /// The issue's key.
    public let issueKey: String
}

/// The stretches the agent sessions on this Mac worked on an issue, and the
/// proposals he accepted or dismissed, kept from hook events, and the
/// meetings he dismissed in Proposed.
///
/// Pure: each event's time and each session's project are passed in. Only
/// a session that is working, has a current issue and lies in a project's
/// folder makes a stretch. Waiting for him and idle time do not count. A
/// stretch ends at the event that stops the work, or changes its issue or
/// project, and a `/clear` gives the session another id, which ends it too.
/// Two sessions on one issue at once make two stretches, each counted.
public struct AgentTimeLog: Codable, Equatable, Sendable {
    /// The file's name, next to ``ModelStore/localFileName`` in the same folder.
    public static let fileName = "AgentTime.json"
    /// The largest file ``load(in:)`` reads, in bytes.
    public static let maximumFileSize = 16 * 1024 * 1024
    /// How many days the stretches are kept and proposed: today and the 13 before.
    public static let keepingDays = 14
    /// How long a working stretch goes without an event before it is cut at
    /// its last one. After an Esc no event comes at all.
    public static let silenceLimit: TimeInterval = 30 * 60

    /// The stretches, oldest first.
    public internal(set) var stretches: [WorkStretch] = []
    /// The proposals he accepted or dismissed, which do not come back.
    public internal(set) var closed: Set<ProposalID> = []
    /// The meetings he dismissed in Proposed, which do not come back there,
    /// by ``CalendarEvent/key``, each with the midnight of the day Proposed
    /// listed it on. On this Mac only, as the rest of the log.
    public internal(set) var dismissedMeetings: [String: Date] = [:]

    /// A log with nothing in it.
    public init() {}

    /// Records what `event`, which the app received at `now`, did to the
    /// stretches, with `sessions` as the event left them. `project` gives
    /// the identifier of the project whose folder holds a session's folder,
    /// or `nil` for none.
    ///
    /// Drops what is older than ``keepingDays``, and first cuts each
    /// stretch that went ``silenceLimit`` without an event, or whose session
    /// is no longer among `sessions`. An event of a session that works on
    /// the stretch's issue in the stretch's project carries it on to `now`.
    /// Any other event of that session ends it at `now`, except an
    /// `idle_prompt`, which cuts it. A working session with an issue and a
    /// project then starts a stretch at `now`. An event from another process
    /// than the session's changes nothing of that session's.
    ///
    /// Returns whether a stretch began, ended or was dropped, so a caller
    /// can save such a change at once and a stretch that only went on later.
    @discardableResult
    public mutating func record(
        _ event: HookEvent, sessions: [AgentSession], at now: Date, project: (AgentSession) -> UUID?,
    ) -> Bool {
        var changed = dropExpired(at: now)
        for index in stretches.indices where stretches[index].isOpen {
            let stretch = stretches[index]
            let isSilent = now.timeIntervalSince(stretch.end) >= Self.silenceLimit
            if isSilent || !sessions.contains(where: { $0.id == stretch.sessionID }) {
                stretches[index].isOpen = false
                stretches[index].isCut = true
                changed = true
            }
        }
        guard let session = sessions.first(where: { $0.id == event.sessionID && $0.processID == event.processID })
        else { return changed }
        // The state the events set, so a Stop ends the work at once, not after its finish delay.
        let issue = session.state == .working ? session.issues?.current : nil
        let projectID = issue == nil ? nil : project(session)
        if let open = stretches.lastIndex(where: { $0.isOpen && $0.sessionID == session.id }) {
            if let issue, let projectID, stretches[open].issueKey == issue.key, stretches[open].projectID == projectID {
                stretches[open].end = now
                return changed
            }
            stretches[open].isOpen = false
            // The turn ended with no Stop, at a moment no event tells.
            if event.name == "Notification", event.notificationType == "idle_prompt" {
                stretches[open].isCut = true
            } else {
                stretches[open].end = now
            }
            changed = true
        }
        if let issue, let projectID {
            stretches.append(WorkStretch(
                sessionID: session.id, projectID: projectID, issueKey: issue.key, issueTitle: issue.title,
                start: now, end: now,
            ))
            changed = true
        }
        return changed
    }

    /// Closes the proposal `id`, which he accepted or dismissed, so it does
    /// not come back.
    public mutating func close(_ id: ProposalID) {
        closed.insert(id)
    }

    /// Dismisses the meeting with the key `key`, which Proposed listed on
    /// the day that starts at `day`, so Proposed does not offer it again.
    public mutating func dismissMeeting(_ key: String, on day: Date) {
        dismissedMeetings[key] = day
    }

    /// Drops the stretches that ended ``keepingDays`` or more before `now`,
    /// and the closed proposals and dismissed meetings of days that long
    /// ago. Returns whether any went. ``record(_:sessions:at:project:)`` does it first too, but only a
    /// hook event calls that, so a caller also does it when it loads the log.
    @discardableResult
    public mutating func dropExpired(at now: Date) -> Bool {
        let limit = TimeInterval(Self.keepingDays * 24 * 60 * 60)
        let count = (stretches.count, closed.count, dismissedMeetings.count)
        stretches.removeAll { now.timeIntervalSince($0.end) >= limit }
        // A day's midnight lies up to a day before its stretches' ends.
        closed = closed.filter { now.timeIntervalSince($0.day) < limit + 24 * 60 * 60 }
        dismissedMeetings = dismissedMeetings.filter { now.timeIntervalSince($0.value) < limit + 24 * 60 * 60 }
        return count != (stretches.count, closed.count, dismissedMeetings.count)
    }

    /// The log saved in ``fileName`` inside `directory`, or an empty one when
    /// the file is missing, larger than ``maximumFileSize`` or cannot be decoded.
    public static func load(in directory: URL) -> AgentTimeLog {
        let url = directory.appending(path: fileName, directoryHint: .notDirectory)
        // A missing or unreadable file gives no stretch, and so no proposal.
        guard let handle = try? FileHandle(forReadingFrom: url) else { return AgentTimeLog() }
        // Closing a file that was only read can lose nothing.
        defer { try? handle.close() }
        // Reading one byte past the limit tells a file that is too large without reading all of it.
        guard let data = try? handle.read(upToCount: maximumFileSize + 1),
              data.count <= maximumFileSize,
              let log = try? JSONDecoder().decode(AgentTimeLog.self, from: data)
        else { return AgentTimeLog() }
        return log
    }

    /// Writes the log to ``fileName`` inside `directory`, at once or not at
    /// all, without the oldest stretches that would take it past
    /// ``maximumFileSize``, so ``load(in:)`` reads it back. Creates
    /// `directory` when it is missing.
    public func save(in directory: URL) throws {
        var fitted = self
        let encoder = JSONEncoder()
        var data = try encoder.encode(fitted)
        while data.count > Self.maximumFileSize, !fitted.stretches.isEmpty {
            fitted.stretches.removeFirst(max(1, fitted.stretches.count / 10))
            data = try encoder.encode(fitted)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: Self.fileName, directoryHint: .notDirectory), options: .atomic)
    }
}

public extension AgentTimeLog {
    /// Reads a log, also one saved before it kept dismissed meetings, which
    /// then has none, so its stretches and closed proposals stay.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stretches = try container.decode([WorkStretch].self, forKey: .stretches)
        closed = try container.decode(Set<ProposalID>.self, forKey: .closed)
        dismissedMeetings = try container.decodeIfPresent([String: Date].self, forKey: .dismissedMeetings) ?? [:]
    }
}
