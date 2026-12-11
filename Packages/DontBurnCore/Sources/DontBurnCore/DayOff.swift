import Foundation
import SwiftData

// Today's time off as the app shows it, on top of ``TimeOffDay``: which
// workspaces are off and until when, whether the whole day is quiet, and
// which marks working anyway marks. A mark he worked anyway stays, and History
// shows it, but it no longer makes its workspace off or the day quiet.

/// How a workspace is off today, at one moment.
public enum WorkspaceOff: Hashable, Sendable {
    /// Its time off covers its working hours: "Out of office all day".
    case allDay
    /// It is off now, until this moment today: "Out of office until 13:00".
    case until(Date)
    /// It is off now, to the end of the day.
    case restOfDay
    /// It is not off now, but is from this moment later today.
    case from(Date)

    /// Whether a start for the workspace asks once first: while it is off
    /// all day, or off now. Not for time off later today.
    public var asksBeforeStart: Bool {
        if case .from = self {
            false
        } else {
            true
        }
    }
}

/// Today's time off at one moment, as the app shows it: how each workspace
/// is off, whether the day is quiet, and which marks working anyway marks.
///
/// A snapshot, like ``TimeOffDay``: read it again after a change. Every
/// answer here but ``hasDayOffByHand(for:)`` leaves out the marks he worked
/// anyway, so once he worked anyway a mark no longer makes its workspace off
/// or the day quiet, for the rest of that day. With no calendar and no day
/// off by hand nothing is off, the day is not quiet, and nothing in the
/// interface changes. Off all day and the whole day off are read during
/// each workspace's own hours, or the day's hours given for one without: the
/// app passes the user's, from Settings, General.
public struct DayOff: Sendable {
    /// The day's time off, every mark, or `nil` for none, as with no store.
    public let timeOff: TimeOffDay?
    /// The marks he did not work anyway.
    let active: TimeOffDay?
    /// The moment it was read at.
    public let now: Date
    /// The day's hours, which "off all day" and "the whole day off" are
    /// read during for a workspace without its own.
    let workingHours: WorkingHours
    /// Whether the whole day is off, see ``TimeOffDay/isWholeDayOff(with:during:)``,
    /// with the marks worked anyway left out.
    ///
    /// While it holds, the nags stay quiet: the menu bar says "Off" in place
    /// of the untracked time, and card #134's alert for a planned block that
    /// is due reads it too. The alerts of a block he starts anyway, of a
    /// break he takes, and of the agent sessions are not nags and never read it.
    public let isQuiet: Bool
    /// Today's meetings with only those that count, see
    /// ``TimeOffDay/countedDay``, or `nil` without a calendar that counts. A
    /// meeting of a workspace he worked anyway during counts again.
    public let meetings: MeetingDay?

    /// Nothing off, as with no store.
    public init() {
        timeOff = nil
        active = nil
        now = .distantPast
        workingHours = .standard
        isQuiet = false
        meetings = nil
    }

    /// The time off of the day that holds `now` in `calendar`: the Out of
    /// office entries of `meetings` when it is that day, and the records in
    /// `context`. Without `meetings`, as with no calendar, only days off by
    /// hand. `workingHours` are the day's hours, for a workspace without its own.
    public init(
        _ meetings: MeetingDay?, in context: ModelContext, now: Date, calendar: Calendar,
        workingHours: WorkingHours = .standard,
    ) throws {
        // A day read before midnight is not today's.
        let today = meetings?.bounds == MeetingDay.bounds(ofDayContaining: now, in: calendar) ? meetings : nil
        let day = today ?? MeetingDay(now, in: calendar, events: [], choices: CalendarChoices([]))
        let timeOff = try TimeOffDay(day, in: context)
        let active = timeOff.withoutWorkedAnyway
        self.timeOff = timeOff
        self.active = active
        self.now = now
        self.workingHours = workingHours
        self.meetings = today.map { _ in active.countedDay }
        // The planned blocks are read only when something is off.
        isQuiet = active.marks.isEmpty
            ? false : try active.isWholeDayOff(with: DayPlan(day, in: context, now: now), during: workingHours)
    }

    /// How the workspace `workspaceID` is off at ``now``, or every workspace
    /// with `nil`, or `nil` when it has no time off left today.
    ///
    /// Off all day first. Otherwise the stretch it is off at ``now``, until
    /// its end, or to the end of the day, where marks that touch make one
    /// stretch. Otherwise the next stretch later today.
    public func off(_ workspaceID: UUID?) -> WorkspaceOff? {
        guard let active else { return nil }
        if active.isOffAllDay(workspaceID, during: workingHours) {
            return .allDay
        }
        let times = active.offTimes(of: workspaceID)
        if let current = times.first(where: { $0.start <= now && now < $0.end }) {
            return current.end < active.day.bounds.end ? .until(current.end) : .restOfDay
        }
        return times.first { $0.start > now }.map { .from($0.start) }
    }

    /// The marks a start for `workspaceID` marks worked anyway, once he
    /// confirmed it, so nothing makes it off again for the rest of the day:
    /// every mark that makes it off today and is not over at ``now``, the one
    /// it is off in and those later today. Marks already over stay as they
    /// are, except while it is off all day, when every mark that makes it so
    /// is marked, since an entry such as 8:00 to 18:00 still makes it off all
    /// day after it ended. A day off for every workspace is one of them, so
    /// working anyway on one workspace ends it for all. None when the start
    /// does not ask, see ``WorkspaceOff/asksBeforeStart``.
    public func marksWorkedAnyway(byStarting workspaceID: UUID) -> [TimeOffMark] {
        guard let active, let off = off(workspaceID), off.asksBeforeStart else { return [] }
        let own = active.marks(of: workspaceID)
        guard off != .allDay else { return own }
        return own.filter { $0.interval.end > now }
    }

    /// The marks Today's "Work anyway" for `workspaceID` marks: its own
    /// marks today, or with `nil` those of the days off for every workspace.
    /// It never starts anything.
    public func marksWorkedAnyway(for workspaceID: UUID?) -> [TimeOffMark] {
        active?.marks.filter { $0.workspaceID == workspaceID } ?? []
    }

    /// Whether a day off by hand for `workspaceID`, or for every workspace
    /// with `nil`, lies in the day, worked anyway or not. Only such a day off
    /// can be taken back.
    public func hasDayOffByHand(for workspaceID: UUID?) -> Bool {
        timeOff?.marks.contains { $0.source == .manual && $0.workspaceID == workspaceID } ?? false
    }

    /// One band of Today: a workspace that is off, or every workspace, and how.
    public struct Band: Hashable, Identifiable {
        /// The workspace, or `nil` for every workspace.
        public let workspace: Workspace?
        /// How it is off.
        public let off: WorkspaceOff

        /// The workspace's identifier, or `nil` for every workspace.
        public var id: UUID? {
            workspace?.id
        }
    }

    /// Today's bands: one for every workspace while a day off by hand takes
    /// them all, then one for each of `workspaces` that is off, in their
    /// order, unless it says the same as the band for every workspace.
    public func bands(of workspaces: [Workspace]) -> [Band] {
        let every = off(nil)
        let own = workspaces.compactMap { workspace in
            off(workspace.id).flatMap { $0 == every ? nil : Band(workspace: workspace, off: $0) }
        }
        return (every.map { [Band(workspace: nil, off: $0)] } ?? []) + own
    }

    /// The row of the command bar and the right-click menu for a day off of
    /// `workspace`, or of every workspace with `nil`: taking back its day off by hand when it has one,
    /// otherwise taking the day off. A workspace that is off all day for
    /// another reason gets the taking back, refused with the reason.
    public func dayOffResult(for workspace: Workspace?) -> BarResult {
        if hasDayOffByHand(for: workspace?.id) {
            return BarResult(.takeBackDayOff(workspace))
        }
        guard let workspace, off(workspace.id) == .allDay else { return BarResult(.takeDayOff(workspace)) }
        let refusal: BarRefusal = hasDayOffByHand(for: nil) ? .offForEveryWorkspace : .offInCalendar
        return BarResult(.takeBackDayOff(workspace), refusal: refusal)
    }
}

/// One workspace's time off on a day, as History marks the day.
public struct TimeOffNote: Hashable, Sendable {
    /// The workspace that was off, or `nil` for every workspace.
    public let workspaceID: UUID?
    /// Whether its time off covered its working hours, or the whole working
    /// day for every workspace.
    public let isAllDay: Bool
    /// Its time off inside the day, in order, where marks that overlap or
    /// touch make one stretch: the hours History names for part of a day.
    public let times: [DateInterval]
    /// Whether he worked anyway during any of it.
    public let isWorkedAnyway: Bool
}

public extension TimeOffDay {
    /// The day's time off as History marks it, so a short week does not
    /// look like forgotten time: one note for each workspace with time off,
    /// and one for every workspace for a day off that took them all, in the
    /// order of their first marks. Each note reads its own marks only, every
    /// one of them, worked anyway or not, and is all day when they cover
    /// its hours, see ``workingDay(of:during:)``, with `dayHours` for a
    /// workspace without its own. Empty with no time off.
    func notes(during dayHours: WorkingHours = .standard) -> [TimeOffNote] {
        markedWorkspaceIDs.map { workspaceID in
            let own = marks.filter { $0.workspaceID == workspaceID }.map(\.interval)
            return TimeOffNote(
                workspaceID: workspaceID,
                isAllDay: Self.covers(own, workingDay(of: workspaceID, during: dayHours)),
                times: DayPlan.stretches(of: day.bounds, outside: DayPlan.stretches(of: day.bounds, outside: own)),
                isWorkedAnyway: marks.contains { $0.workspaceID == workspaceID && $0.isWorkedAnyway },
            )
        }
    }
}

public extension MeetingDay {
    /// Each day of `interval` in `calendar`, from midnight to midnight, the
    /// first one holding the interval's start, with its meetings and Out of
    /// office entries among `events` by `choices`, and those `skips` skips
    /// set apart, as History reads a range.
    static func days(
        in interval: DateInterval, calendar: Calendar, events: [CalendarEvent], choices: CalendarChoices,
        skips: MeetingSkips = MeetingSkips(),
    ) -> [MeetingDay] {
        var days: [MeetingDay] = []
        var start = bounds(ofDayContaining: interval.start, in: calendar).start
        while start < interval.end {
            let day = MeetingDay(start, in: calendar, events: events, choices: choices, skips: skips)
            days.append(day)
            // A calendar that cannot step on would loop for good.
            guard day.bounds.end > start else { break }
            start = day.bounds.end
        }
        return days
    }
}
