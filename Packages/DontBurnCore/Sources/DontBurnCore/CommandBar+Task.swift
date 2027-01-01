import Foundation

public extension BarCommand {
    /// The most starts on tasks the command bar offers for one workspace.
    static let taskStartLimit = 3

    /// `rows`, the command bar's rows of ``commands(for:in:)`` for `text`,
    /// with the starts on tasks that `text` names put in: on own tasks, and
    /// on the `open` issues of the trackers that give them all, see
    /// ``OpenIssueList``. Only the command bar reads them, so a command from
    /// outside never starts a block on a task.
    ///
    /// The words after a workspace's name and an optional length, as
    /// ``commands(for:in:)`` reads them, name a task. Without a length the
    /// start is of the workspace's default length. The candidates are the
    /// open tasks of the workspace's projects that are offered, see
    /// ``ProjectRoster/offered(in:)``: own tasks, in their order, each
    /// project's by title, then the `open` issues. A task matches when its
    /// whole reference, or an open issue's number, is the text, or its title
    /// holds it, without regard to case: up to ``taskStartLimit`` starts, one
    /// per match, those by reference first. Each workspace that is not
    /// archived takes the first reading with a match, the longest name first,
    /// and for one name a length of two words, then one, then none.
    ///
    /// A text that is all a length names no task, with one exception: a bare
    /// number after a length, as in `2h 42`, is `T-42` too, in a workspace
    /// with no Jira project, whose issue it would be. That start follows the
    /// block of 2 h 42 min, and leads it from 60 on, as a Jira key does.
    ///
    /// When `rows` start the same workspace and length on a typed key that
    /// fits a project, the task starts follow that start, before its start
    /// without the issue. On a refused key they come before that start
    /// instead, so Return takes a task's start and the refused one follows,
    /// unless the key is the open issue's own.
    /// Otherwise they come last, followed by that start without the issue.
    /// From a task's start ⌘ Return takes that start without the issue, see
    /// ``commandReturnRow(in:selected:)``. Each asks first while its
    /// workspace is off in `dayOff`, as every start does.
    static func addingTaskStarts(
        for text: String, in workspaces: [Workspace], open: [OpenIssues.Entry] = [], to rows: [BarResult],
        dayOff: DayOff? = nil,
    ) -> [BarResult] {
        let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 1 else { return rows }
        var rows = rows
        for workspace in workspaces where !workspace.isArchived {
            let candidates = BarTask.candidates(in: workspace, open: open)
            guard !candidates.isEmpty, let reading = BarTask.reading(of: words, for: workspace, among: candidates)
            else { continue }
            let minutes = reading.minutes
            let starts = reading.issues.map { start(workspace, minutes: minutes, issue: $0, dayOff: dayOff) }
            let length = minutes ?? workspace.defaultBlockMinutes
            let keyed = rows.indices.dropFirst().first { index in
                guard case .startWithoutIssue(workspace, length) = rows[index].action,
                      case .start(workspace, length, _?) = rows[index - 1].action
                else { return false }
                return true
            }
            if let keyed {
                // A key that fits keeps its place first, a refused one gives it to the tasks.
                let isRefused = rows[keyed - 1].issue?.refusal != nil
                rows.insert(contentsOf: starts, at: isRefused ? keyed - 1 : keyed)
                if isRefused, reading.isNumber {
                    // The same key, read as an open issue's.
                    rows.remove(at: keyed - 1 + starts.count)
                }
                continue
            }
            let added = starts + [startWithoutIssue(workspace, minutes: minutes, dayOff: dayOff)]
            // The block whose length holds the number too, as `2h 412`.
            let whole = reading.leadsLength ? rows.firstIndex { result in
                guard case .start(workspace, _, nil) = result.action else { return false }
                return true
            } : nil
            rows.insert(contentsOf: added, at: whole ?? rows.count)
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
}

private extension BarResult {
    /// The issue a start is on, or `nil` for none and for any other row.
    var issue: BarIssue? {
        guard case let .start(_, _, issue) = action else { return nil }
        return issue
    }
}

/// A task the command bar can start a block on in a workspace: an own task,
/// or an open issue of a tracker that gives them all.
private struct BarTask {
    /// What a start on it names, or why it can't.
    let issue: BarIssue
    /// What names it as a whole: an own task's reference, or an open issue's number.
    let reference: String?
    let title: String
    /// Whether ``reference`` is the number of an open issue.
    let hasNumber: Bool

    /// What the typed words name in a workspace.
    struct Reading {
        /// The typed length, or `nil` for the default.
        let minutes: Int?
        /// What the starts are on, in their order.
        let issues: [BarIssue]
        /// Whether the text was an open issue's number.
        let isNumber: Bool
        /// Whether the start comes before the block whose length the text is as a whole.
        var leadsLength = false
    }

    /// The tasks of `workspace`: the open own tasks of its projects, then
    /// the `open` issues that are where some project of it takes its issues
    /// from. One that two projects share is refused, and so is one that is
    /// elsewhere, which only its number names.
    static func candidates(in workspace: Workspace, open: [OpenIssues.Entry]) -> [Self] {
        let projects = ProjectRoster.offered(in: workspace)
        let own = projects.flatMap(\.openTasks).map {
            Self(issue: .task($0), reference: $0.reference, title: $0.title, hasNumber: false)
        }
        let connected = projects.filter { $0.trackerAccount?.kind.capabilities.contains(.listOpenIssues) == true }
        guard !connected.isEmpty else { return own }
        return own + open.map { entry in
            let inScope = connected.filter { $0.trackerScope != nil && $0.trackerScope == entry.scope }
            // A project with no scope takes issues from everywhere, unless another names the place.
            let fitting = inScope.isEmpty ? connected.filter { $0.trackerScope == nil } : inScope
            let issue: BarIssue = switch fitting.count {
            case 0: .refused(.noProjectForIssue(key: entry.issue.key))
            case 1: .open(entry.issue, project: fitting[0])
            default: .refused(.severalProjectsForIssue(key: entry.issue.key))
            }
            return Self(issue: issue, reference: entry.issue.key, title: entry.issue.title, hasNumber: true)
        }
    }

    /// The typed length and the tasks that `words`, in lower case, name for
    /// `workspace` among its `tasks`, or `nil` when no reading names one.
    static func reading(of words: [String], for workspace: Workspace, among tasks: [Self]) -> Reading? {
        let name = workspace.name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // The name keeps at least one word, and the task too.
        for count in (1 ..< words.count).reversed() {
            let typed = words.prefix(count).joined(separator: " ")
            let rest = Array(words.dropFirst(count))
            guard name.range(of: typed, options: [.anchored, .caseInsensitive]) != nil else { continue }
            let isLength = BarCommand.length(of: rest) != nil
            for lengthCount in [2, 1, 0] where lengthCount < rest.count {
                let minutes = lengthCount == 0 ? nil : BarCommand.length(of: Array(rest.prefix(lengthCount)))
                guard lengthCount == 0 || minutes != nil else { continue }
                let text = rest.dropFirst(lengthCount).joined(separator: " ")
                // A bare number is an issue's only after a length, and where no Jira project would take it.
                let digits = minutes != nil && workspace.trackedJiraProjects.isEmpty ? Int(text) : nil
                let named = tasks.first { $0.isNamed(by: text, digits: digits) }
                let others = isLength ? [] : matching(text, among: tasks)
                let found = (named.map { [$0.issue] } ?? []) + others.filter { $0 != named?.issue }
                if !found.isEmpty {
                    return Reading(
                        minutes: minutes, issues: Array(found.prefix(BarCommand.taskStartLimit)),
                        isNumber: named != nil, leadsLength: isLength && digits.map { $0 >= 60 } == true,
                    )
                }
            }
        }
        return nil
    }

    /// Whether `text`, or the number `digits` it is alone, is the number of this open issue.
    private func isNamed(by text: String, digits: Int?) -> Bool {
        guard hasNumber, let reference else { return false }
        return reference.caseInsensitiveCompare(text) == .orderedSame
            || digits.map { reference.hasSuffix("-\($0)") } == true
    }

    /// The `tasks` that `text` names: by their whole reference, then by a
    /// title that holds it, without regard to case, at most
    /// ``BarCommand/taskStartLimit``. One that is in no project of the
    /// workspace is not among them.
    private static func matching(_ text: String, among tasks: [Self]) -> [BarIssue] {
        let isNamed = { (task: Self) in task.reference?.caseInsensitiveCompare(text) == .orderedSame }
        let byTitle = tasks.filter { task in
            if case .refused(.noProjectForIssue) = task.issue {
                return false
            }
            return !isNamed(task) && task.title.localizedStandardContains(text)
        }
        return (tasks.filter(isNamed) + byTitle).prefix(BarCommand.taskStartLimit).map(\.issue)
    }
}
