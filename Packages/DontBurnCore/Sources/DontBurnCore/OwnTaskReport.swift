import Foundation
import SwiftData

/// The days Report mode on the Tasks page adds up: a week or a month as
/// History shows it, or whole days he chose, from midnight to midnight in
/// the calendar's time zone.
public struct ReportPeriod: Hashable, Sendable {
    /// How the days were chosen.
    public enum Kind: Hashable, CaseIterable, Sendable {
        /// A week, from the calendar's first weekday.
        case week
        /// A calendar month.
        case month
        /// Whole days from one day through another.
        case custom
    }

    /// The week or the month, or `nil` for days he chose.
    public let range: HistoryRange?
    /// Midnight at the start of the first day.
    public let start: Date
    /// Midnight at the start of the day after the last day.
    public let end: Date

    /// How the days were chosen.
    public var kind: Kind {
        switch range?.span {
        case .week: .week
        case .month: .month
        case nil: .custom
        }
    }

    /// The days as one interval.
    public var interval: DateInterval {
        DateInterval(start: start, end: end)
    }

    /// The week or the month of `range`.
    public init(_ range: HistoryRange) {
        self.range = range
        start = range.start
        end = range.end
    }

    /// The whole days from the day of `from` through the day of `last`. A
    /// `last` before `from` is taken as `from`, so the end never goes before
    /// the start.
    public init(from: Date, through last: Date, calendar: Calendar) {
        let first = calendar.startOfDay(for: from)
        let last = max(first, calendar.startOfDay(for: last))
        range = nil
        start = first
        end = calendar.date(byAdding: .day, value: 1, to: last) ?? last.addingTimeInterval(86400)
    }

    /// The week that holds `now`, where Report mode opens.
    public static func thisWeek(now: Date, calendar: Calendar) -> ReportPeriod {
        ReportPeriod(HistoryRange(.week, containing: now, calendar: calendar))
    }

    /// Midnight at the start of the last day.
    public func lastDay(calendar: Calendar) -> Date {
        max(start, calendar.date(byAdding: .day, value: -1, to: end) ?? start)
    }

    /// The period once he picks `kind`: the week or the month that holds
    /// `now`, as History's switch does, or these same days to change by hand.
    public func switched(to kind: Kind, now: Date, calendar: Calendar) -> ReportPeriod {
        switch kind {
        case .week: ReportPeriod(HistoryRange(.week, containing: now, calendar: calendar))
        case .month: ReportPeriod(HistoryRange(.month, containing: now, calendar: calendar))
        case .custom: ReportPeriod(from: start, through: lastDay(calendar: calendar), calendar: calendar)
        }
    }

    /// The week or the month before, or `nil` for days he chose.
    public func previous(calendar: Calendar) -> ReportPeriod? {
        range.map { ReportPeriod($0.previous(calendar: calendar)) }
    }

    /// The week or the month after, or `nil` for days he chose and while
    /// this one holds `now`, as in History.
    public func next(now: Date, calendar: Calendar) -> ReportPeriod? {
        range?.next(now: now, calendar: calendar).map(ReportPeriod.init)
    }
}

/// Report mode on the Tasks page: the time on each own task in a period,
/// measured and from AI apart, grouped by project with a total per project,
/// and the period's intervals as a CSV file.
///
/// It reads the tasks of every project that uses own tasks, see
/// ``SchemaV16/Project/usesOwnTasks``, archived or not, and keeps those with
/// time in the period, see ``OwnTaskPart``: an entry's parts on the period's
/// days, cut at its edges and at `now`, and the AI time of its days. A task
/// that was deleted, and a project that no longer uses own tasks, have no
/// row. Projects and their tasks are sorted by total time, most first, and
/// projects that are archived, or whose workspace is, come after the
/// others. Return, Space or a click opens a row's task. A snapshot: read it
/// again after a change.
public struct OwnTaskReport {
    /// One task's row.
    public struct Row: Identifiable {
        /// The task.
        public let task: OwnTask
        /// Its time in the period.
        public let time: TaskTally
        /// Its parts in the period, earliest first: the CSV file's rows.
        public let parts: [OwnTaskPart]

        /// The task's identifier.
        public var id: UUID {
            task.id
        }
    }

    /// One project's rows.
    public struct ProjectGroup: Identifiable {
        /// The project.
        public let project: Project
        /// The time of its rows.
        public let time: TaskTally
        /// Its tasks with time, by total time, most first, then by title.
        public let rows: [Row]

        /// The project's identifier.
        public var id: UUID {
            project.id
        }
    }

    /// The CSV file's columns, in order.
    public static let columns = [
        "day", "start", "end", "workspace", "project", "reference", "task", "note", "minutes", "source",
    ]

    /// The days it adds up.
    public let period: ReportPeriod
    /// The projects with a row, in the report's order.
    public let groups: [ProjectGroup]
    /// The rows in the report's order, across the groups.
    public let rows: [Row]
    /// The time of every row.
    public let total: TaskTally
    /// The workspaces the filter offers: those with a task the state filter
    /// passes with time in the period, active ones in their order, then
    /// archived ones.
    public let workspaces: [Workspace]
    /// The projects the filter offers: those of ``workspaces``, or of the
    /// chosen one, in the same order.
    public let projects: [Project]
    /// The workspace shown, or `nil` for all.
    public let workspace: Workspace?
    /// The project shown, or `nil` for all.
    public let project: Project?

    /// The report of `period` in `context` at `now`, with days in
    /// `calendar`: the tasks `filter` passes, in the workspace and the
    /// project of the identifiers given. An identifier the filter does not
    /// offer, or `nil`, shows all.
    public init(
        in context: ModelContext, period: ReportPeriod, filter: OwnTaskList.Filter, workspace workspaceID: UUID?,
        project projectID: UUID?, now: Date, calendar: Calendar,
    ) throws {
        let entries = try OwnTaskList.entriesByTask(in: context)
        let accepted = try OwnTaskList.acceptedByTask(in: context)
        let all = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.usesOwnTasks }))
            .filter { $0.workspace != nil }
            .sorted(by: Self.isListed)
            .flatMap { $0.ownTasks ?? [] }
            .filter { filter.passes($0.state) }
            .compactMap { task -> Row? in
                let parts = OwnTaskPart.parts(
                    of: entries[task.id] ?? [], accepted[task.id] ?? [], in: period.interval, now: now,
                    calendar: calendar,
                )
                return parts.isEmpty ? nil : Row(task: task, time: TaskTally(parts), parts: parts)
            }
        let offered = all.compactMap(\.task.project).reduce(into: [Project]()) { found, project in
            if !found.contains(where: { $0 === project }) {
                found.append(project)
            }
        }
        let workspaces = offered.compactMap(\.workspace).reduce(into: [Workspace]()) { found, workspace in
            if !found.contains(where: { $0 === workspace }) {
                found.append(workspace)
            }
        }
        let workspace = workspaces.first { $0.id == workspaceID }
        let projects = offered.filter { workspace == nil || $0.workspace === workspace }
        let project = projects.first { $0.id == projectID }
        let shown = all.filter { row in
            if let project {
                return row.task.project === project
            }
            return workspace.map { $0 === row.task.project?.workspace } ?? true
        }
        self.workspaces = workspaces
        self.workspace = workspace
        self.projects = projects
        self.project = project
        self.period = period
        groups = Self.grouped(shown)
        rows = groups.flatMap(\.rows)
        total = groups.reduce(into: TaskTally()) { $0.add($1.time) }
    }

    /// What `intent` does with the row `id`: Return, Space or a click opens
    /// its task. Nothing else does anything here, nor a key with no row.
    public func action(_ intent: OwnTaskList.Intent, on id: UUID?) -> OwnTaskList.Action? {
        guard intent == .open else { return nil }
        return rows.first { $0.id == id }.map { .open($0.task) }
    }

    /// The shown rows' parts as CSV text, one row per part, earliest first,
    /// with the day and the times in `timeZone`, as History's file writes
    /// them, see ``EntryExport/csv(_:timeZone:)``.
    ///
    /// An entry that crosses midnight is a row per day, each cut to its day
    /// and to the period, so the minutes add up to the report's numbers.
    /// The workspace and project are the task's, and the reference and the
    /// title its current ones. The part of a running entry that reaches
    /// `now` has an empty end and empty minutes. AI time has its start, an
    /// empty end and an empty note. Source is `timer`, `by hand`, `calendar`
    /// or `AI`.
    public func csv(timeZone: TimeZone) -> String {
        let (day, time) = (EntryExport.dayFormat(timeZone), EntryExport.timeFormat(timeZone))
        let lines: [(task: OwnTask, part: OwnTaskPart)] = rows.flatMap { row in row.parts.map { (row.task, $0) } }
        return EntryExport.document(Self.columns, lines
            .sorted { $0.part.start < $1.part.start }
            .map { Self.fields(of: $0.part, on: $0.task, day: day, time: time) })
    }

    /// The CSV file's fields of `part`, on `task`, its dates written as
    /// `day` and `time` write them.
    private static func fields(
        of part: OwnTaskPart, on task: OwnTask, day: Date.ISO8601FormatStyle, time: Date.ISO8601FormatStyle,
    ) -> [String] {
        let end = part.isRunning ? nil : part.end
        let names = [
            task.project?.workspace?.name ?? "", task.project?.name ?? "", task.reference ?? "", task.title, part.note,
        ]
        return [part.day.formatted(day), part.start.formatted(time), end?.formatted(time) ?? ""]
            + names.map(EntryExport.text)
            + [part.isRunning ? "" : String(Int(part.length / 60)), part.source.rawValue]
    }

    /// `rows` by project, with their totals, in the report's order.
    private static func grouped(_ rows: [Row]) -> [ProjectGroup] {
        Dictionary(grouping: rows) { $0.task.project?.id }
            .compactMap { _, rows -> ProjectGroup? in
                guard let project = rows.first?.task.project else { return nil }
                let sorted = rows.sorted(by: isListed)
                return ProjectGroup(
                    project: project, time: sorted.reduce(into: TaskTally()) { $0.add($1.time) }, rows: sorted,
                )
            }
            .sorted(by: isListed)
    }

    /// Whether `one` comes before `other` in a project: by total time, most
    /// first, then by title.
    private static func isListed(_ one: Row, before other: Row) -> Bool {
        guard one.time.total == other.time.total else { return one.time.total > other.time.total }
        return one.task.title.localizedStandardCompare(other.task.title) == .orderedAscending
    }

    /// Whether `one` comes before `other` in the report: archived after the
    /// others, then by total time, most first, then in Settings' order.
    private static func isListed(_ one: ProjectGroup, before other: ProjectGroup) -> Bool {
        let (oneArchived, otherArchived) = (isArchived(one.project), isArchived(other.project))
        guard oneArchived == otherArchived else { return otherArchived }
        guard one.time.total == other.time.total else { return one.time.total > other.time.total }
        return isListed(one.project, before: other.project)
    }

    /// Whether `project` or its workspace is archived.
    private static func isArchived(_ project: Project) -> Bool {
        project.isArchived || project.workspace?.isArchived == true
    }

    /// Whether `one` comes before `other` in Settings' order: by workspace,
    /// active ones first, then by project.
    private static func isListed(_ one: Project, before other: Project) -> Bool {
        guard let first = one.workspace, let second = other.workspace else { return false }
        return first === second ? one.isListed(before: other) : first.isListed(before: second)
    }
}
