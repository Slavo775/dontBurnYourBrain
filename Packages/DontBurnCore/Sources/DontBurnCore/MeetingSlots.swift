import Foundation
import SwiftData

/// The meeting slots that count a day's meetings toward a workspace's plan,
/// at most one per meeting. See ``TimerEngine/count(_:for:at:)``.
///
/// A slot counts its meeting by key, at the meeting's current times, so a
/// meeting moved in the calendar takes its slot along. A slot whose meeting
/// is not among the day's, as after the meeting was removed or its calendar
/// stopped counting, counts nothing and is not drawn. It stays stored, and
/// counts again once the meeting is back. With no meeting, as without a
/// calendar, no slot counts.
///
/// Two slots of one meeting, as two Macs may each store before they sync,
/// count once: the one whose identifier sorts first as text names the
/// workspace, the same on every Mac. Taking the meeting back removes both.
public struct MeetingSlots {
    /// The slot that counts each meeting, by the meeting's key.
    private let byKey: [String: TimeBlock]

    /// The slots in `context` that count the meetings of `day`.
    public init(_ day: MeetingDay, in context: ModelContext) throws {
        let keys = Set(day.meetings.map(\.key).filter { !$0.isEmpty })
        guard !keys.isEmpty else {
            byKey = [:]
            return
        }
        let kind = TimeEntryKind.meeting.rawValue
        // ponytail: reads every meeting slot, of every day. Match the keys in the store when they pile up.
        let slots = try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.kindRaw == kind }))
        byKey = Self.merged(slots.filter { slot in
            slot.workspace != nil && slot.calendarEventKey.map(keys.contains) == true
        })
    }

    /// One slot per meeting key of `slots`: of two with one key, the one
    /// whose identifier sorts first as text.
    static func merged(_ slots: [TimeBlock]) -> [String: TimeBlock] {
        var byKey: [String: TimeBlock] = [:]
        for slot in slots {
            guard let key = slot.calendarEventKey else { continue }
            if let kept = byKey[key], kept.id.uuidString < slot.id.uuidString {
                continue
            }
            byKey[key] = slot
        }
        return byKey
    }

    /// The workspace whose plan counts `meeting`, or `nil` when no slot counts it.
    public func workspace(for meeting: CalendarEvent) -> Workspace? {
        byKey[meeting.key]?.workspace
    }
}

/// What "Remove from tracked time" takes back of one meeting, as its
/// confirmation names it: the meeting's times and workspace, never its title.
public struct TrackedMeeting: Identifiable {
    /// The meeting, with its current times.
    public let meeting: CalendarEvent
    /// The workspace it counts in: its first meeting entry's, or else its
    /// slot's, or `nil` for none.
    public let workspace: Workspace?
    /// Whether one of its meeting entries was already sent as a worklog,
    /// or may have been, and nothing is taken back from the tracker. Time
    /// that goes there by itself is, so it does not count.
    public let wasSent: Bool

    /// The meeting's key.
    public var id: String {
        meeting.key
    }
}

public extension TimerEngine {
    /// Counts `meeting`, which has not started at `now`, toward the plan of
    /// the workspace `workspaceID`: a meeting slot that names the meeting by
    /// its key, see ``MeetingSlots``. It counts the meeting's time in that
    /// workspace's plan and not among the meetings. Nothing is written to a
    /// calendar.
    ///
    /// A meeting already counted, on this Mac or another one that synced,
    /// gets no second slot, so counting it twice, from two places, makes one.
    /// Throws ``MeetingEntryError/started`` once it started,
    /// ``MeetingEntryError/taken`` when it has no key or meeting entries
    /// carry its key, and ``MeetingEntryError/noWorkspace`` when the
    /// workspace is gone, and nothing changes then.
    func count(_ meeting: CalendarEvent, for workspaceID: UUID, at now: Date) throws {
        guard meeting.start > now else { throw MeetingEntryError.started }
        guard try !isTaken(meeting) else { throw MeetingEntryError.taken }
        guard let workspace = try workspace(withID: workspaceID) else { throw MeetingEntryError.noWorkspace }
        guard try slots(of: meeting).isEmpty else { return }
        let minutes = Int((meeting.end.timeIntervalSince(meeting.start) / 60).rounded(.up))
        let slot = TimeBlock(.meeting, plannedStart: meeting.start, plannedMinutes: minutes, note: "")
        context.insert(slot)
        slot.workspace = workspace
        slot.calendarEventKey = meeting.key
        try context.save()
    }

    /// What ``removeFromTrackedTime(_:at:)`` would take back of `meeting`,
    /// for its confirmation, or `nil` when no meeting entry and no slot
    /// carries its key. A meeting entry counts as sent when its day's row
    /// of the time review, its project and issue, holds a worklog or may,
    /// read in `calendar`, unless the row goes by itself, from `writesSince` on.
    func trackedTime(
        of meeting: CalendarEvent, in calendar: Calendar, writesSince: Date? = nil,
    ) throws -> TrackedMeeting? {
        guard !meeting.key.isEmpty else { return nil }
        let entries = try entries(of: meeting)
        let slots = try slots(of: meeting)
        guard !entries.isEmpty || !slots.isEmpty else { return nil }
        return try TrackedMeeting(
            meeting: meeting,
            workspace: entries.first?.workspace ?? MeetingSlots.merged(slots)[meeting.key]?.workspace,
            wasSent: entries.contains { try wasSent($0, in: calendar, writesSince: writesSince) },
        )
    }

    /// Takes `meeting` back from tracked time at `now`, as the owner asked
    /// after one confirmation, so it is not tracked again.
    ///
    /// Every entry that carries its key, from this Mac or another, is taken
    /// back. One with a block, which came from the block's work, becomes
    /// work in that block again: the timer's, with the block's workspace,
    /// project and note, and no key. It keeps the issue it still has, its
    /// work's, which taking the meeting in the block's workspace kept.
    /// Without one it takes the issue of the block's work entry just before
    /// it, else the block's own, as ``begin(_:in:at:like:)`` gives a new
    /// piece its issue, else none. One without a block, made from time nobody
    /// tracked, is deleted. Pieces of one entry stay apart, and nothing is
    /// joined. Every meeting slot of the meeting is deleted too.
    ///
    /// A worklog already sent stays in its tracker, and its row keeps it,
    /// so a piece that became work again is never offered as a new worklog.
    /// Nothing is written to a calendar.
    func removeFromTrackedTime(_ meeting: CalendarEvent, at now: Date) throws {
        try settle(at: now)
        guard !meeting.key.isEmpty else { return }
        for entry in try entries(of: meeting) {
            guard let block = entry.block else {
                context.delete(entry)
                continue
            }
            entry.kind = .work
            entry.source = .timer
            entry.workspace = block.workspace
            entry.project = block.project
            entry.note = block.note
            entry.calendarEventKey = nil
            if entry.issueLink == nil {
                let before = (block.entries ?? [])
                    .filter { $0 !== entry && $0.kind == .work && $0.start < entry.start }
                    .max { $0.start < $1.start }
                entry.issueLink = (before.map(\.issueLink) ?? block.issueLink)?.copied()
            }
        }
        for slot in try slots(of: meeting) {
            context.delete(slot)
        }
        try context.save()
    }

    /// The keys of the meetings of `meetings` that are tracked: added, as a
    /// meeting entry carries the key, or counted, as a meeting slot of a
    /// workspace does, from this Mac or another. A meeting with no key is not.
    func trackedKeys(of meetings: [CalendarEvent]) throws -> Set<String> {
        try Set(meetings.filter { meeting in
            try !meeting.key.isEmpty && (isTaken(meeting) || slots(of: meeting).contains { $0.workspace != nil })
        }.map(\.key))
    }

    /// The entries that carry `meeting`'s key, by start.
    private func entries(of meeting: CalendarEvent) throws -> [TimeEntry] {
        let key: String? = meeting.key
        return try context.fetch(FetchDescriptor<TimeEntry>(
            predicate: #Predicate { $0.calendarEventKey == key },
            sortBy: [SortDescriptor(\.start)],
        ))
    }

    /// The meeting slots that carry `meeting`'s key, two when two Macs each kept one.
    private func slots(of meeting: CalendarEvent) throws -> [TimeBlock] {
        let key: String? = meeting.key
        let kind = TimeEntryKind.meeting.rawValue
        return try context.fetch(FetchDescriptor<TimeBlock>(
            predicate: #Predicate { $0.kindRaw == kind && $0.calendarEventKey == key },
        ))
    }

    /// Whether a row of the time review that holds `entry` keeps a worklog,
    /// or may, and does not go by itself, from `writesSince` on: its project
    /// and issue, on a day it touches in `calendar`.
    private func wasSent(_ entry: TimeEntry, in calendar: Calendar, writesSince: Date?) throws -> Bool {
        guard let projectID = entry.project?.id, let issueKey = entry.issueLink?.key else { return false }
        let from = calendar.startOfDay(for: entry.start)
        let until = max(entry.end ?? entry.start, from.addingTimeInterval(1))
        // The account that holds it, which need not be the project's by now.
        let accounts = try context.fetch(FetchDescriptor<TrackerAccount>())
        return try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.projectID == projectID && $0.issueKey == issueKey && $0.day >= from && $0.day < until
        })).contains { push in
            let account = accounts.first { $0.id == push.trackerAccountID }
            return !push.isAgents && push.mayHoldWorklog
                && !TimeReview.goesByItself(account, on: push.day, since: writesSince)
        }
    }
}
