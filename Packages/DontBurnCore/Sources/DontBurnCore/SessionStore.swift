import Foundation

// Sessions belong to this Mac and change by the second, so they live in a
// small JSON file next to the local store, never in a synced store. A file
// that cannot be read gives back no session until its next hook event, and
// no issue at all, so a save never writes more than a load reads.

/// One agent session on this Mac, as its hook events describe it.
///
/// Its folder, profile, terminal and tab come from the first event of its
/// `claude` process, and are taken again when an event comes from another
/// process, as after a resume. So a session that changes its working folder
/// keeps the one it started in.
public struct AgentSession: Codable, Equatable, Identifiable, Sendable {
    /// The name of the default profile's folder, `~/.claude`.
    public static let defaultProfileName = ".claude"

    /// The tool the session runs in.
    public private(set) var tool = AgentTool.claude
    /// The session id. A `/clear` or a `/resume` gives the row of the same
    /// `claude` process another one.
    public internal(set) var id: String
    /// The profile folder, or `nil` when the event named none. The default
    /// profile normally comes as its path, `~/.claude`, since every event
    /// carries `transcript_path`. See ``HookEvent/profile``.
    public private(set) var profile: String?
    /// The working folder the session started in, as the hook sent it. Empty when it sent none.
    public private(set) var folder = ""
    /// Whether ``folder`` came from a `SessionStart`, the event a `claude`
    /// process begins with, and not from a later event the app saw first, as
    /// when the app started in the middle of a session. `nil` in a file an
    /// older version wrote, which counts as `false`.
    private(set) var folderIsFromSessionStart: Bool?
    /// The bundle identifier of the terminal app, or `nil` when the hook ran outside one it knows.
    public private(set) var terminalBundleIdentifier: String?
    /// The ID of the `claude` process. Together with ``tty`` and ``id`` it
    /// names the tab, since a tty is given to a new tab as soon as its tab closes.
    public private(set) var processID: Int32 = 0
    /// The tty of the `claude` process, such as `ttys004`. Terminal's handle for the tab.
    public private(set) var tty: String?
    /// iTerm2's identifier for the tab: the UUID after the colon in
    /// `ITERM_SESSION_ID`, set whenever the environment held a valid one,
    /// whatever the terminal. The variable is inherited, by tmux for one, so
    /// only the iTerm2 adapter reads it.
    public private(set) var tabID: String?
    /// Whether the `claude` process runs inside tmux or GNU screen, as
    /// ``HookEnvironment/isInsideMultiplexer`` says. `nil` in a file an older
    /// version wrote, or from an older hook tool, which counts as `false`.
    private(set) var isInsideMultiplexer: Bool?
    /// When the last event that showed activity came. A `Notification` with
    /// `idle_prompt` reports the lack of it, so it does not count.
    public private(set) var lastActivity: Date
    /// The state the last event set, before ``finishDelay`` is applied.
    fileprivate(set) var state = AgentSessionState.registered
    /// Until when a turn that stopped still reads as working.
    fileprivate var workingUntil: Date?
    /// The subagent or teammate whose prompt the session waits for, or `nil`
    /// for its main thread, so only that agent's `PostToolUse` or
    /// `PostToolUseFailure` ends the wait.
    fileprivate var waitingAgent: String?
    /// The issue the session works on and those it worked on before, or
    /// `nil` when its agent never reported one and the owner chose none.
    public internal(set) var issues: SessionIssues?
    /// What the session works on without an issue, as its agent last
    /// reported it with the hook tool's `topic` command, or `nil` when it
    /// reported none since the session began. Kept while an issue is
    /// current too. Never logged.
    public internal(set) var topic: String?
    /// The branch checked out in the folder of the session's last event that
    /// named one, or `nil` when that event named none. Never logged.
    public internal(set) var branch: String?

    /// How long a stopped turn still reads as working, so two subagents that
    /// finish close together do not make the state flicker.
    ///
    /// The spike saw the next turn start "two seconds later", in a log that
    /// counts whole seconds, so the real gap may be anything below three.
    public static let finishDelay: TimeInterval = 3

    /// The state at `now`: ``AgentSessionState/working`` for ``finishDelay``
    /// after a `Stop`, then the state the events set.
    public func state(at now: Date) -> AgentSessionState {
        if let workingUntil, now < workingUntil {
            return .working
        }
        return state
    }

    /// When ``state(at:)`` changes with no new event: the end of
    /// ``finishDelay`` after a `Stop`, while that lies after `now`, otherwise `nil`.
    public func nextStateChange(after now: Date) -> Date? {
        workingUntil.flatMap { $0 > now ? $0 : nil }
    }

    /// The name of the profile's folder, which ``SessionList/Row/profile`` shortens.
    public var profileName: String {
        profile.map { ($0 as NSString).lastPathComponent } ?? Self.defaultProfileName
    }

    /// The name the session is shown by: its folder's name.
    public var folderName: String {
        (folder as NSString).lastPathComponent
    }

    /// The project whose folder holds the session's folder, or `nil` when
    /// none does, which lists the session under "Other".
    ///
    /// Worked out each time, so a folder given to a project or taken from it
    /// counts at once. An empty or relative folder has no project.
    public func project(in folders: ProjectFolders, among projects: [Project]) throws -> Project? {
        try folders.project(holding: folder, among: projects)
    }

    fileprivate init(id: String, event: HookEvent, processID: Int32, at now: Date) {
        self.id = id
        lastActivity = now
        takeDetails(of: event, processID: processID)
    }

    fileprivate mutating func takeDetails(of event: HookEvent, processID: Int32) {
        self.processID = processID
        profile = event.profile
        folder = event.folder ?? ""
        folderIsFromSessionStart = event.name == "SessionStart"
        terminalBundleIdentifier = event.environment?.bundleIdentifier
        tty = event.tty
        let afterColon = event.environment?.iTermSessionID?.split(separator: ":", maxSplits: 1).dropFirst().first
        tabID = afterColon.map(String.init).flatMap { UUID(uuidString: $0) == nil ? nil : $0 }
        isInsideMultiplexer = event.environment?.isInsideMultiplexer
    }

    fileprivate mutating func apply(_ effect: Effect, at now: Date) {
        switch effect {
        case .idle:
            // ponytail: the only end of a turn that sent no Stop, whenever it
            // comes. After a deny none came within 7 minutes in card 53's real
            // test, so such a session stays waiting until its next event.
            // After an Esc none came within two minutes in the spike, so such
            // a session stays working until its next event.
            if state == .working || state == .waitingForYou {
                state = .finished
                workingUntil = nil
            }
            return
        case .register: set(.registered)
        case .activity: break
        case .work, .stop(stillWorking: true): set(.working)
        case let .wait(agent):
            // The second event of one prompt keeps the agent that asked first.
            waitingAgent = state == .waitingForYou ? waitingAgent : agent
            set(.waitingForYou)
        case let .answer(agent):
            // A tool that ran elsewhere, such as in a background subagent,
            // says nothing about the prompt, and neither does one outside a wait.
            guard state == .waitingForYou, agent == waitingAgent else { return }
            set(.working)
        case .stop(stillWorking: false):
            set(.finished)
            workingUntil = now.addingTimeInterval(Self.finishDelay)
        case .end: set(.gone)
        }
        lastActivity = now
    }

    private mutating func set(_ state: AgentSessionState) {
        self.state = state
        workingUntil = nil
    }
}

/// What one hook event does to its session.
private enum Effect: Equatable {
    /// The background work that keeps a session working after a `Stop`,
    /// as the owner decided. A background `shell` does not.
    static let workThatKeepsWorking: Set = ["subagent", "workflow", "teammate"]
    case register, activity, work, stop(stillWorking: Bool), idle, end
    /// A prompt waits for the user, asked by the agent with this id, or by the main thread.
    case wait(agent: String?)
    /// A tool ran in the agent with this id, or in the main thread, so a
    /// prompt that agent asked is answered.
    case answer(agent: String?)

    /// Whether the effect adds a session the store has not seen, or moves a
    /// session to another process. An end and an answer do neither.
    var addsSession: Bool {
        switch self {
        case .end, .answer: false
        case .register, .activity, .work, .stop, .idle, .wait: true
        }
    }

    /// What a `PermissionRequest`, a `Notification`, a `PostToolUse` or a
    /// `PostToolUseFailure` does to a prompt, or `nil` when the app ignores it.
    private static func prompt(_ event: HookEvent) -> Effect? {
        switch (event.name, event.notificationType) {
        case ("PermissionRequest", _), ("Notification", "permission_prompt"): .wait(agent: event.agentID)
        case ("Notification", "idle_prompt"): .idle
        // Come after a tool ran, and worked or failed, so the first one after a
        // permission prompt means the user allowed it. They end a wait, and
        // change nothing else. A denied tool sends neither.
        case ("PostToolUse", _), ("PostToolUseFailure", _): .answer(agent: event.agentID)
        // Every other kind of notification, `auth_success` among them.
        default: nil
        }
    }

    /// The effect of `event`, or `nil` when the app ignores it.
    init?(_ event: HookEvent) {
        switch event.name {
        // Compacting can happen in the middle of a turn, so it changes no state.
        case "SessionStart": self = event.source == "compact" ? .activity : .register
        case "UserPromptSubmit": self = .work
        case "PermissionRequest", "Notification", "PostToolUse", "PostToolUseFailure":
            guard let effect = Self.prompt(event) else { return nil }
            self = effect
        case "Stop", "StopFailure":
            let tasks = event.backgroundTasks ?? []
            self = .stop(stillWorking: tasks.contains { Self.workThatKeepsWorking.contains($0.type ?? "") })
        // An empty agent type is the agent Claude Code runs for itself after a Stop.
        case "SubagentStart", "SubagentStop":
            guard event.agentType?.isEmpty == false else { return nil }
            self = .activity
        // After a /clear or a /resume the same process goes on at once, with
        // a SessionStart that gives its row the new session id.
        case "SessionEnd":
            guard event.reason != "clear", event.reason != "resume" else { return nil }
            self = .end
        default: return nil
        }
    }
}

/// The agent sessions on this Mac, kept up to date from hook events.
///
/// Pure: the time of each event and the check whether a session's process
/// still runs are passed in, and nothing is scheduled or read from the clock.
/// A session the store has not seen is added by its first event, whatever
/// the event, except a `SessionEnd`, a `PostToolUse` and a
/// `PostToolUseFailure`. Events the app does not use, events without the
/// `claude` process ID, and any of those three from another process than the
/// session's change nothing.
///
/// One `claude` process keeps one row: a `SessionStart` after a `/clear` or a
/// `/resume` gives its row the new session id, in its place. The issue
/// command's reports set the sessions' issues, the topic command's their
/// topics, and each event their branch. The issues of a row that
/// is dropped or given another id are kept by its old id for seven days,
/// so a session resumed later gets them back.
public struct SessionStore: Codable, Equatable, Sendable {
    /// The file's name, next to ``ModelStore/localFileName`` in the same folder.
    public static let fileName = "Sessions.json"
    /// The largest file ``load(in:)`` reads, in bytes.
    public static let maximumFileSize = 1024 * 1024

    /// The sessions, oldest first.
    public internal(set) var sessions: [AgentSession] = []
    /// The issues of sessions whose rows are gone, or `nil` for none, so a
    /// file without any reads and writes as before. See ``endedIssues``.
    var storedEndedIssues: EndedIssues?

    enum CodingKeys: String, CodingKey {
        case sessions
        case storedEndedIssues = "endedIssues"
    }

    /// A store with no sessions.
    public init() {}

    /// Applies `event`, which the app received at `now`.
    public mutating func apply(_ event: HookEvent, at now: Date) {
        guard let processID = event.processID else { return }
        endedIssues.dropExpired(at: now)
        guard event.name != HookEvent.issueReportName, event.name != HookEvent.topicReportName else {
            takeReport(event, from: processID)
            return
        }
        guard let effect = Effect(event) else { return }
        if event.name == "SessionStart", event.source == "clear" || event.source == "resume" {
            keepRow(of: processID, goingOnWith: event, at: now)
        }
        guard let index = sessions.firstIndex(where: { $0.id == event.sessionID }) else {
            guard effect.addsSession else { return }
            var session = AgentSession(id: event.sessionID, event: event, processID: processID, at: now)
            session.apply(effect, at: now)
            session.issues = endedIssues.take(event.sessionID)
            session.branch = event.branch
            sessions.append(session)
            return
        }
        if sessions[index].processID != processID {
            // A resumed session can be open in two tabs at once. The older
            // tab's end must not take the live one with it, nor its tools end a wait.
            guard effect.addsSession else { return }
            sessions[index].takeDetails(of: event, processID: processID)
        }
        sessions[index].apply(effect, at: now)
        // Every event, a tool's end too, so a `git checkout` counts at the event after it.
        sessions[index].branch = event.branch
    }

    /// Applies the hook tool's `message`, which the app received at `now`,
    /// once ``HookEvent/decode(_:)`` accepts it, and returns its event.
    ///
    /// A message that is too large or has the wrong shape changes nothing,
    /// and the ``HookEventError`` is thrown.
    @discardableResult
    public mutating func receive(_ message: Data, at now: Date) throws -> HookEvent {
        let event = try HookEvent.decode(message)
        apply(event, at: now)
        return event
    }

    /// Drops every session that ended, and every one whose `claude` process
    /// is gone, as `isAlive` tells, and keeps their issues as of their last
    /// activity.
    ///
    /// Call it whenever the sessions are looked at, and after ``load(in:)``.
    /// `isAlive` comes from the app, which checks the process and guards
    /// against a process ID given to another process.
    public mutating func prune(keepingAlive isAlive: (AgentSession) -> Bool) {
        let dropped = Set(sessions.filter { $0.state == .gone || !isAlive($0) }.map(\.id))
        forget(where: { dropped.contains($0.id) })
    }

    /// Drops the session `id`, as when Focus found its tab gone, and keeps
    /// its issues as of its last activity. Its next event adds it again.
    ///
    /// The id of a row that a `/clear` or a `/resume` gave another id names
    /// no session, so it drops nothing.
    public mutating func forget(_ id: AgentSession.ID) {
        forget(where: { $0.id == id })
    }

    private mutating func forget(where isDropped: (AgentSession) -> Bool) {
        // The last activity of a session that ended is its SessionEnd, so its issues count from its end.
        for session in sessions where isDropped(session) {
            endedIssues.remember(session.issues, of: session.id, since: session.lastActivity)
        }
        sessions.removeAll(where: isDropped)
    }

    /// Whether sessions were ever saved in `directory`, which only a hook's events bring about.
    public static func isSaved(in directory: URL) -> Bool {
        let url = directory.appending(path: fileName, directoryHint: .notDirectory)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    /// The sessions saved in ``fileName`` inside `directory`, or none when
    /// the file is missing, larger than ``maximumFileSize`` or cannot be decoded.
    ///
    /// Fields the file holds beyond the session's own are dropped.
    public static func load(in directory: URL) -> SessionStore {
        let url = directory.appending(path: fileName, directoryHint: .notDirectory)
        // A missing or unreadable file gives no session until its next event, and no issue.
        guard let handle = try? FileHandle(forReadingFrom: url) else { return SessionStore() }
        // Closing a file that was only read can lose nothing.
        defer { try? handle.close() }
        // Reading one byte past the limit tells a file that is too large without reading all of it.
        guard let data = try? handle.read(upToCount: maximumFileSize + 1),
              data.count <= maximumFileSize,
              let store = try? JSONDecoder().decode(SessionStore.self, from: data)
        else { return SessionStore() }
        return store
    }

    /// Writes the sessions to ``fileName`` inside `directory`, at once or not
    /// at all, without the issues ``fitFile()`` drops, so ``load(in:)`` reads
    /// it back. Creates `directory` when it is missing.
    public func save(in directory: URL) throws {
        var fitted = self
        try Self.write(fitted.fitFile(), in: directory)
    }

    /// Writes `data`, the text ``fitFile()`` returned, to ``fileName`` inside
    /// `directory`, as ``save(in:)`` does, so a caller that keeps what fits
    /// encodes the sessions once.
    public static func write(_ data: Data, in directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: fileName, directoryHint: .notDirectory)
        try data.write(to: url, options: .atomic)
    }
}
