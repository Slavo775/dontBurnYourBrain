import Foundation

public extension BarCommand {
    /// The most starts on own tasks the command bar offers for one workspace.
    static let taskStartLimit = 3

    /// `rows`, the command bar's rows of ``commands(for:in:)`` for `text`,
    /// with the starts on own tasks that `text` names put in. Only the
    /// command bar reads them, so a command from outside never starts a
    /// block on a task.
    ///
    /// The words after a workspace's name and an optional length, as
    /// ``commands(for:in:)`` reads them, name a task. Without a length the
    /// start is of the workspace's default length, and a text that is all a
    /// length names no task. The candidates are the open tasks of the
    /// workspace's projects that are offered, see ``ProjectRoster/offered(in:)``,
    /// and use own tasks, in their order, each project's by title. A task
    /// matches when its whole reference is the text, or its title holds it,
    /// without regard to case: up to ``taskStartLimit`` starts, one per
    /// match, those by reference first. Each workspace that is not archived
    /// takes the first reading with a match, the longest name first, and for
    /// one name a length of two words, then one, then none.
    ///
    /// When `rows` start the same workspace and length on a typed key that
    /// fits a project, the task starts follow that start, before its start
    /// without the issue. On a refused key they come before that start
    /// instead, so Return takes a task's start and the refused one follows.
    /// Otherwise they come last, followed by that start without the issue.
    /// From a task's start ⌘ Return takes that start without the issue, see
    /// ``commandReturnRow(in:selected:)``. Each asks first while its
    /// workspace is off in `dayOff`, as every start does.
    static func addingTaskStarts(
        for text: String, in workspaces: [Workspace], to rows: [BarResult], dayOff: DayOff? = nil,
    ) -> [BarResult] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 1 else { return rows }
        var rows = rows
        for workspace in workspaces where !workspace.isArchived {
            guard let reading = taskReading(of: words, for: workspace) else { continue }
            let minutes = reading.minutes
            let starts = reading.tasks.map { start(workspace, minutes: minutes, issue: .task($0), dayOff: dayOff) }
            let length = minutes ?? workspace.defaultBlockMinutes
            let keyed = rows.indices.dropFirst().first { index in
                guard case .startWithoutIssue(workspace, length) = rows[index].action,
                      case .start(workspace, length, _?) = rows[index - 1].action
                else { return false }
                return true
            }
            if let keyed {
                // A key that fits keeps its place first, a refused one gives it to the tasks.
                let isRefused = if case let .start(_, _, issue?) = rows[keyed - 1].action {
                    issue.refusal != nil
                } else {
                    false
                }
                rows.insert(contentsOf: starts, at: isRefused ? keyed - 1 : keyed)
            } else {
                rows += starts + [startWithoutIssue(workspace, minutes: minutes, dayOff: dayOff)]
            }
        }
        return rows
    }

    /// The row of a start for `workspace`, of `minutes`, or of its default
    /// length when `nil`, on `issue`: refused for a length longer than a day,
    /// else for the issue's reason, and asking first while the workspace is
    /// off in `dayOff`.
    static func start(_ workspace: Workspace, minutes: Int?, issue: BarIssue?, dayOff: DayOff?) -> BarResult {
        BarResult(
            .start(workspace, minutes: minutes ?? workspace.defaultBlockMinutes, issue: issue),
            refusal: refusal(ofLength: minutes) ?? issue?.refusal,
            timeOff: timeOff(of: workspace, in: dayOff),
        )
    }

    /// The row after the starts on an issue: the same start without it, which
    /// ⌘ Return takes, refused only when its length is.
    static func startWithoutIssue(_ workspace: Workspace, minutes: Int?, dayOff: DayOff?) -> BarResult {
        BarResult(
            .startWithoutIssue(workspace, minutes: minutes ?? workspace.defaultBlockMinutes),
            refusal: refusal(ofLength: minutes),
            timeOff: timeOff(of: workspace, in: dayOff),
        )
    }

    /// The typed length, `nil` for the default, and the tasks that `words`,
    /// in lower case, name for `workspace`, or `nil` when no reading names one.
    private static func taskReading(
        of words: [String], for workspace: Workspace,
    ) -> (minutes: Int?, tasks: [OwnTask])? {
        let candidates = ProjectRoster.offered(in: workspace).flatMap(\.openTasks)
        guard !candidates.isEmpty else { return nil }
        let name = workspace.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // The name keeps at least one word, and the task too.
        for count in (1 ..< words.count).reversed() {
            let typed = words.prefix(count).joined(separator: " ")
            let rest = Array(words.dropFirst(count))
            guard name.range(of: typed, options: [.anchored, .caseInsensitive]) != nil, length(of: rest) == nil
            else { continue }
            for lengthCount in [2, 1, 0] where lengthCount < rest.count {
                let minutes = lengthCount == 0 ? nil : length(of: Array(rest.prefix(lengthCount)))
                guard lengthCount == 0 || minutes != nil else { continue }
                let tasks = matchingTasks(rest.dropFirst(lengthCount).joined(separator: " "), among: candidates)
                if !tasks.isEmpty {
                    return (minutes, tasks)
                }
            }
        }
        return nil
    }

    /// The `tasks` that `text` names: by their whole reference, then by a
    /// title that holds it, without regard to case, at most ``taskStartLimit``.
    private static func matchingTasks(_ text: String, among tasks: [OwnTask]) -> [OwnTask] {
        let byReference = tasks.filter { $0.reference?.caseInsensitiveCompare(text) == .orderedSame }
        let byTitle = tasks.filter { !byReference.contains($0) && $0.title.localizedStandardContains(text) }
        return Array((byReference + byTitle).prefix(taskStartLimit))
    }
}
