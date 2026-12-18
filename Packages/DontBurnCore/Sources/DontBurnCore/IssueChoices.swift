import Foundation

/// Which issues a block or an entry naming a project is offered besides its
/// tracker's, and which one the custom block form opens on.
public extension Project {
    /// The issues this project's entries named, the latest first, each key
    /// once, at most `limit`, and only those it can still link, see
    /// ``Issue/linkable(for:)``. Each is named as its latest entry with a
    /// title names it, as History's issue totals, so an entry linked by its
    /// key alone, such as a meeting's, blanks no title the project knows.
    /// Without `includingOwnTasks`, only its tracker's issues, as for a
    /// picker whose issue goes to Time review, which never shows an own task.
    func recentIssues(limit: Int = SessionIssues.earlierLimit, includingOwnTasks: Bool = true) -> [Issue] {
        let issues = linkedIssues.filter { includingOwnTasks || $0.trackerKind != .ownTasks }
        var keys: Set<String> = []
        return issues.filter { keys.insert($0.key).inserted }.prefix(limit).map { issue in
            issue.title.isEmpty ? issues.first { $0.key == issue.key && !$0.title.isEmpty } ?? issue : issue
        }
    }

    /// `key` as this project's latest entry with a title names it, with that
    /// entry's address, or `nil` when no entry it can still link names it
    /// with a title.
    func titledIssue(key: String) -> Issue? {
        linkedIssues.first { $0.key == key && !$0.title.isEmpty }
    }

    /// The issues this project's entries named, the latest first, that it can
    /// still link.
    private var linkedIssues: [Issue] {
        // ponytail: every entry of the project, sorted in memory. Fetch the
        // newest with a limit if a project's entries ever make this slow.
        let linked = (entries ?? []).filter { $0.issueLink != nil }.sorted { $0.start > $1.start }
        return linked.compactMap(\.issueLink?.issue).filter { $0.linkable(for: self) != nil }
    }

    /// The current issues of the `sessions` in this project that wait or
    /// work at `now`, in the order of `sessions`, each key once, without one
    /// the project's tracker said it does not know. `project` finds a
    /// session's project, as ``AgentSession/project(in:among:)`` does.
    func sessionIssues(
        of sessions: [AgentSession], at now: Date, project: (AgentSession) -> Project?,
    ) -> [Issue] {
        var keys: Set<String> = []
        return activeSessions(of: sessions, at: now, project: project)
            .compactMap(Self.knownIssue)
            .filter { keys.insert($0.key).inserted }
    }

    /// The issues a block's picker lists before its tracker's, each key
    /// once: first those of its ``sessionIssues(of:at:project:)``, as the
    /// owner asked, then its ``recentIssues(limit:)``. An own task is left
    /// out unless it is one of its ``openTasks``, so the picker never offers
    /// a task that is done, deleted, or whose project has own tasks off.
    /// None for a project whose time is not tracked, see ``Issue/isOffered(for:)``.
    func earlierIssues(
        of sessions: [AgentSession], at now: Date, project: (AgentSession) -> Project?,
    ) -> [Issue] {
        guard Issue.isOffered(for: self) else { return [] }
        let open = Set(openTasks.map(\.issue.key))
        var keys: Set<String> = []
        return (sessionIssues(of: sessions, at: now, project: project) + recentIssues())
            .filter { ($0.trackerKind != .ownTasks || open.contains($0.key)) && keys.insert($0.key).inserted }
    }

    /// The issue the custom block form opens on for this project: the
    /// current issue of its one session that waits or works at `now`. `nil`
    /// when there is no such session, more than one, or it has no issue or
    /// one the project's tracker said it does not know, and for a project
    /// whose time is not tracked, which a block never names.
    func openingIssue(
        among sessions: [AgentSession], at now: Date, project: (AgentSession) -> Project?,
    ) -> Issue? {
        guard Issue.isOffered(for: self) else { return nil }
        let active = activeSessions(of: sessions, at: now, project: project)
        guard active.count == 1 else { return nil }
        return active.first.flatMap(Self.knownIssue)
    }

    /// The current issue of `session`, unless the project's tracker said it
    /// does not know it, see ``SessionIssue/isNotFound``.
    private static func knownIssue(of session: AgentSession) -> Issue? {
        guard let current = session.issues?.current, !current.isNotFound else { return nil }
        return current.issue
    }

    /// The `sessions` in this project that wait or work at `now`.
    private func activeSessions(
        of sessions: [AgentSession], at now: Date, project: (AgentSession) -> Project?,
    ) -> [AgentSession] {
        sessions.filter { session in
            let group = session.state(at: now).group
            return (group == .needsYou || group == .working) && project(session)?.id == id
        }
    }
}

public extension TimeReview.Row {
    /// The issues the row's picker lists under Recent: its project's
    /// ``Project/recentIssues(limit:includingOwnTasks:)`` without own tasks,
    /// since Time review never shows an own task, so a pick there would move
    /// the row's time out of it.
    var recentIssues: [Issue] {
        project.recentIssues(includingOwnTasks: false)
    }
}
