import Foundation
import SwiftData

// Meetings that become meeting entries, only when he says so: in the panel's
// question, with "Add as meeting" in Today, or in the question about time
// away. Every meeting entry has a note, the meeting's title or what he typed
// in its place: shown, sent as the worklog's comment once he confirmed it,
// never logged.

/// Why a meeting did not become meeting entries, or a meeting slot. Nothing
/// changed but settling.
public enum MeetingEntryError: Error, Equatable, Sendable {
    /// The meeting is not over yet.
    case notOver
    /// An entry carries the meeting already.
    case taken
    /// Some of its time holds no entry, and there is no workspace for it.
    case noWorkspace
    /// The meeting has started, so it can no longer be counted toward a
    /// workspace's plan, see ``TimerEngine/count(_:for:at:)``.
    case started
    /// The meeting's note is blank once saved, see ``Swift/String/isMeetingNote``,
    /// and a meeting entry needs one.
    case blankNote
}

public extension TimerEngine {
    /// The shortest piece, in seconds, that taking a meeting leaves as an
    /// entry of its own, as a split by hand keeps at least a minute. A
    /// shorter piece of work outside the meeting joins the meeting entry,
    /// shorter work inside it stays work, and a shorter stretch with no
    /// entry stays empty. A piece after the meeting is measured once its cut
    /// lies on a whole minute after the work's start. See ``take(_:in:issue:note:at:)``.
    internal static let shortestPieceSeconds: TimeInterval = 60

    /// Whether `meeting` can become meeting entries at `now`: it is over, no
    /// entry carries it, and some of its time is a block's work or holds no
    /// entry, either for at least ``shortestPieceSeconds``. Today marks such
    /// a meeting as not tracked. Call it after ``settle(at:)``.
    ///
    /// Pass only a meeting that counts, such as one of ``MeetingDay/meetings``.
    /// One whose whole time is meeting entries, breaks, entries typed by
    /// hand, or a block's work or stretches with no entry each shorter than
    /// that, is not offered.
    func offers(_ meeting: CalendarEvent, at now: Date) throws -> Bool {
        guard meeting.end <= now, try !isTaken(meeting) else { return false }
        let time = try time(of: meeting, at: now)
        return !time.work.isEmpty || !time.empty.isEmpty
    }

    /// Whether an entry carries `meeting`'s ``CalendarEvent/key``, so it was
    /// taken, wherever the meeting has moved since. One with no key counts
    /// as taken, since nothing could tell.
    func isTaken(_ meeting: CalendarEvent) throws -> Bool {
        guard !meeting.key.isEmpty else { return true }
        let key: String? = meeting.key
        return try context.fetchCount(FetchDescriptor<TimeEntry>(
            predicate: #Predicate { $0.calendarEventKey == key },
        )) > 0
    }

    /// The meeting the question about `away` names, among those of `day`:
    /// the first that overlaps it, counts, see ``TimeOffDay/counts(_:)``,
    /// where time off he worked anyway counts, and that no entry carries yet. `nil` with none, and the question asks
    /// as before.
    func meeting(during away: TimeAway, in day: MeetingDay?) throws -> CalendarEvent? {
        guard let day else { return nil }
        let overlapping = day.meetings.filter { $0.start < away.end && $0.end > away.start }
        guard !overlapping.isEmpty else { return nil }
        let timeOff = try TimeOffDay(day, in: context).withoutWorkedAnyway
        return try overlapping.first { try timeOff.counts($0) && !isTaken($0) }
    }

    /// Settles at `now`, then makes the whole of `meeting` meeting entries,
    /// in the workspace `workspaceID` names, or none, with `issue`, the issue
    /// its calendar names for its month, see
    /// ``CalendarChoices/step(logging:in:calendar:)``, or the one he chose
    /// in the form "Add as meeting", or none, and with `note`, or the
    /// meeting's title with `nil`.
    ///
    /// A block's work inside its hours becomes a meeting entry inside that
    /// block, and the work before and after it stays, so the block's end does
    /// not move and a running entry runs on after it. Each cut lies a whole
    /// number of minutes after the work's start, the one nearest the
    /// meeting's edge with a half minute rounding later, so the rows Today
    /// rounds down add up to the same totals as before, and a meeting inside
    /// the work keeps its length. A work entry inside its
    /// hours for less than ``shortestPieceSeconds`` is not split and stays
    /// work, so it leaves no meeting entry that short. A piece of done work
    /// before or after the meeting shorter than ``shortestPieceSeconds`` is
    /// not kept on its own but joins the meeting entry, so no time is lost
    /// and no sliver is left. The running entry's work after the meeting is
    /// never joined. In a block of that workspace, or with none, the entry
    /// keeps the block's project and the work's issue. In another, it has
    /// neither. Time that holds no entry for at least
    /// ``shortestPieceSeconds`` becomes a meeting entry with no block, in that
    /// workspace, or with none in the workspace of the first block whose
    /// work during the meeting is taken. A shorter such stretch stays empty.
    /// Every meeting entry, inside a block of any workspace or with none,
    /// takes `issue` and its project in that workspace instead, while
    /// ``meetingsLink(_:in:)`` finds them, and the work before and after it
    /// keeps the block's issue.
    /// Breaks, entries typed by hand and other meeting entries stay as they
    /// are. Each entry made has the source calendar, the note as
    /// ``Swift/String/savedNote`` gives it, and the meeting's key, so it is
    /// never offered again.
    ///
    /// Throws ``MeetingEntryError/blankNote`` and changes nothing when the
    /// note is blank, see ``Swift/String/isMeetingNote``. Throws
    /// ``MeetingEntryError`` and changes nothing but settling when the
    /// meeting is not over at `now`, was taken, or has time with no entry and
    /// no workspace for it.
    func take(
        _ meeting: CalendarEvent, in workspaceID: UUID?, issue: MeetingsIssue? = nil, note: String? = nil,
        at now: Date,
    ) throws {
        let note = (note ?? meeting.title).savedNote
        guard note.isMeetingNote else { throw MeetingEntryError.blankNote }
        try settle(at: now)
        guard meeting.end <= now else { throw MeetingEntryError.notOver }
        guard try !isTaken(meeting) else { throw MeetingEntryError.taken }
        let workspace = try workspace(withID: workspaceID)
        let link = try meetingsLink(issue, in: workspace)
        let time = try time(of: meeting, at: now)
        let emptyWorkspace = workspace ?? time.work.first?.block?.workspace
        guard time.empty.isEmpty || emptyWorkspace != nil else { throw MeetingEntryError.noWorkspace }
        for entry in time.work {
            let part = try split(entry, for: meeting, in: workspace, link: link, at: now)
            part?.note = note
        }
        for stretch in time.empty {
            let entry = TimeEntry(
                workspace: emptyWorkspace, start: stretch.start, end: stretch.end, kind: .meeting, source: .calendar,
                note: note,
            )
            entry.calendarEventKey = meeting.key
            context.insert(entry)
            if let link {
                try give(entry, link)
            }
        }
        try context.save()
    }

    /// Whether the panel may ask about `meeting` at `now`: it is over, no
    /// entry carries it, and a block's work ran during it for at least
    /// ``shortestPieceSeconds``. Call it after ``settle(at:)``.
    internal func isWorked(_ meeting: CalendarEvent, at now: Date) throws -> Bool {
        guard meeting.end <= now, try !isTaken(meeting) else { return false }
        return try !time(of: meeting, at: now).work.isEmpty
    }

    /// The issue the form "Add as meeting" opens with for `meeting`, added
    /// in the workspace `workspaceID` at `now`, as an entry there names it,
    /// or `nil` for none, so the form offers "Choose an issue…".
    ///
    /// It is `calendarIssue`, the one its calendar names for its month, see
    /// ``CalendarChoices/step(logging:in:calendar:)``. Without one, or when
    /// ``meetingsLink(_:in:)`` cannot name it, it is the issue and project
    /// that every piece of a block's work during the meeting shares, when
    /// each lies in a block of that workspace, and none otherwise, such as
    /// with no work during it, with two issues or in another workspace. With
    /// no Issue row in the form, `isShown` false, as with no tracker that
    /// keeps time, it is the calendar's alone, which Add then passes unseen.
    func preselectedIssue(
        for meeting: CalendarEvent, in workspaceID: UUID?, calendarIssue: MeetingsIssue?, isShown: Bool, at now: Date,
    ) throws -> MeetingsLink? {
        let workspace = try workspace(withID: workspaceID)
        if let link = try meetingsLink(calendarIssue, in: workspace) {
            return link
        }
        guard isShown, let workspace else { return nil }
        let work = try time(of: meeting, at: now).work
        guard let project = work.first?.project, let key = work.first?.issueLink?.key,
              work.allSatisfy({ piece in
                  piece.block?.workspace?.id == workspace.id && piece.project?.id == project.id
                      && piece.issueLink?.key == key
              })
        else { return nil }
        return try meetingsLink(MeetingsIssue(projectID: project.id, key: key), in: workspace)
    }

    /// The timer's work entries in blocks that ran during `meeting` for at
    /// least ``shortestPieceSeconds``, by start, and the stretches of its
    /// hours that hold no entry at all for at least as long, each running
    /// entry counted up to `now`. Shorter work stays work, and a shorter
    /// stretch was never tracked, so leaving either out loses nothing.
    private func time(of meeting: CalendarEvent, at now: Date) throws -> (work: [TimeEntry], empty: [DateInterval]) {
        let start = meeting.start
        let end = meeting.end
        let entries = try context.fetch(FetchDescriptor<TimeEntry>(
            predicate: #Predicate { entry in
                if let entryEnd = entry.end {
                    entry.start < end && entryEnd > start
                } else {
                    entry.start < end
                }
            },
            sortBy: [SortDescriptor(\.start)],
        ))
        var empty: [DateInterval] = []
        var cursor = start
        for entry in entries {
            if entry.start > cursor {
                empty.append(DateInterval(start: cursor, end: entry.start))
            }
            cursor = max(cursor, entry.end ?? max(now, entry.start))
        }
        if cursor < end {
            empty.append(DateInterval(start: cursor, end: end))
        }
        let work = entries.filter { entry in
            entry.kind == .work && entry.source == .timer && entry.block != nil
                && min(entry.end ?? now, end).timeIntervalSince(max(entry.start, start)) >= Self.shortestPieceSeconds
        }
        return (work, empty.filter { $0.duration >= Self.shortestPieceSeconds })
    }

    /// Makes the part of the block's work `entry` inside `meeting`'s hours a
    /// meeting entry in its block, as ``take(_:in:issue:note:at:)`` says. Each cut lies
    /// the whole number of minutes after `entry`'s start nearest the
    /// meeting's edge, a half minute rounding later, so the rows Today rounds
    /// down still add up to the entry's. A piece left before the meeting, or
    /// after it when `entry` has an end, that is shorter than
    /// ``shortestPieceSeconds`` becomes part of the meeting entry. The cut
    /// before running work rounds earlier when it would lie after `now`, and
    /// the cut before the meeting entry rounds earlier when the entry would
    /// be shorter than ``shortestPieceSeconds``. Returns the meeting entry,
    /// or `nil` when it made none.
    @discardableResult
    private func split(
        _ entry: TimeEntry, for meeting: CalendarEvent, in workspace: Workspace?, link: MeetingsLink?, at now: Date,
    ) throws -> TimeEntry? {
        guard let block = entry.block else { return nil }
        let rest = entry.end
        let cut = { (time: Date, rule: FloatingPointRoundingRule) in
            entry.start.addingTimeInterval((time.timeIntervalSince(entry.start) / 60).rounded(rule) * 60)
        }
        let meetingStart = max(entry.start, meeting.start)
        let meetingEnd = min(rest ?? meeting.end, meeting.end)
        // Read before rounding, so work that starts under a minute before
        // the meeting joins it whichever way the cut would round.
        var start = meetingStart.timeIntervalSince(entry.start) < Self.shortestPieceSeconds
            ? entry.start : cut(meetingStart, .toNearestOrAwayFromZero)
        var end = cut(meetingEnd, .toNearestOrAwayFromZero)
        if let rest {
            if rest.timeIntervalSince(end) < Self.shortestPieceSeconds {
                end = rest
            }
        } else if end > now {
            end = cut(meetingEnd, .down)
        }
        if end.timeIntervalSince(start) < Self.shortestPieceSeconds {
            start = cut(meetingStart, .down)
        }
        guard end > start else { return nil }
        // The work after the meeting first, so it keeps the issue the entry has now.
        if rest.map({ $0 > end }) ?? true {
            begin(.work, in: block, at: end, like: entry).end = rest
        }
        let part = start > entry.start ? begin(.meeting, in: block, at: start, like: entry) : entry
        if part !== entry {
            entry.end = start
        }
        part.end = end
        try mark(part, from: meeting, in: workspace, link: link, block: block)
        return part
    }

    /// Makes `entry`, a part of `block`, a meeting entry made from `meeting`:
    /// the kind meeting, the source calendar and the meeting's key. Its note
    /// is the caller's to set. With `link`, the calendar's issue, it takes that issue,
    /// its project and its workspace, in any block. Otherwise in `workspace`,
    /// when it is another than the block's, it has neither project nor
    /// issue, and with none or the block's, it keeps the block's workspace
    /// and project and its own issue. The one rule for
    /// ``take(_:in:issue:note:at:)`` and for the answer Meeting about time away.
    internal func mark(
        _ entry: TimeEntry, from meeting: CalendarEvent, in workspace: Workspace?, link: MeetingsLink?,
        block: TimeBlock,
    ) throws {
        entry.kind = .meeting
        entry.source = .calendar
        entry.calendarEventKey = meeting.key
        if let link {
            try give(entry, link)
        } else if let workspace, workspace !== block.workspace {
            entry.workspace = workspace
            entry.project = nil
            try entry.link(nil)
        }
    }

    /// The workspace `id` names, or `nil` without one or when it is gone.
    internal func workspace(withID id: UUID?) throws -> Workspace? {
        guard let id else { return nil }
        return try context.fetch(FetchDescriptor<Workspace>(predicate: #Predicate { $0.id == id })).first
    }
}

/// The question the panel asks about a meeting once it is over, when a
/// block's work ran during it: was it a meeting?
///
/// It lives in memory only, and asks only about a meeting that ended after
/// ``askedAfter``: the launch at first, so a meeting that ended before a
/// restart is left to Today. One question waits at a time, about the latest
/// such meeting, so a newer one replaces it. An answer moves ``askedAfter``
/// to that meeting's end, so neither it nor one it replaced is asked again.
public struct MeetingQuestion: Equatable, Sendable {
    /// Only a meeting that ends after this is asked about.
    public private(set) var askedAfter: Date

    /// A question about the meetings that end after `askedAfter`, such as the launch.
    public init(askedAfter: Date) {
        self.askedAfter = askedAfter
    }

    /// The meeting asked about at `now`, among those of `day`, or `nil`: the
    /// one that ended last, after ``askedAfter`` and by `now`, that counts,
    /// see ``TimeOffDay/counts(_:)``, where time off he worked anyway counts,
    /// that no entry carries and during which a block's work ran, as `engine`
    /// reads it. Call it after ``TimerEngine/settle(at:)``.
    public func meeting(in day: MeetingDay?, with engine: TimerEngine, at now: Date) throws -> CalendarEvent? {
        guard let day else { return nil }
        let ended = day.meetings.filter { $0.end > askedAfter && $0.end <= now }
        guard !ended.isEmpty else { return nil }
        let timeOff = try TimeOffDay(day, in: engine.context).withoutWorkedAnyway
        return try ended.sorted { $0.end > $1.end }.first { try timeOff.counts($0) && engine.isWorked($0, at: now) }
    }

    /// Answered about `meeting`: no meeting that ended by its end is asked about again.
    public mutating func answer(_ meeting: CalendarEvent) {
        askedAfter = max(askedAfter, meeting.end)
    }
}
