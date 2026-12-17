import Foundation
import SwiftData

/// Why a change to an entry was refused. Nothing was changed.
public enum EntryChangeError: Error, Equatable, Sendable {
    /// No workspace was chosen.
    case noWorkspace
    /// The end is not after the start.
    case endNotAfterStart
    /// The entry would end after now.
    case inFuture
    /// The entry would overlap another one, which runs from `start` to `end`.
    /// A running entry's `end` is the moment of the check.
    case overlaps(start: Date, end: Date)
    /// The entry belongs to the running block, so only its note may change
    /// and it may not be deleted until the block ends.
    case runningBlock
    /// The split time does not leave at least a whole minute on each side.
    case splitNotInside
    /// A meeting entry would have no note, see ``Swift/String/isMeetingNote``.
    case meetingWithoutNote
    /// The entry names an own task, which belongs to its project, so it
    /// cannot move to another workspace while it names one.
    case taskStaysInProject
}

/// The fields of an entry as the edit form holds them.
public struct EntryDraft {
    /// When the entry starts.
    public var start: Date
    /// When the entry ends.
    public var end: Date
    /// The entry's workspace.
    public var workspace: Workspace?
    /// What the time was spent on.
    public var kind: TimeEntryKind
    /// A free note.
    public var note: String
    /// The issue the entry is for, or `nil` for none.
    public var issue: Issue?

    /// A draft with the given fields.
    public init(
        start: Date, end: Date, workspace: Workspace?, kind: TimeEntryKind = .work, note: String = "",
        issue: Issue? = nil,
    ) {
        self.start = start
        self.end = end
        self.workspace = workspace
        self.kind = kind
        self.note = note
        self.issue = issue
    }

    /// A draft holding `entry` as stored. A running entry's end is `now`.
    public init(_ entry: TimeEntry, now: Date) {
        self.init(
            start: entry.start, end: entry.end ?? now, workspace: entry.workspace, kind: entry.kind, note: entry.note,
            issue: entry.issueLink?.issue,
        )
    }

    /// Whether it is a meeting with no note, which a meeting needs, see
    /// ``Swift/String/isMeetingNote``.
    var lacksMeetingNote: Bool {
        kind == .meeting && !note.isMeetingNote
    }

    /// Whether saving this draft over `entry` moves it to another workspace.
    public func movesWorkspace(of entry: TimeEntry) -> Bool {
        entry.workspace?.id != workspace?.id
    }

    /// The draft's length in whole minutes, rounded down, as seconds, as a
    /// list shows it. Setting it moves the end, so the start stays.
    public var length: TimeInterval {
        get { (max(0, end.timeIntervalSince(start)) / 60).rounded(.down) * 60 }
        set { end = start.addingTimeInterval(max(0, newValue)) }
    }

    /// The project an entry names once this draft is saved over `entry`:
    /// its own, unless the draft moves it to another workspace, which a
    /// project cannot follow since it names one workspace. `nil` for a new
    /// entry, with `entry` `nil`, which names none.
    public func project(savedOver entry: TimeEntry?) -> Project? {
        guard let entry, !movesWorkspace(of: entry) else { return nil }
        return entry.project
    }
}

/// Corrects, adds, splits and deletes entries by hand, under the timer engine's rules
/// for intervals: the end is after the start, nothing lies in the future, and
/// no two entries overlap.
///
/// An entry of the running block takes a note only, and cannot be deleted,
/// because ``TimerEngine`` derives the block's end from the gaps between its
/// entries. Once the block has ended its entries are free to change. A manual
/// entry never belongs to a block. Every operation settles the timer at `now`
/// first, checks before it changes anything, and saves the context.
public struct EntryEditor {
    private let context: ModelContext

    /// An editor working on the entries in `context`.
    public init(context: ModelContext) {
        self.context = context
    }

    /// Whether only the note of `entry` may change: while it runs, or while
    /// its block runs. Call it after ``TimerEngine/settle(at:)``.
    public static func isNoteOnly(_ entry: TimeEntry) -> Bool {
        entry.end == nil || entry.block?.state == .running
    }

    /// The kinds the form offers: work and break, and the entry's own kind when it is another, such as a meeting.
    public static func kindChoices(keeping kind: TimeEntryKind?) -> [TimeEntryKind] {
        let offered: [TimeEntryKind] = [.work, .break]
        guard let kind, !offered.contains(kind) else { return offered }
        return offered + [kind]
    }

    /// The workspaces the form offers: the `active` ones, and `current` at the end when it is archived.
    public static func workspaceChoices(active: [Workspace], keeping current: Workspace?) -> [Workspace] {
        guard let current, !active.contains(where: { $0.id == current.id }) else { return active }
        return active + [current]
    }

    /// Adds a manual entry from `draft` and returns it. It names no project,
    /// so its issue is kept as typed by hand, see ``Issue/linkable(for:)``,
    /// and keeps the note as ``Swift/String/savedNote`` says.
    @discardableResult
    public func add(_ draft: EntryDraft, at now: Date) throws -> TimeEntry {
        try TimerEngine(context: context).settle(at: now)
        try check(draft, replacing: nil, at: now)
        let entry = TimeEntry(
            workspace: draft.workspace, start: draft.start, end: draft.end, kind: draft.kind, source: .manual,
            note: draft.note.savedNote,
        )
        try entry.link(fitting: draft.issue)
        context.insert(entry)
        try context.save()
        return entry
    }

    /// Adds a manual entry from `draft` on `task` and returns it: of work, in
    /// the task's project and workspace, linking the task, whatever the
    /// draft's workspace, kind and issue. Its note is kept as
    /// ``Swift/String/savedNote`` says.
    ///
    /// Throws as ``add(_:at:)`` does, and before changing anything a
    /// ``ProjectAssignmentError`` for a project whose time is not tracked,
    /// or an ``IssueLinkError`` for a project that does not use own tasks,
    /// see ``Issue/linkable(for:)``. A task with no project or workspace,
    /// which its project's deletion would have deleted, has no workspace.
    @discardableResult
    public func add(_ draft: EntryDraft, on task: OwnTask, at now: Date) throws -> TimeEntry {
        try TimerEngine(context: context).settle(at: now)
        var draft = draft
        draft.workspace = task.project?.workspace
        draft.kind = .work
        draft.issue = task.issue
        guard let project = task.project, let workspace = draft.workspace else { throw EntryChangeError.noWorkspace }
        try project.checkAssignable(to: workspace)
        try task.issue.checkLinkable(for: project)
        try check(draft, replacing: nil, at: now)
        let entry = TimeEntry(
            workspace: workspace, start: draft.start, end: draft.end, source: .manual, note: draft.note.savedNote,
        )
        context.insert(entry)
        try entry.assign(project)
        try entry.link(fitting: task.issue)
        try context.save()
        return entry
    }

    /// Changes `entry` to `draft`. An entry of the running block takes only the note.
    ///
    /// A changed issue is linked as the entry's project takes it, see
    /// ``Issue/linkable(for:)``. A move to another workspace clears the
    /// project, and the issue then stays as typed by hand. An issue left as
    /// it was is kept as it was linked. A changed note is kept as
    /// ``Swift/String/savedNote`` says, and one left as it was stays as it
    /// is, over several lines too. A meeting with no note is refused, in the
    /// running block too, see ``EntryChangeError/meetingWithoutNote``. An
    /// entry that would name an own task in another workspace is refused,
    /// see ``EntryChangeError/taskStaysInProject``.
    public func update(_ entry: TimeEntry, to draft: EntryDraft, at now: Date) throws {
        try TimerEngine(context: context).settle(at: now)
        let movesWorkspace = draft.movesWorkspace(of: entry)
        if Self.isNoteOnly(entry) {
            let unchanged = draft.start == entry.start && draft.kind == entry.kind && !movesWorkspace
                && (entry.end == nil || draft.end == entry.end) && draft.issue == entry.issueLink?.issue
            guard unchanged else { throw EntryChangeError.runningBlock }
            guard !draft.lacksMeetingNote else { throw EntryChangeError.meetingWithoutNote }
            entry.keep(note: draft.note)
            try context.save()
            return
        }
        try check(draft, replacing: entry, at: now)
        guard !movesWorkspace || draft.issue?.trackerKind != .ownTasks else {
            throw EntryChangeError.taskStaysInProject
        }
        let relinks = movesWorkspace || draft.issue != entry.issueLink?.issue
        let project = draft.project(savedOver: entry)
        if relinks {
            try draft.issue?.checkLinkable(for: project)
        }
        entry.start = draft.start
        entry.end = draft.end
        entry.kind = draft.kind
        entry.keep(note: draft.note)
        if movesWorkspace {
            entry.workspace = draft.workspace
            entry.project = nil
        }
        if relinks {
            try entry.link(fitting: draft.issue)
        }
        try context.save()
    }

    /// Deletes `entry`. Refused for an entry of the running block.
    public func delete(_ entry: TimeEntry, at now: Date) throws {
        try TimerEngine(context: context).settle(at: now)
        guard !Self.isNoteOnly(entry) else { throw EntryChangeError.runningBlock }
        context.delete(entry)
        try context.save()
    }

    /// Splits `entry` at the clock minute of `time` into two entries that
    /// together cover exactly the old one, and returns the second.
    ///
    /// The cut lies in the chosen clock minute, a whole number of minutes
    /// from one end, so no minute is lost from the totals: the whole minutes
    /// of the halves add up to the old entry's, and each day keeps its total.
    ///
    /// - On the start's day it counts from the start: an entry from 9:00:30
    ///   to 10:29:50, split at 9:45, is cut at 9:45:30, which gives 45 + 44.
    /// - On a later day it counts back from the end: an entry from 23:00:30
    ///   to 1:00:20, split at 0:30, is cut at 0:30:20, which gives 89 + 30
    ///   and leaves the days at 59 and 60. Counted from the start, the cut
    ///   would leave the first half's part after midnight a few seconds
    ///   short of a minute, and the later day would lose one.
    ///
    /// An entry on whole minutes is cut at the chosen minute itself.
    ///
    /// Both keep the workspace, project, issue, kind, note, source, block and
    /// meeting's key, so each can then be changed on its own, and the meeting
    /// stays taken while either is left. Refused for an entry that runs or whose
    /// block runs, for a minute outside ``splitTimes(for:calendar:)``, and for
    /// anything ``check(_:replacing:at:)`` refuses in either half.
    @discardableResult
    public func split(_ entry: TimeEntry, at time: Date, now: Date, calendar: Calendar) throws -> TimeEntry {
        try TimerEngine(context: context).settle(at: now)
        guard !Self.isNoteOnly(entry), let end = entry.end else { throw EntryChangeError.runningBlock }
        guard let cut = Self.cut(of: entry, end: end, at: Self.clockMinute(of: time, calendar), calendar: calendar)
        else { throw EntryChangeError.splitNotInside }
        let draft = EntryDraft(entry, now: now)
        var first = draft
        first.end = cut
        var second = draft
        second.start = cut
        try check(first, replacing: entry, at: now)
        try check(second, replacing: entry, at: now)
        let rest = TimeEntry(
            workspace: entry.workspace, start: cut, end: end, kind: entry.kind, source: entry.source,
            block: entry.block, note: entry.note,
        )
        // Not through `assign(_:)`: a half keeps the project even when it is no longer tracked.
        rest.project = entry.project
        // Nor through `link(_:from:)`: a half keeps the issue as it was linked.
        rest.issueLink = entry.issueLink?.copied()
        rest.calendarEventKey = entry.calendarEventKey
        entry.end = cut
        context.insert(rest)
        try context.save()
        return rest
    }

    /// The clock minutes `entry` can be split at, each leaving a whole
    /// minute on both sides as ``split(_:at:now:calendar:)`` cuts, or `nil`
    /// when it runs or is shorter than two whole minutes.
    ///
    /// An entry from 9:00:30 to 10:29:50, 89 whole minutes, offers 9:01 to
    /// 10:28. One from 23:59:30 to 0:03:10 offers 0:01 to 0:02, because 0:00
    /// would cut at 0:00:10 and leave the first half 40 seconds.
    public static func splitTimes(for entry: TimeEntry, calendar: Calendar) -> ClosedRange<Date>? {
        guard let end = entry.end else { return nil }
        let isOffered = { (minute: Date) in cut(of: entry, end: end, at: minute, calendar: calendar) != nil }
        // The minutes that give a cut form one run. It starts one or two
        // minutes after the start's own minute and ends one or two before the
        // end's own, because a cut lies up to 59 seconds into its minute.
        let startMinute = clockMinute(of: entry.start, calendar)
        let endMinute = clockMinute(of: end, calendar)
        guard let first = [60.0, 120].map(startMinute.addingTimeInterval).first(where: isOffered),
              let last = [-60.0, -120].map(endMinute.addingTimeInterval).first(where: isOffered),
              first <= last
        else { return nil }
        return first ... last
    }

    /// Where a split at the clock minute `minute` cuts `entry`, which ends at
    /// `end`, or `nil` when a half would be shorter than a minute.
    ///
    /// On the start's day the cut lies as many whole minutes after the start
    /// as `minute` lies after the start's own minute. On any other day it
    /// lies as many whole minutes before the end as `minute` lies before the
    /// end's own minute.
    private static func cut(of entry: TimeEntry, end: Date, at minute: Date, calendar: Calendar) -> Date? {
        let cut = if calendar.isDate(minute, inSameDayAs: entry.start) {
            entry.start.addingTimeInterval(minute.timeIntervalSince(clockMinute(of: entry.start, calendar)))
        } else {
            end.addingTimeInterval(-clockMinute(of: end, calendar).timeIntervalSince(minute))
        }
        return cut.timeIntervalSince(entry.start) >= 60 && end.timeIntervalSince(cut) >= 60 ? cut : nil
    }

    /// `date` rounded down to its minute.
    private static func clockMinute(of date: Date, _ calendar: Calendar) -> Date {
        calendar.dateInterval(of: .minute, for: date)?.start ?? date
    }

    /// Throws the first rule `draft` breaks, with `entry` itself left out of the overlap check.
    ///
    /// A running entry counts as running up to `now`. An entry of no length
    /// overlaps nothing. A meeting needs a note, so one with none, such as
    /// an old one, is saved only once it has one.
    public func check(_ draft: EntryDraft, replacing entry: TimeEntry?, at now: Date) throws {
        guard draft.workspace != nil else { throw EntryChangeError.noWorkspace }
        guard draft.end > draft.start else { throw EntryChangeError.endNotAfterStart }
        guard draft.end <= now else { throw EntryChangeError.inFuture }
        if let other = try firstOverlap(from: draft.start, to: draft.end, excluding: entry, at: now) {
            throw EntryChangeError.overlaps(start: other.start, end: other.end)
        }
        guard !draft.lacksMeetingNote else { throw EntryChangeError.meetingWithoutNote }
    }

    /// The latest stretch of `minutes` that ends on a whole minute, no later
    /// than `end` and `now`, and overlaps no entry, or `nil` when a hundred
    /// steps back find none. The default for a new entry.
    ///
    /// Each step that hits an entry moves the end back to that entry's
    /// start, so a running block pushes the stretch to before its first entry.
    public func latestFreeStretch(
        minutes: Int, endingBy end: Date, at now: Date, calendar: Calendar,
    ) throws -> DateInterval? {
        var end = min(end, now)
        for _ in 0 ..< 100 {
            end = calendar.dateInterval(of: .minute, for: end)?.start ?? end
            let start = end.addingTimeInterval(-TimeInterval(minutes) * 60)
            guard let other = try firstOverlap(from: start, to: end, excluding: nil, at: now) else {
                return DateInterval(start: start, end: end)
            }
            end = other.start
        }
        return nil
    }

    /// The earliest-starting entry other than `entry` that overlaps `start` to
    /// `end`, with a running one's end at `now`.
    private func firstOverlap(
        from start: Date, to end: Date, excluding entry: TimeEntry?, at now: Date,
    ) throws -> (start: Date, end: Date)? {
        let candidates = try context.fetch(FetchDescriptor<TimeEntry>(
            predicate: #Predicate { other in
                if let otherEnd = other.end {
                    other.start < end && otherEnd > start
                } else {
                    other.start < end
                }
            },
            sortBy: [SortDescriptor(\.start)],
        ))
        for other in candidates where other.persistentModelID != entry?.persistentModelID {
            let otherEnd = other.end ?? max(now, other.start)
            if other.start < otherEnd, other.start < end, otherEnd > start {
                return (other.start, otherEnd)
            }
        }
        return nil
    }
}

private extension TimeEntry {
    /// Keeps `note`, as ``Swift/String/savedNote`` says, when it changed.
    func keep(note: String) {
        if note != self.note {
            self.note = note.savedNote
        }
    }
}
