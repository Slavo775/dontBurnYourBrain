import Foundation

/// Which issues a block or an entry naming a project is offered besides its
/// tracker's, and which one the custom block form opens on.
public extension Project {
    /// The issues this project's entries named, the latest first, each key
    /// once, at most `limit`, and only those it can still link, see
    /// ``Issue/linkable(for:)``.
    func recentIssues(limit: Int = SessionIssues.earlierLimit) -> [Issue] {
        // ponytail: every entry of the project, sorted in memory. Fetch the
        // newest with a limit if a project's entries ever make this slow.
        let linked = (entries ?? []).filter { $0.issueLink != nil }.sorted { $0.start > $1.start }
        var keys: Set<String> = []
        let issues = linked.compactMap(\.issueLink?.issue).filter {
            $0.linkable(for: self) != nil && keys.insert($0.key).inserted
        }
        return Array(issues.prefix(limit))
    }

    /// The current issues of the `sessions` in this project that wait or
    /// work at `now`, in the order of `sessions`, each key once. `project`
    /// finds a session's project, as ``AgentSession/project(in:among:)`` does.
    func sessionIssues(
        of sessions: [AgentSession], at now: Date, project: (AgentSession) -> Project?,
    ) -> [Issue] {
        var keys: Set<String> = []
        return activeSessions(of: sessions, at: now, project: project)
            .compactMap { $0.issues?.current?.issue }
            .filter { keys.insert($0.key).inserted }
    }

    /// The issue the custom block form opens on for this project: the
    /// current issue of its one session that waits or works at `now`. `nil`
    /// when there is no such session, more than one, or it has no issue, and
    /// for a project whose time is not tracked, which a block never names.
    func openingIssue(
        among sessions: [AgentSession], at now: Date, project: (AgentSession) -> Project?,
    ) -> Issue? {
        guard Issue.isOffered(for: self) else { return nil }
        let active = activeSessions(of: sessions, at: now, project: project)
        guard active.count == 1 else { return nil }
        return active.first?.issues?.current?.issue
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
