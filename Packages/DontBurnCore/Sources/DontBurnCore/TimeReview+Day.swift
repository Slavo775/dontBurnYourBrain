import Foundation

// What the day view asks of the shown day's review: the line under its
// heading, for each entry "Log to KEY…" and the "logged" mark, and for each
// added meeting "Log to KEY…" for each row its entries lie in. Sending
// still goes only through Time review, narrowed to one row for one entry.

public extension TimeReview {
    /// What the line under a day's heading says of the day's review.
    enum DayLine: Equatable, Sendable {
        /// Rows wait to be added: the sum of what goes to the tracker for them.
        case toSend(TimeInterval)
        /// No add waits, but this many updates and removals do.
        case toChange(Int)
        /// Nothing waits, and at least one row is in the tracker as it is here.
        case logged
        /// Nothing waits and nothing is in the tracker, such as when every
        /// row is without an issue, left out or 0:00.
        case open
    }

    /// What the day's review offers one of its entries.
    struct EntryLog: Equatable, Sendable {
        /// The row whose time holds the entry, which "Log to KEY…" narrows the review to.
        public let row: RowID
        /// The row's issue key, which "Log to KEY…" names.
        public let issueKey: String
        /// Whether the row is in the tracker as it is here, see ``WorklogState/sent``.
        public let isLogged: Bool
    }

    /// The line under the day's heading, or `nil` for none when the review
    /// has no rows. A failed row waits too, since it has something to send.
    /// One that is left to the app does not, see ``Row/isLeftToApp``.
    var dayLine: DayLine? {
        let rows = rows
        guard !rows.isEmpty else { return nil }
        let waiting = rows.filter(\.waitsForHim).compactMap { row in row.pendingAction.map { (row, $0) } }
        let adds = waiting.filter { $0.1 == .add }
        if !adds.isEmpty {
            return .toSend(adds.reduce(0) { $0 + $1.0.toTracker })
        }
        if !waiting.isEmpty {
            return .toChange(waiting.count)
        }
        return rows.contains { $0.worklogState == .sent } ? .logged : .open
    }

    /// What the review offers `entry`: its row, when that row has an issue,
    /// or `nil` when no row holds it or its row has none. An entry that
    /// crosses midnight is judged by the review of the day it is shown on.
    func entryLog(for entry: TimeEntry) -> EntryLog? {
        let id = entry.persistentModelID
        guard let row = rows.first(where: { $0.entries.contains { $0.persistentModelID == id } }),
              let key = row.issue?.key
        else { return nil }
        return EntryLog(row: row.id, issueKey: key, isLogged: row.worklogState == .sent)
    }

    /// What the review offers `meeting` once it was added: for each row with
    /// an issue that holds entries carrying its key, its ``EntryLog``, in
    /// the order of their first piece's start. None for a meeting not
    /// added, or whose entries lie in no row with an issue.
    func meetingLogs(for meeting: CalendarEvent) -> [EntryLog] {
        guard !meeting.key.isEmpty else { return [] }
        return rows.compactMap { row -> (start: Date, log: EntryLog)? in
            guard let key = row.issue?.key,
                  let start = row.entries.filter({ $0.calendarEventKey == meeting.key }).map(\.start).min()
            else { return nil }
            return (start, EntryLog(row: row.id, issueKey: key, isLogged: row.worklogState == .sent))
        }
        .sorted { $0.start < $1.start }
        .map(\.log)
    }

    /// The review with only the row `id`, under its workspace and project,
    /// or with no rows when the day has no such row.
    func narrowed(to id: RowID) -> TimeReview {
        TimeReview(day: day, running: running, workspaces: workspaces.compactMap { workspace in
            let projects = workspace.projects.compactMap { project in
                let rows = project.rows.filter { $0.id == id }
                return rows.isEmpty ? nil : ProjectRows(project: project.project, rows: rows)
            }
            return projects.isEmpty ? nil : WorkspaceRows(workspace: workspace.workspace, projects: projects)
        })
    }

    /// A review of `day` with `workspaces`, and with rows that are `running`.
    private init(day: Date, running: Set<RowID>, workspaces: [WorkspaceRows]) {
        self.day = day
        self.running = running
        self.workspaces = workspaces
    }
}

public extension TimeReview.RowID {
    /// The row this row's time moves to once it is relinked to `issue`, or
    /// to none with `nil`: the same project, on `issue`'s key.
    func relinked(to issue: Issue?) -> TimeReview.RowID {
        TimeReview.RowID(projectID: projectID, issueKey: issue?.key)
    }
}
