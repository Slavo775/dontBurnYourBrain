@testable import DontBurnCore
import Foundation
import Testing

// Card #147: hook lines replayed into the sessions and then into the agents'
// time, as the app's monitor does: each event goes to the sessions, then to
// the log with the sessions it left, then the sessions that ended are dropped.

/// The id of the project whose folder holds `/code/acme-web` in the replays
/// that need no store.
let replayWebShop = UUID()

extension HookLine {
    /// A second tab in `/code/acme-web`: another `claude` process, on another tty.
    static var secondAcmeTab: [String: Any] {
        ["claude_pid": 30202, "tty": "ttys006"]
    }
}

/// Hook lines at seconds from ``HookLine/start``, applied to a session store
/// and recorded in an agent time log.
struct AgentReplay {
    var store = SessionStore()
    var log = AgentTimeLog()
    /// The project whose folder holds each session folder, by folder.
    var projects: [String: UUID]
    /// The projects that keep agent time without an issue. None unless said.
    var keepingTimeWithoutIssue: Set<UUID> = []
    /// What each ``AgentTimeLog/record(_:sessions:at:project:)`` returned, in order.
    private(set) var changes: [Bool] = []

    init(projects: [String: UUID] = ["/code/acme-web": replayWebShop]) {
        self.projects = projects
    }

    /// The session `session` sends its event `name`, with `fields` on top of
    /// the Acme tab's, at `seconds`.
    mutating func send(
        _ seconds: TimeInterval, _ name: String, _ fields: [String: Any] = [:], session: String = HookLine.acme,
    ) throws {
        let event = try store.receive(HookLine.data(name, fields, session: session), at: HookLine.time(seconds))
        record(event, at: seconds)
    }

    /// The agent of `session`, in `claude` process `processID`, reports
    /// `key` at `seconds`, as `dontburn-hook issue` sends it.
    mutating func report(
        _ seconds: TimeInterval, _ key: String, session: String = HookLine.acme, processID: Int32 = 30002,
    ) throws {
        let environment = ["CLAUDE_PID": "\(processID)", "CLAUDE_CODE_SESSION_ID": session]
        let command = try IssueCommand(
            arguments: ["--key", key, "--title", "Invented title for \(key)"], environment: environment,
        )
        let event = try store.receive(JSONEncoder().encode(command.report), at: HookLine.time(seconds))
        record(event, at: seconds)
    }

    /// The agent of `session`, in `claude` process `processID`, clears its
    /// issue at `seconds`, as `dontburn-hook issue --clear` sends it.
    mutating func clearIssue(
        _ seconds: TimeInterval, session: String = HookLine.acme, processID: Int32 = 30002,
    ) throws {
        let environment = ["CLAUDE_PID": "\(processID)", "CLAUDE_CODE_SESSION_ID": session]
        let command = try IssueCommand(arguments: ["--clear"], environment: environment)
        let event = try store.receive(JSONEncoder().encode(command.report), at: HookLine.time(seconds))
        record(event, at: seconds)
    }

    /// The agent of `session`, in `claude` process `processID`, reports
    /// `sentence` at `seconds`, as `dontburn-hook topic` sends it.
    mutating func topic(
        _ seconds: TimeInterval, _ sentence: String, session: String = HookLine.acme, processID: Int32 = 30002,
    ) throws {
        let environment = ["CLAUDE_PID": "\(processID)", "CLAUDE_CODE_SESSION_ID": session]
        let command = try TopicCommand(arguments: [sentence], environment: environment)
        let event = try store.receive(JSONEncoder().encode(command.report), at: HookLine.time(seconds))
        record(event, at: seconds)
    }

    /// A `/clear` typed in the running `claude` of `old` at `seconds`.
    mutating func clear(_ seconds: TimeInterval, from old: String, to new: String) throws {
        try send(seconds, "SessionEnd", ["reason": "clear"], session: old)
        try send(seconds, "SessionStart", ["source": "clear"], session: new)
    }

    private mutating func record(_ event: HookEvent, at seconds: TimeInterval) {
        let projects = projects
        let keeping = keepingTimeWithoutIssue
        changes.append(log.record(
            event, sessions: store.sessions, at: HookLine.time(seconds), project: { projects[$0.folder] },
            keepsTimeWithoutIssue: { keeping.contains($0) },
        ))
        // As the app prunes after each event. Every process counts as running here.
        store.prune { _ in true }
    }

    /// Each stretch, oldest first, as `session key start–end` in seconds from
    /// ``HookLine/start``, with ` cut` when it was cut and ` open` while the
    /// session may still go on with it. A stretch without an issue shows its
    /// summary in quotes in the key's place, or `-` with no summary.
    var lines: [String] {
        log.stretches.map { stretch in
            let start = Int(stretch.start.timeIntervalSince(HookLine.start))
            let end = Int(stretch.end.timeIntervalSince(HookLine.start))
            let marks = (stretch.isCut ? " cut" : "") + (stretch.isOpen ? " open" : "")
            let work = stretch.issueKey ?? stretch.summary.map { "\"\($0)\"" } ?? "-"
            return "\(replayName(stretch.sessionID)) \(work) \(start)–\(end)\(marks)"
        }
    }
}

/// The short name of a session id of ``HookLine``.
func replayName(_ id: String) -> String {
    switch id {
    case HookLine.acme: "acme"
    case HookLine.globex: "globex"
    case HookLine.acmeAfterClear: "cleared"
    case HookLine.personal: "second"
    default: id
    }
}

/// A finished stretch of session `session` on `key` in `project`, from
/// `start` to `end`, cut or still open as said.
func workStretch(
    _ projectID: UUID, _ key: String, _ start: Date, _ end: Date,
    session: String = "session-a", title: String? = nil, isCut: Bool = false, isOpen: Bool = false,
) -> WorkStretch {
    var stretch = WorkStretch(
        sessionID: session, projectID: projectID, issueKey: key, issueTitle: title, start: start, end: end,
    )
    stretch.isCut = isCut
    stretch.isOpen = isOpen
    return stretch
}

/// A log of `stretches`, with `closed` closed.
func agentLog(_ stretches: [WorkStretch], closed: Set<ProposalID> = []) -> AgentTimeLog {
    var log = AgentTimeLog()
    log.stretches = stretches
    log.closed = closed
    return log
}
