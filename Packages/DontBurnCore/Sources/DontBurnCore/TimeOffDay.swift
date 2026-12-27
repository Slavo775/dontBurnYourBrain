import Foundation
import SwiftData

// Time off: Out of office entries, read from the calendars each time as
// meetings are, and days off taken by hand. An entry's title is never kept
// and never logged, only its times, its calendar's workspace and its key.
// Time off is never an entry and never time worked: no total reads it.

/// One stretch of time off, as ``TimeOffDay`` reads it: an Out of office
/// entry of a calendar, or time off stored by hand.
public struct TimeOffMark: Hashable, Sendable {
    /// When it starts and ends, whole, not clipped to the day. An all-day
    /// entry's covers its days from midnight to midnight.
    public let interval: DateInterval
    /// The workspace that is off, or `nil` when every workspace is, which
    /// only a day off taken by hand can be.
    public let workspaceID: UUID?
    /// Where it came from.
    public let source: TimeOffSource
    /// The ``CalendarEvent/key`` of the Out of office entry, or `nil` for a
    /// day off taken by hand.
    public let calendarEventKey: String?
    /// Whether he worked anyway. The time stays off.
    public let isWorkedAnyway: Bool
    /// The ``SchemaV16/TimeOff/id`` of its stored record, the first one read
    /// when two Macs each kept one, or `nil` for an Out of office entry that
    /// has none.
    public let recordID: UUID?
    /// The day it was read for, from midnight to midnight.
    let day: DateInterval

    /// Its hours inside ``day``: what a "worked anyway" record of an Out of
    /// office entry covers.
    var hoursInDay: DateInterval {
        interval.intersection(with: day) ?? interval
    }

    /// The mark, worked anyway or not as `isWorkedAnyway` says.
    func workedAnyway(_ isWorkedAnyway: Bool) -> TimeOffMark {
        TimeOffMark(
            interval: interval, workspaceID: workspaceID, source: source, calendarEventKey: calendarEventKey,
            isWorkedAnyway: isWorkedAnyway, recordID: recordID, day: day,
        )
    }
}

/// One day's time off: which workspaces are off, and when.
///
/// A snapshot, like ``DayPlan``: read it again after a change. An Out of
/// office entry of a counted calendar makes the workspace of that calendar
/// off for its own hours. One in a calendar with no workspace is left out,
/// and so is the time off of an archived or deleted workspace. A day off
/// taken by hand makes its workspace off, or every workspace with none.
///
/// A "worked anyway" record of an entry covers the entry's hours on the one
/// day it was marked on. On that day it flags the entry's mark while the
/// entry is in the calendar, matched by the entry's key, or by its
/// workspace and its hours on the day for an entry with no key. Once the
/// entry is removed or moved away, the record stands on its own there. The
/// entry's other days are not worked anyway, and a removed entry takes their
/// marks with it. Records two Macs kept of one entry, or of one workspace's
/// day off, make one mark, worked anyway when any of them is. With no
/// calendar and no day off by hand, nothing is ever off.
public struct TimeOffDay: Hashable, Sendable {
    /// The day, with its meetings and its Out of office entries.
    public let day: MeetingDay
    /// The time off that lies at least partly inside the day, by start.
    public let marks: [TimeOffMark]
    /// The workspaces, not archived, a counted calendar belongs to.
    let calendarWorkspaceIDs: Set<UUID>
    /// The workspaces, not archived: those whose hours make the working day.
    let workspaceIDs: Set<UUID>
    /// The own working hours of each workspace, not archived, that has
    /// them, see ``SchemaV10/Workspace/workingHours``. One without works the
    /// day's hours.
    let ownHours: [UUID: WorkingHours]

    /// The time off of `day`: its Out of office entries, and the records
    /// `context` holds that lie at least partly inside it.
    public init(_ day: MeetingDay, in context: ModelContext) throws {
        let dayStart = day.bounds.start
        let dayEnd = day.bounds.end
        let records = try context.fetch(FetchDescriptor<TimeOff>(
            predicate: #Predicate { $0.start < dayEnd && $0.end > dayStart },
        ))
        let active = try context.fetch(FetchDescriptor<Workspace>(predicate: #Predicate { !$0.isArchived }))
        let workspaces = Set(active.map(\.id))
        var marks: [TimeOffMark] = []
        var marked: Set<UUID> = []
        for entry in day.outOfOffice {
            guard let workspaceID = day.choices.workspaceID(of: entry), workspaces.contains(workspaceID) else {
                continue
            }
            let interval = Self.interval(of: entry, in: day.calendar)
            let hours = interval.intersection(with: day.bounds) ?? interval
            // Only records of this day are read. Two Macs may each have kept one before they synced.
            let kept = records.filter { record in
                guard record.source == .calendar else { return false }
                guard entry.key.isEmpty else { return record.calendarEventKey == entry.key }
                return (record.calendarEventKey ?? "").isEmpty && record.workspaceID == workspaceID
                    && record.start == hours.start && record.end == hours.end
            }
            marked.formUnion(kept.map(\.id))
            marks.append(TimeOffMark(
                interval: interval, workspaceID: workspaceID, source: .calendar, calendarEventKey: entry.key,
                isWorkedAnyway: kept.contains(where: \.isWorkedAnyway), recordID: kept.first?.id, day: day.bounds,
            ))
        }
        var merged: [Sameness: Int] = [:]
        for record in records where !marked.contains(record.id) {
            let stands = record.source == .manual || (record.isWorkedAnyway && record.workspaceID != nil)
            guard stands, record.workspaceID.map(workspaces.contains) ?? true else { continue }
            let same = Sameness(record)
            if let index = merged[same] {
                marks[index] = marks[index].workedAnyway(marks[index].isWorkedAnyway || record.isWorkedAnyway)
                continue
            }
            merged[same] = marks.count
            marks.append(TimeOffMark(
                interval: DateInterval(start: record.start, end: max(record.start, record.end)),
                workspaceID: record.workspaceID, source: record.source, calendarEventKey: record.calendarEventKey,
                isWorkedAnyway: record.isWorkedAnyway, recordID: record.id, day: day.bounds,
            ))
        }
        self.day = day
        self.marks = marks.sorted { $0.interval.start < $1.interval.start }
        calendarWorkspaceIDs = day.choices.workspaceIDs.intersection(workspaces)
        workspaceIDs = workspaces
        ownHours = Self.ownHours(of: active)
    }

    /// The own hours of each of `workspaces` that has them, by its identifier.
    private static func ownHours(of workspaces: [Workspace]) -> [UUID: WorkingHours] {
        Dictionary(
            workspaces.compactMap { workspace in workspace.workingHours.map { (workspace.id, $0) } },
            uniquingKeysWith: { first, _ in first },
        )
    }

    /// What makes stored records one mark: the key of one entry, or for a
    /// day off by hand, or a record with no key, its workspace and times.
    private struct Sameness: Hashable {
        let source: TimeOffSource
        let calendarEventKey: String?
        let workspaceID: UUID?
        let start: Date?
        let end: Date?

        init(_ record: TimeOff) {
            source = record.source
            calendarEventKey = record.calendarEventKey
            let byKey = record.source == .calendar && !(record.calendarEventKey ?? "").isEmpty
            workspaceID = byKey ? nil : record.workspaceID
            start = byKey ? nil : record.start
            end = byKey ? nil : record.end
        }
    }

    /// The time `entry` takes off: its own hours, or for an all-day one,
    /// its days whole, since EventKit ends one a second before midnight.
    private static func interval(of entry: CalendarEvent, in calendar: Calendar) -> DateInterval {
        guard entry.isAllDay else { return DateInterval(start: entry.start, end: entry.end) }
        let start = MeetingDay.bounds(ofDayContaining: entry.start, in: calendar).start
        let end = MeetingDay.bounds(ofDayContaining: entry.end.addingTimeInterval(-1), in: calendar).end
        return DateInterval(start: start, end: max(start, end))
    }

    /// The marks that make `workspaceID` off: its own and those of every
    /// workspace. With `nil`, only those of every workspace.
    public func marks(of workspaceID: UUID?) -> [TimeOffMark] {
        marks.filter { $0.workspaceID == nil || $0.workspaceID == workspaceID }
    }

    /// The times `workspaceID` is off, clipped to the day, in order. Marks
    /// that overlap or touch make one stretch.
    public func offTimes(of workspaceID: UUID?) -> [DateInterval] {
        // The free stretches of the day, then the stretches between them.
        let free = DayPlan.stretches(of: day.bounds, outside: marks(of: workspaceID).map(\.interval))
        return DayPlan.stretches(of: day.bounds, outside: free)
    }

    /// Whether `workspaceID` is off at `moment`. A mark's start is off and
    /// its end is not.
    public func isOff(_ workspaceID: UUID?, at moment: Date) -> Bool {
        marks(of: workspaceID).contains { $0.interval.start <= moment && moment < $0.interval.end }
    }

    /// Whether `workspaceID` is off all day: it has time off, and its time
    /// off covers its hours, see ``workingDay(of:during:)``, its own or
    /// `dayHours` when it has none. With `nil`, whether every workspace is
    /// off all day by hand, over the whole working day. Otherwise only the
    /// hours of its marks are off. An empty working day, as hours that end
    /// before they start make, is never off all day.
    public func isOffAllDay(_ workspaceID: UUID?, during dayHours: WorkingHours) -> Bool {
        Self.covers(marks(of: workspaceID).map(\.interval), workingDay(of: workspaceID, during: dayHours))
    }

    /// The hours `workspaceID` works on the day, in order: its own, or
    /// `dayHours` when it has none or is archived. With `nil`, the working
    /// day of every workspace that is not archived, each moment once, or
    /// `dayHours` when there is none. Each is read on the day's clock, so
    /// hours over the change of the clocks last an hour less or more.
    func workingDay(of workspaceID: UUID?, during dayHours: WorkingHours) -> [DateInterval] {
        guard let workspaceID else { return dayHours.workingDay(of: workspaceIDs.map { ownHours[$0] }, on: day) }
        return dayHours.workingDay(of: [ownHours[workspaceID]], on: day)
    }

    /// The day's working time, in order, each moment once: the moments some
    /// workspace, not archived, whose hours hold them is not off, see
    /// ``workingDay(of:during:)``. `dayHours` alone with no such workspace.
    /// With no own hours anywhere, it is `dayHours` without the times every
    /// workspace is off.
    func workingTime(during dayHours: WorkingHours) -> [DateInterval] {
        guard !workspaceIDs.isEmpty else { return workingDay(of: nil, during: dayHours) }
        let working = workspaceIDs.flatMap { id in
            workingDay(of: id, during: dayHours).flatMap { DayPlan.stretches(of: $0, outside: offTimes(of: id)) }
        }
        // The free stretches of the day, then the stretches between them.
        return DayPlan.stretches(of: day.bounds, outside: DayPlan.stretches(of: day.bounds, outside: working))
    }

    /// Whether `times` cover every stretch of `workingDay`, which has one at least.
    static func covers(_ times: [DateInterval], _ workingDay: [DateInterval]) -> Bool {
        !times.isEmpty && !workingDay.isEmpty
            && workingDay.allSatisfy { DayPlan.stretches(of: $0, outside: times).isEmpty }
    }

    /// Whether the whole day is off: every workspace is off all day by
    /// hand, or some workspace is, and so is every one with a planned block
    /// in `plan` or a counted calendar, each read during its own hours, or
    /// `dayHours` for one without. Nothing off means the day is not.
    public func isWholeDayOff(with plan: DayPlan, during dayHours: WorkingHours) -> Bool {
        isWholeDayOff(planning: Set(plan.blocks.compactMap { $0.workspace?.id }), during: dayHours)
    }

    /// Whether the whole day is off, as ``isWholeDayOff(with:during:)`` reads
    /// it, with the workspaces `workspaceIDs` as those with a planned block.
    func isWholeDayOff(planning workspaceIDs: Set<UUID>, during dayHours: WorkingHours) -> Bool {
        if isOffAllDay(nil, during: dayHours) {
            return true
        }
        let active = calendarWorkspaceIDs.union(workspaceIDs)
        let off = active.union(marks.compactMap(\.workspaceID)).filter { isOffAllDay($0, during: dayHours) }
        return !off.isEmpty && active.isSubset(of: off)
    }

    /// Whether `meeting` counts: `false`, "not counted", when the workspace
    /// of its calendar is off during any of it. A meeting with no workspace
    /// is not counted only while every workspace is off.
    public func counts(_ meeting: CalendarEvent) -> Bool {
        !marks(of: day.choices.workspaceID(of: meeting)).contains {
            $0.interval.start < meeting.end && meeting.start < $0.interval.end
        }
    }

    /// The day with only the meetings that count, see ``counts(_:)``, so its
    /// busy stretches, "free until" and next meeting leave out the meetings
    /// of a workspace that is off, and those skipped stay so. The app reads
    /// it of ``withoutWorkedAnyway``, so a meeting he worked anyway during counts.
    public var countedDay: MeetingDay {
        MeetingDay(
            day.bounds.start, in: day.calendar, events: day.meetings.filter(counts) + day.skipped + day.outOfOffice,
            choices: day.choices, skips: day.skips,
        )
    }

    /// The same day without the marks he worked anyway, which no longer make
    /// a workspace off, the day quiet or a meeting "not counted".
    var withoutWorkedAnyway: TimeOffDay {
        TimeOffDay(self, marks: marks.filter { !$0.isWorkedAnyway })
    }

    /// The workspaces with time off, or `nil` for every workspace, in the
    /// order of their first marks.
    var markedWorkspaceIDs: [UUID?] {
        var workspaceIDs: [UUID?] = []
        for mark in marks where !workspaceIDs.contains(mark.workspaceID) {
            workspaceIDs.append(mark.workspaceID)
        }
        return workspaceIDs
    }

    /// The same day as `other`, with only `marks`.
    private init(_ other: TimeOffDay, marks: [TimeOffMark]) {
        day = other.day
        self.marks = marks
        calendarWorkspaceIDs = other.calendarWorkspaceIDs
        workspaceIDs = other.workspaceIDs
        ownHours = other.ownHours
    }
}

/// Why a change of time off was refused. Nothing changed.
public enum TimeOffError: Error, Equatable, Sendable {
    /// The day off was taken back meanwhile, or the workspace is gone.
    case notFound
}

/// Takes days off by hand, takes them back, and marks time off worked anyway.
///
/// Every change saves the context. Nothing here starts or stops a block, and
/// nothing writes to a calendar.
public struct TimeOffPlanner {
    let context: ModelContext

    /// A planner working on the time off in `context`.
    public init(context: ModelContext) {
        self.context = context
    }

    /// Takes the day that holds `date` in `calendar` off by hand, from its
    /// midnight to the next, for `workspace`, or every workspace with
    /// `nil`, and returns its record.
    ///
    /// When such a day off of that workspace, or of every workspace with
    /// `nil`, covers the day already, it returns that one and adds none.
    @discardableResult
    public func takeDayOff(_ date: Date, in calendar: Calendar, for workspace: Workspace?) throws -> TimeOff {
        let day = MeetingDay.bounds(ofDayContaining: date, in: calendar)
        if let taken = try daysOff(touching: day, for: workspace).first(where: {
            $0.start <= day.start && $0.end >= day.end
        }) {
            return taken
        }
        let record = TimeOff(workspaceID: workspace?.id, start: day.start, end: day.end, source: .manual)
        context.insert(record)
        try context.save()
        return record
    }

    /// Takes back the days off taken by hand for `workspace`, or those of
    /// every workspace with `nil`, that lie at least partly inside the day
    /// that holds `date` in `calendar`. None is fine.
    ///
    /// An Out of office entry is not taken back here: it goes when it is
    /// removed from the calendar.
    public func takeBackDayOff(_ date: Date, in calendar: Calendar, for workspace: Workspace?) throws {
        let day = MeetingDay.bounds(ofDayContaining: date, in: calendar)
        for record in try daysOff(touching: day, for: workspace) {
            context.delete(record)
        }
        try context.save()
    }

    /// Marks that he worked anyway during `mark`, one of
    /// ``TimeOffDay/marks``. The time stays off.
    ///
    /// A day off by hand keeps the mark on its record. An Out of office
    /// entry gets a record of its own for the day the mark was read for,
    /// with the entry's hours on that day, its workspace and its key, and
    /// never its title. That record stays when the entry is removed, so the
    /// day he worked keeps its mark, and the entry's other days do not. A
    /// second mark changes nothing. Throws ``TimeOffError/notFound`` when
    /// the day off was taken back or the workspace is gone.
    public func markWorkedAnyway(_ mark: TimeOffMark) throws {
        if let record = try record(of: mark) {
            record.isWorkedAnyway = true
        } else {
            guard mark.source == .calendar, let workspaceID = mark.workspaceID,
                  try context.fetchCount(FetchDescriptor<Workspace>(predicate: #Predicate { $0.id == workspaceID })) > 0
            else { throw TimeOffError.notFound }
            let hours = mark.hoursInDay
            let record = TimeOff(
                workspaceID: workspaceID, start: hours.start, end: hours.end, source: .calendar,
                calendarEventKey: mark.calendarEventKey,
            )
            record.isWorkedAnyway = true
            context.insert(record)
        }
        try context.save()
    }

    /// The days off taken by hand for `workspace`, or every workspace with
    /// `nil`, that lie at least partly inside `day`.
    private func daysOff(touching day: DateInterval, for workspace: Workspace?) throws -> [TimeOff] {
        let start = day.start
        let end = day.end
        let manual = TimeOffSource.manual.rawValue
        // Filtered here, since a store may not match a missing identifier.
        return try context.fetch(FetchDescriptor<TimeOff>(
            predicate: #Predicate { $0.sourceRaw == manual && $0.start < end && $0.end > start },
        )).filter { $0.workspaceID == workspace?.id }
    }

    /// The record `mark` was read from, or that an earlier mark of the same
    /// Out of office entry stored for the same day, or `nil`.
    private func record(of mark: TimeOffMark) throws -> TimeOff? {
        if let id = mark.recordID {
            return try context.fetch(FetchDescriptor<TimeOff>(predicate: #Predicate { $0.id == id })).first
        }
        guard mark.source == .calendar, mark.calendarEventKey != nil else { return nil }
        let key = mark.calendarEventKey
        let calendar = TimeOffSource.calendar.rawValue
        let start = mark.hoursInDay.start
        let end = mark.hoursInDay.end
        return try context.fetch(FetchDescriptor<TimeOff>(predicate: #Predicate {
            $0.sourceRaw == calendar && $0.calendarEventKey == key && $0.start == start && $0.end == end
        })).first
    }
}
