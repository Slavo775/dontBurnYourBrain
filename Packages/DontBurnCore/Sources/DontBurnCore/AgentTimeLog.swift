import Foundation

// What the agents worked on belongs to this Mac, as the sessions it comes
// from do, so it lives in a JSON file next to the local store and never
// syncs. A file that cannot be read gives no stretch and no proposal.

/// A stretch of time one agent session was working on one issue, or on one
/// summary of the work without an issue, in one project.
///
/// A stretch with an issue has no ``summary`` and no ``branch``, so it is
/// saved as before. A file saved before stretches without an issue has only
/// stretches with one.
public struct WorkStretch: Codable, Equatable, Sendable {
    /// The session's id.
    public let sessionID: String
    /// The ``SchemaV16/Project/id`` of the project whose folder held the
    /// session's folder when the stretch began.
    public let projectID: UUID
    /// The issue's key, such as `ACM-412`, or `nil` when the session had no
    /// issue, which Proposed leaves out.
    public let issueKey: String?
    /// The issue's title when the stretch began, or `nil` for none. Never logged.
    public let issueTitle: String?
    /// What a session without an issue worked on: the sentence its agent
    /// reported with the hook tool's `topic` command, or else what its
    /// ``branch`` says, as ``GitBranch/summary(of:)`` reads it, or `nil` for
    /// no summary. Never logged.
    public internal(set) var summary: String?
    /// The branch a session without an issue and without a reported topic
    /// had checked out, so the key in its name can be found later, or `nil`
    /// for none or a main line such as `main`. Never logged.
    public internal(set) var branch: String?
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

    /// Whether `other` is a stretch of the same work: the same project and
    /// the same issue, and, without an issue, the same summary and branch.
    /// A new title does not make another stretch.
    func isSameWork(as other: WorkStretch) -> Bool {
        projectID == other.projectID && issueKey == other.issueKey
            && (issueKey != nil || (summary == other.summary && branch == other.branch))
    }
}

public extension Project {
    /// Whether agent time without an issue is kept for the project: its
    /// time is tracked, and its tracker account keeps time, as `keepsTime`
    /// says, or it uses own tasks. A project whose time is not tracked keeps
    /// none, as it is never proposed.
    func keepsAgentTimeWithoutIssue(keepsTime: (TrackerAccount) -> Bool) -> Bool {
        isTimeTracked && (usesOwnTasks || trackerAccount.map(keepsTime) == true)
    }
}

/// One proposal: a project's agent time on one issue, own task or summary on one day.
public struct ProposalID: Codable, Hashable, Sendable {
    /// Midnight at the start of the day.
    public let day: Date
    /// The ``SchemaV16/Project/id`` of the project.
    public let projectID: UUID
    /// The issue's key, the own task's identifier, or, for time without an
    /// issue under a summary, ``summaryPrefix`` and the compared summary.
    /// Saved as text, so an older app reads every one.
    public let issueKey: String
}

/// One day's part of one stretch: the stretch, by its session and its
/// start, and the midnight of the day.
public struct StretchDay: Codable, Hashable, Sendable {
    /// The stretch's ``WorkStretch/sessionID``.
    public let sessionID: String
    /// The stretch's ``WorkStretch/start``.
    public let start: Date
    /// Midnight at the start of the day.
    public let day: Date
}

/// The stretches the agent sessions on this Mac worked, on an issue or
/// without one, and the proposals he accepted or dismissed, kept from hook
/// events, and the meetings he dismissed in Proposed.
///
/// Pure: each event's time and each session's project are passed in. Only
/// a session that is working and lies in a project's folder makes a
/// stretch: on its current issue, or, without one, under its summary in a
/// project that keeps such time. Waiting for him and idle time do not
/// count. A stretch ends at the event that stops the work, or changes its
/// issue, summary or project, and a `/clear` gives the session another id,
/// which ends it too. Two sessions on one issue or summary at once make two
/// stretches, each counted.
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
    /// The day's parts of the stretches those proposals held, which are
    /// not proposed again under any key.
    public internal(set) var handled: Set<StretchDay> = []
    /// The meetings he dismissed in Proposed, which do not come back there,
    /// by ``CalendarEvent/key``, each with the midnight of the day Proposed
    /// listed it on. On this Mac only, as the rest of the log.
    public internal(set) var dismissedMeetings: [String: Date] = [:]

    /// A log with nothing in it.
    public init() {}

    /// Records what `event`, which the app received at `now`, did to the
    /// stretches, with `sessions` as the event left them. `project` gives
    /// the identifier of the project whose folder holds a session's folder,
    /// or `nil` for none, and `keepsTimeWithoutIssue` whether the project
    /// with an identifier keeps time without an issue, as
    /// ``SchemaV16/Project/keepsAgentTimeWithoutIssue(keepsTime:)`` says.
    ///
    /// Drops what is older than ``keepingDays``, and first cuts each
    /// stretch that went ``silenceLimit`` without an event, or whose session
    /// is no longer among `sessions`. A working session in a project works
    /// on its current issue, or, without one, on its topic, else on what its
    /// branch says, else on no summary, when its project keeps that time.
    /// An event of a session that works on the stretch's issue, or summary
    /// and branch, in the stretch's project carries it on to `now`. Any
    /// other event of that session ends it at `now`, except an
    /// `idle_prompt`, which cuts it. A session that works on something then
    /// starts a stretch on it at `now`. An event from another process than
    /// the session's changes nothing of that session's.
    ///
    /// With `dropsExpired` off it drops nothing, for a caller that did so a
    /// moment ago: each drop looks at every stretch and day the log holds.
    ///
    /// Returns whether a stretch began, ended or was dropped, so a caller
    /// can save such a change at once and a stretch that only went on later.
    @discardableResult
    public mutating func record(
        _ event: HookEvent, sessions: [AgentSession], at now: Date, dropsExpired: Bool = true,
        project: (AgentSession) -> UUID?, keepsTimeWithoutIssue: (UUID) -> Bool = { _ in false },
    ) -> Bool {
        var changed = dropsExpired && dropExpired(at: now)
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
        let work = work(of: session, at: now, project: project, keepsTimeWithoutIssue: keepsTimeWithoutIssue)
        if let open = stretches.lastIndex(where: { $0.isOpen && $0.sessionID == session.id }) {
            if let work, work.isSameWork(as: stretches[open]) {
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
        if let work {
            stretches.append(work)
            changed = true
        }
        return changed
    }

    /// What `session` works on at `now`, as a stretch that starts then, or
    /// `nil` when it does not work, lies in no project, or has no issue in a
    /// project that keeps no time without one.
    private func work(
        of session: AgentSession, at now: Date, project: (AgentSession) -> UUID?,
        keepsTimeWithoutIssue: (UUID) -> Bool,
    ) -> WorkStretch? {
        // The state the events set, so a Stop ends the work at once, not after its finish delay.
        guard session.state == .working, let projectID = project(session) else { return nil }
        if let issue = session.issues?.current {
            return WorkStretch(
                sessionID: session.id, projectID: projectID, issueKey: issue.key, issueTitle: issue.title,
                start: now, end: now,
            )
        }
        guard keepsTimeWithoutIssue(projectID) else { return nil }
        // The topic goes first, so the branch is kept only without one. A main line says nothing about the work.
        let branch = session.branch.flatMap { session.topic == nil && !GitBranch.mainLines.contains($0) ? $0 : nil }
        return WorkStretch(
            sessionID: session.id, projectID: projectID, issueKey: nil, issueTitle: nil,
            summary: session.topic ?? branch.flatMap(GitBranch.summary(of:)), branch: branch, start: now, end: now,
        )
    }

    /// Closes the proposal `id`, which he accepted or dismissed, so it does
    /// not come back.
    public mutating func close(_ id: ProposalID) {
        closed.insert(id)
    }

    /// Closes `proposal`, which he accepted or dismissed: its id, so later
    /// work on its issue, own task or summary that day is not proposed, and
    /// the day's part of each stretch it held, so that time is not proposed
    /// again that day wherever it would go now, as after a task is made with
    /// its number, a reference changes or own tasks are switched on or off.
    public mutating func close(_ proposal: ProposedTime.Proposal) {
        closed.insert(proposal.id)
        handled.formUnion(proposal.stretchDays)
    }

    /// Dismisses the meeting with the key `key`, which Proposed listed on
    /// the day that starts at `day`, so Proposed does not offer it again.
    public mutating func dismissMeeting(_ key: String, on day: Date) {
        dismissedMeetings[key] = day
    }

    /// Drops the stretches that ended ``keepingDays`` or more before `now`,
    /// and the closed proposals, handled stretches and dismissed meetings of
    /// days that long ago. Returns whether any went. ``record(_:sessions:at:project:)`` does it first too, but only a
    /// hook event calls that, so a caller also does it when it loads the log.
    @discardableResult
    public mutating func dropExpired(at now: Date) -> Bool {
        let limit = TimeInterval(Self.keepingDays * 24 * 60 * 60)
        let count = (stretches.count, closed.count, handled.count, dismissedMeetings.count)
        stretches.removeAll { now.timeIntervalSince($0.end) >= limit }
        // A day's midnight lies up to a day before its stretches' ends.
        closed = closed.filter { now.timeIntervalSince($0.day) < limit + 24 * 60 * 60 }
        handled = handled.filter { now.timeIntervalSince($0.day) < limit + 24 * 60 * 60 }
        dismissedMeetings = dismissedMeetings.filter { now.timeIntervalSince($0.value) < limit + 24 * 60 * 60 }
        return count != (stretches.count, closed.count, handled.count, dismissedMeetings.count)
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
    /// Reads a log, also one saved before it kept dismissed meetings or
    /// handled stretches, which then has none, so its stretches and closed
    /// proposals stay. An app older than either reads only the keys it
    /// knows, so it loads a file with them too.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stretches = try container.decode([WorkStretch].self, forKey: .stretches)
        closed = try container.decode(Set<ProposalID>.self, forKey: .closed)
        handled = try container.decodeIfPresent(Set<StretchDay>.self, forKey: .handled) ?? []
        dismissedMeetings = try container.decodeIfPresent([String: Date].self, forKey: .dismissedMeetings) ?? [:]
    }
}
