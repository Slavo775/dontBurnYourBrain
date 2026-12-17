import Foundation
import SwiftData

/// The time on one own task, as the Tasks page shows it.
///
/// Each number adds up the whole minutes of each entry linked to the task
/// that counts as tracked, see ``SchemaV3/TimeEntry/countsAsTracked``, a
/// running one up to `now`.
public struct OwnTaskTime: Equatable, Sendable {
    /// The time since the week of `now` began, on the calendar's first
    /// weekday in its time zone, as seconds.
    public let thisWeek: TimeInterval
    /// The time of all time, as seconds.
    public let total: TimeInterval
    /// The latest moment of any linked entry: its end, or `now` for a
    /// running one. `nil` for none.
    public let lastWorked: Date?

    /// The time of `entries`, all linked to one task, at `now`, with weeks in `calendar`.
    init(_ entries: [TimeEntry], now: Date, calendar: Calendar) {
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        var thisWeek: TimeInterval = 0
        var total: TimeInterval = 0
        var lastWorked: Date?
        for entry in entries {
            let end = entry.end ?? now
            lastWorked = max(lastWorked ?? end, end)
            guard entry.countsAsTracked else { continue }
            total += Self.wholeMinutes(from: entry.start, to: end)
            thisWeek += Self.wholeMinutes(from: max(entry.start, weekStart), to: end)
        }
        self.thisWeek = thisWeek
        self.total = total
        self.lastWorked = lastWorked
    }

    /// The time on `task` in `context` at `now`, with weeks in `calendar`:
    /// what the confirmation of its deletion names.
    public static func of(
        _ task: OwnTask, in context: ModelContext, now: Date, calendar: Calendar,
    ) throws -> OwnTaskTime {
        try OwnTaskTime(task.links(in: context).compactMap(\.entry), now: now, calendar: calendar)
    }

    private static func wholeMinutes(from start: Date, to end: Date) -> TimeInterval {
        (max(0, end.timeIntervalSince(start)) / 60).rounded(.down) * 60
    }
}

/// The Tasks page: the own tasks of the projects that use them, grouped by
/// workspace, then project, with the time on each, and what a key does
/// with a row.
///
/// It lists the projects that use own tasks, see
/// ``SchemaV16/Project/usesOwnTasks``, and are not archived, in workspaces
/// that are not archived, in the order of Settings, and their tasks by
/// title. A project with no task left by the filter and the search is left
/// out. ↑ and ↓ choose a row as the list does, Return or Space opens it, Delete asks
/// to delete it, and ⌘N makes a new task. A snapshot: read it again after a
/// change.
public struct OwnTaskList {
    /// Which tasks the list shows, by state.
    public enum Filter: Hashable, CaseIterable, Sendable {
        /// The open tasks, where the page starts.
        case open
        /// The done tasks.
        case done
        /// Every task.
        case all

        /// Whether a task in `state` is shown.
        public func passes(_ state: OwnTaskState) -> Bool {
            switch self {
            case .open: state == .open
            case .done: state == .done
            case .all: true
            }
        }
    }

    /// One task's row.
    public struct Row: Identifiable {
        /// The task.
        public let task: OwnTask
        /// The time on it.
        public let time: OwnTaskTime

        /// The task's identifier.
        public var id: UUID {
            task.id
        }
    }

    /// One project's rows.
    public struct ProjectGroup: Identifiable {
        /// The project.
        public let project: Project
        /// Its tasks, by title.
        public let rows: [Row]

        /// The project's identifier.
        public var id: UUID {
            project.id
        }
    }

    /// One workspace's projects.
    public struct WorkspaceGroup: Identifiable {
        /// The workspace.
        public let workspace: Workspace
        /// Its projects with a row, in their order.
        public fileprivate(set) var projects: [ProjectGroup]

        /// The workspace's identifier.
        public var id: UUID {
            workspace.id
        }
    }

    /// Why the list has no row.
    public enum Empty: Sendable {
        /// No project that uses own tasks has a task.
        case noTasks
        /// Tasks exist, and the filter and the search leave none.
        case noMatch
    }

    /// What a key, a click or VoiceOver asks of a row, in the list and in
    /// a task's intervals.
    public enum Intent: Sendable {
        /// Return, Space, a click, or VoiceOver's default action.
        case open
        /// Delete or Fn-Delete.
        case remove
        /// ⌘N.
        case add
    }

    /// What the list does for an ``Intent``.
    public enum Action {
        /// The task's detail opens.
        case open(OwnTask)
        /// The task is deleted once he says so.
        case delete(OwnTask)
        /// The New task sheet opens, its project starting on the one given:
        /// the chosen row's, else the first of ``OwnTaskList/projects``.
        case create(startingIn: Project)
    }

    /// Which tasks it shows.
    public let filter: Filter
    /// The groups, by workspace, then project.
    public let workspaces: [WorkspaceGroup]
    /// Every project that uses own tasks, see ``projects(in:)``: what a new
    /// task's Project offers, shown as "Workspace · Project".
    public let projects: [Project]
    /// The rows in the list's order, across the groups.
    public let rows: [Row]
    /// Why there is no row, or `nil` while there is one.
    public let empty: Empty?

    /// The list of the tasks in `context` that `filter` passes and `search`
    /// finds, see ``matches(_:search:)``, with their time at `now`, with
    /// weeks in `calendar`.
    public init(in context: ModelContext, filter: Filter, search: String, now: Date, calendar: Calendar) throws {
        let projects = try Self.projects(in: context)
        let entries = try Self.entriesByTask(in: context)
        var groups: [WorkspaceGroup] = []
        for project in projects {
            guard let workspace = project.workspace else { continue }
            let rows = (project.ownTasks ?? [])
                .filter { filter.passes($0.state) && Self.matches($0, search: search) }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
                .map { Row(task: $0, time: OwnTaskTime(entries[$0.id] ?? [], now: now, calendar: calendar)) }
            guard !rows.isEmpty else { continue }
            let group = ProjectGroup(project: project, rows: rows)
            if groups.last?.workspace.id == workspace.id {
                groups[groups.count - 1].projects.append(group)
            } else {
                groups.append(WorkspaceGroup(workspace: workspace, projects: [group]))
            }
        }
        self.filter = filter
        self.projects = projects
        workspaces = groups
        rows = groups.flatMap { $0.projects.flatMap(\.rows) }
        empty = if !rows.isEmpty {
            nil
        } else if projects.allSatisfy({ $0.ownTasks?.isEmpty != false }) {
            .noTasks
        } else {
            .noMatch
        }
    }

    /// Whether the window offers the Tasks page: while a project uses own
    /// tasks, see ``projects(in:)``.
    public static func isOffered(in context: ModelContext) throws -> Bool {
        try !projects(in: context).isEmpty
    }

    /// The projects that use own tasks and are not archived, in workspaces
    /// that are not archived, in the order of Settings: by workspace, then
    /// project.
    public static func projects(in context: ModelContext) throws -> [Project] {
        try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.usesOwnTasks && !$0.isArchived }))
            .filter { $0.workspace?.isArchived == false }
            .sorted { first, second in
                guard let one = first.workspace, let other = second.workspace else { return false }
                return one.id == other.id ? first.isListed(before: second) : one.isListed(before: other)
            }
    }

    /// Whether `search` finds `task`: its title or its reference holds it,
    /// in any case. A blank search finds every task.
    public static func matches(_ task: OwnTask, search: String) -> Bool {
        let search = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return search.isEmpty || task.title.localizedStandardContains(search)
            || task.reference?.localizedStandardContains(search) == true
    }

    /// What `intent` does with the row `id`, or `nil` when it does nothing:
    /// Return and Delete with no row chosen. ⌘N works with no row chosen
    /// too, starting on the first project.
    public func action(_ intent: Intent, on id: UUID?) -> Action? {
        let row = rows.first { $0.id == id }
        switch intent {
        case .open:
            return row.map { .open($0.task) }
        case .remove:
            return row.map { .delete($0.task) }
        case .add:
            guard let project = row?.task.project ?? projects.first else { return nil }
            return .create(startingIn: project)
        }
    }

    /// The row chosen once the row `id` leaves the list, as a deletion
    /// does: the next row, else the one before, else none.
    public func chosen(afterRemoving id: UUID?) -> UUID? {
        rows.map(\.id).neighbour(of: id)
    }

    /// The row chosen once the row `id` is marked `state`, done or open
    /// again: the same row while the filter still shows it, otherwise as
    /// ``chosen(afterRemoving:)`` says, as Done does while the filter is Open.
    public func chosen(afterMarking id: UUID, as state: OwnTaskState) -> UUID? {
        filter.passes(state) ? id : chosen(afterRemoving: id)
    }

    /// The row chosen once `task` is made: the new task's.
    public static func chosen(afterCreating task: OwnTask) -> UUID {
        task.id
    }

    /// The filter and the search that show `task`, a new one: as they are
    /// while they show it, otherwise Open for the Done filter and no search
    /// for one that does not find it.
    public static func showing(
        _ task: OwnTask, filter: Filter, search: String,
    ) -> (filter: Filter, search: String) {
        (filter.passes(task.state) ? filter : .open, matches(task, search: search) ? search : "")
    }

    /// The entries linked to an own task, by the task's identifier.
    private static func entriesByTask(in context: ModelContext) throws -> [UUID: [TimeEntry]] {
        let kind: String? = TrackerKind.ownTasks.rawValue
        let links = try context.fetch(FetchDescriptor<IssueLink>(predicate: #Predicate { $0.trackerKindRaw == kind }))
        var entries: [UUID: [TimeEntry]] = [:]
        for link in links {
            guard let entry = link.entry, let id = UUID(uuidString: link.key) else { continue }
            entries[id, default: []].append(entry)
        }
        return entries
    }
}

/// A task's detail: every entry linked to it, by the timer or by hand,
/// newest first, and what a key does with one.
///
/// Return or Space opens an entry's sheet, Delete asks to delete it, and ⌘N adds
/// one, all through ``EntryEditor``'s rules. An entry of the running block
/// takes a note only, so Delete does nothing on it. A snapshot: read it
/// again after a change.
public struct OwnTaskIntervals {
    /// What the detail does for an ``OwnTaskList/Intent``.
    public enum Action {
        /// The entry's sheet opens.
        case edit(TimeEntry)
        /// The entry is deleted once he says so.
        case delete(TimeEntry)
        /// The sheet of a new entry on the task opens.
        case add
    }

    /// The task.
    public let task: OwnTask
    /// Its entries, newest first, each whole, a running one up to `now`.
    public let items: [DayLog.Item]
    /// The time on it.
    public let time: OwnTaskTime
    /// Whether entries can be added to it: its project's time is tracked
    /// and it uses own tasks, see ``Issue/linkable(for:)``. Otherwise the
    /// detail says that the project's time is not tracked.
    public let takesIntervals: Bool

    /// The detail of `task` in `context` at `now`, with weeks in `calendar`.
    public init(_ task: OwnTask, in context: ModelContext, now: Date, calendar: Calendar) throws {
        let entries = try task.links(in: context).compactMap(\.entry).sorted { $0.start > $1.start }
        self.task = task
        items = entries.map { entry in
            DayLog.Item(
                entry: entry, start: entry.start, end: entry.end ?? now, isRunning: entry.end == nil,
                counts: entry.countsAsTracked,
            )
        }
        time = OwnTaskTime(entries, now: now, calendar: calendar)
        takesIntervals = task.issue.linkable(for: task.project) != nil
    }

    /// What `intent` does with the entry `id`, or `nil` when it does
    /// nothing: Return and Delete with no entry chosen, Delete on an entry
    /// of the running block, see ``EntryEditor/isNoteOnly(_:)``, and ⌘N
    /// while the task takes no interval.
    public func action(_ intent: OwnTaskList.Intent, on id: DayLog.Item.ID?) -> Action? {
        let entry = items.first { $0.id == id }?.entry
        switch intent {
        case .open:
            return entry.map { .edit($0) }
        case .remove:
            guard let entry, !EntryEditor.isNoteOnly(entry) else { return nil }
            return .delete(entry)
        case .add:
            return takesIntervals ? .add : nil
        }
    }

    /// The entry chosen once the entry `id` is deleted: the next, else the
    /// one before, else none.
    public func chosen(afterRemoving id: DayLog.Item.ID?) -> DayLog.Item.ID? {
        items.map(\.id).neighbour(of: id)
    }

    /// The entry chosen once `entry` is added: the new one.
    public static func chosen(afterAdding entry: TimeEntry) -> DayLog.Item.ID {
        entry.persistentModelID
    }
}

private extension Array where Element: Equatable {
    /// The element after `element`, else the one before, else `nil`, also
    /// when `element` is not here.
    func neighbour(of element: Element?) -> Element? {
        guard let index = firstIndex(where: { $0 == element }) else { return nil }
        return index + 1 < count ? self[index + 1] : index > 0 ? self[index - 1] : nil
    }
}
