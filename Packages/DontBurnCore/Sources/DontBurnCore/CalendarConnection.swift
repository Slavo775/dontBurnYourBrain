import Foundation
import Observation
import SwiftData
import Synchronization

// The permission to read the Mac's calendars, and Settings, Calendars: the
// calendars grouped by account, each with the user's choice. Calendar and
// account names belong to the user: they are shown, never logged.

/// Whether the app may read the Mac's calendars.
///
/// The raw values are the values `-DontBurnCalendarAccess` takes, see
/// ``init(launchArgument:)``.
public enum CalendarAccess: String, Sendable {
    /// Nobody asked yet, so "Connect calendars" asks.
    case notAsked
    /// The user allowed full access to events.
    case allowed
    /// The user refused, allowed adding events only, or a restriction such
    /// as a profile forbids it. Only System Settings can change it.
    case refused
}

/// The permission to read the Mac's calendars, through an adapter such as
/// EventKit's, or a stand-in.
public protocol CalendarPermission: Sendable {
    /// The permission as it stands, read without asking anything.
    func access() -> CalendarAccess

    /// Asks the user for the permission when nobody asked yet, and returns
    /// the answer. Asks nothing once he answered.
    func requestAccess() async -> CalendarAccess
}

/// A stand-in for the permission, for the sample data and tests. It never
/// reaches macOS: asking turns "not asked" into "allowed", as if the user
/// allowed it, and a refusal stays.
public final class StandInCalendarPermission: CalendarPermission {
    private let state: Mutex<CalendarAccess>

    /// A permission that starts as `access`.
    public init(_ access: CalendarAccess) {
        state = Mutex(access)
    }

    /// The permission as it stands.
    public func access() -> CalendarAccess {
        state.withLock { $0 }
    }

    /// Allows when nobody asked yet, and returns the permission.
    public func requestAccess() async -> CalendarAccess {
        state.withLock { access in
            if access == .notAsked {
                access = .allowed
            }
            return access
        }
    }
}

/// One calendar as Settings lists it, with the user's choice for it.
public struct CalendarRow: Hashable, Sendable, Identifiable {
    /// The calendar.
    public let calendar: EventCalendar
    /// Whether its meetings count. Off for a calendar with no choice.
    public var isCounted: Bool
    /// The workspace its meetings belong to, or `nil` for none.
    public var workspaceID: UUID?

    /// The calendar's identifier.
    public var id: String {
        calendar.id
    }

    /// The row of `calendar`, counted or not, in the workspace `workspaceID`.
    public init(calendar: EventCalendar, isCounted: Bool, workspaceID: UUID?) {
        self.calendar = calendar
        self.isCounted = isCounted
        self.workspaceID = workspaceID
    }
}

/// The calendars of one account, as Settings lists them.
public struct CalendarGroup: Hashable, Sendable, Identifiable {
    /// The account's name, such as "On My Mac".
    public let account: String
    /// Its calendars, by title.
    public var rows: [CalendarRow]

    /// The account `account` with the calendars of `rows`.
    public init(account: String, rows: [CalendarRow]) {
        self.account = account
        self.rows = rows
    }

    /// The account's name.
    public var id: String {
        account
    }

    /// `calendars` grouped by account, the accounts and their calendars by
    /// name, each with its choice among `choices`.
    ///
    /// A calendar with no choice is off and in no workspace. When several
    /// choices name one calendar, the first one wins, as in ``CalendarChoices``.
    public static func grouping(_ calendars: [EventCalendar], choices: [CalendarChoice]) -> [CalendarGroup] {
        let byCalendar = Dictionary(choices.map { ($0.calendarID, $0) }) { first, _ in first }
        var groups: [CalendarGroup] = []
        for calendar in calendars.sorted(by: inOrder) {
            let choice = byCalendar[calendar.id]
            let row = CalendarRow(
                calendar: calendar, isCounted: choice?.isCounted ?? false, workspaceID: choice?.workspaceID,
            )
            if groups.last?.account == calendar.account {
                groups[groups.count - 1].rows.append(row)
            } else {
                groups.append(CalendarGroup(account: calendar.account, rows: [row]))
            }
        }
        return groups
    }

    /// Whether `first` comes before `second`: by account, then by title, each
    /// as Finder sorts names, then by identifier. Accounts that differ only
    /// as Finder sorts, such as by case, still never mix.
    private static func inOrder(_ first: EventCalendar, _ second: EventCalendar) -> Bool {
        let byAccount = first.account.localizedStandardCompare(second.account)
        if byAccount != .orderedSame {
            return byAccount == .orderedAscending
        }
        if first.account != second.account {
            return first.account < second.account
        }
        let byTitle = first.title.localizedStandardCompare(second.title)
        if byTitle != .orderedSame {
            return byTitle == .orderedAscending
        }
        return first.id < second.id
    }
}

/// The Mac's calendars as the app reads them: the permission, the
/// calendars grouped by account, the user's choice for each and the meetings
/// he is not going to, kept in the local store, and today's meetings.
///
/// It reads calendars only while the permission is allowed, and asks for it
/// only through ``connect()``. Refused, it lists none.
@MainActor
@Observable
public final class CalendarConnection {
    /// The permission, as last read.
    public private(set) var access: CalendarAccess
    /// The calendars, grouped by account, while the permission is allowed.
    public private(set) var groups: [CalendarGroup] = []
    /// The user's choices, as last read or changed. None while the permission is not allowed.
    public internal(set) var choices = CalendarChoices([])
    /// The meetings of the day that held the clock's moment at the last
    /// reading, or `nil` when the connection has no clock, the permission is
    /// not allowed, or no listed calendar counts. Everything about meetings
    /// is left out of the interface while it is `nil`.
    public private(set) var today: MeetingDay?
    /// How many times the calendars were read, the meetings he is not
    /// going to changed, or an adjustment of the plan was undone, so a view
    /// that reads another day with ``days(in:calendar:)``, or the plan, can
    /// read it again after each change.
    public internal(set) var readings = 0
    /// The latest time meetings took from the plan, see
    /// ``DayPlanner/makeRoom(for:now:)``, which its line tells of and Undo
    /// puts back, or `nil`. Kept in memory only, so a quit drops it and the
    /// plan stays as it is. A newer one replaces it, and an undo drops it,
    /// as a reading does once the plan changed so it can no longer be undone.
    public internal(set) var planAdjustment: RoomAdjustment?

    @ObservationIgnored private let permission: any CalendarPermission
    @ObservationIgnored let reader: any CalendarReading
    @ObservationIgnored let context: ModelContext
    @ObservationIgnored let clock: (calendar: Calendar, now: () -> Date)?
    @ObservationIgnored let synced: ModelContext?
    /// The days from today to the last planned one and their events, as
    /// the last reading gave them, so a "Not going" mark makes room again
    /// without reading, or `nil` until a reading for the plan.
    @ObservationIgnored var planEvents: (interval: DateInterval, events: [CalendarEvent])?

    /// The calendars of `reader`, read while `permission` allows, with the
    /// choices and the "Not going" marks kept in `context`, a context of the
    /// local store. With `today`, each reading also reads the meetings of
    /// the day that holds `today.now()` in `today.calendar`, see ``today``.
    /// With `synced`, a context of the synced store, a meeting it tracks is
    /// never skipped, see ``MeetingSkips``.
    ///
    /// Reads the permission at once, which asks nothing.
    public init(
        permission: any CalendarPermission, reader: any CalendarReading, context: ModelContext,
        today: (calendar: Calendar, now: () -> Date)? = nil, synced: ModelContext? = nil,
    ) {
        self.permission = permission
        self.reader = reader
        self.context = context
        clock = today
        self.synced = synced
        access = permission.access()
    }

    /// Reads the permission and, while it is allowed, the calendars, the
    /// choices and today's meetings again, then the meetings of the days
    /// from today to the last planned one, and makes room in the plan for
    /// them, see ``DayPlanner/makeRoom(for:now:)``. Asks nothing.
    public func reload() async throws {
        defer { readings += 1 }
        access = permission.access()
        guard access == .allowed else {
            groups = []
            choices = CalendarChoices([])
            today = nil
            return
        }
        let calendars = try await reader.calendars()
        // Read after the wait, so a choice saved meanwhile is in.
        let kept = try context.fetch(FetchDescriptor<CalendarChoice>())
        groups = CalendarGroup.grouping(calendars, choices: kept)
        choices = try CalendarChoices(kept, months: context.fetch(FetchDescriptor<MeetingsMonth>()))
        today = try await meetingsToday()
        try await readPlanDays()
    }

    /// Reads as ``reload()`` does, asks the accounts once to fetch afresh
    /// while the permission is allowed, then reads again at every change of
    /// the calendars, until the task that calls it is cancelled.
    ///
    /// A reading that fails, the first one too, goes to `onFailure` for the
    /// caller to log, and following goes on, so the next change reads again.
    /// It throws nothing today. The signature stays throwing so its callers
    /// keep handling an error, should a later reading need to end it.
    public func follow(onFailure: (any Error) -> Void = { _ in }) async throws {
        // Made first, so a change during the first reading is not missed.
        let changes = reader.changes()
        await read(onFailure: onFailure)
        await refetch()
        for await _ in changes {
            await read(onFailure: onFailure)
        }
    }

    /// Reads as ``reload()`` does, and hands an error to `onFailure`.
    private func read(onFailure: (any Error) -> Void) async {
        do {
            try await reload()
        } catch {
            onFailure(error)
        }
    }

    /// Asks the accounts once to fetch afresh, while the permission is
    /// allowed. What they fetch arrives as a change, which ``follow()`` reads.
    public func refetch() async {
        if access == .allowed {
            await reader.refetch()
        }
    }

    /// The meetings of the day that holds the clock's moment, read from the
    /// listed calendars that count only, or `nil` without a clock or with no
    /// such calendar.
    private func meetingsToday() async throws -> MeetingDay? {
        guard let clock else { return nil }
        let counted = Set(groups.flatMap(\.rows).filter(\.isCounted).map(\.id))
        guard !counted.isEmpty else { return nil }
        let now = clock.now()
        let events = try await reader.events(
            touching: MeetingDay.bounds(ofDayContaining: now, in: clock.calendar), in: counted,
        )
        return try MeetingDay(now, in: clock.calendar, events: events, choices: choices, skips: skips(of: events))
    }

    /// The "Not going" marks that name any of `events`, each tracked one
    /// read from the synced store, see ``MeetingSkips``.
    func skips(of events: [CalendarEvent]) throws -> MeetingSkips {
        try MeetingSkips(marksIn: context, for: events, trackedIn: synced)
    }

    /// Keeps `attendance` for `meeting` on this Mac, see
    /// ``Attendance/apply(to:in:)``, then sets today's meetings apart again
    /// at once, see ``reskip()``. Nothing is written to a calendar. When the
    /// save fails, nothing changes.
    public func mark(_ attendance: Attendance, _ meeting: CalendarEvent) throws {
        try attendance.apply(to: meeting, in: context)
        try reskip()
    }

    /// Sets the meetings he is not going to apart again in ``today``, from
    /// the marks and the tracked meetings as they stand, without reading the
    /// calendars, makes room in the plan again, see ``DayPlanner/makeRoom(for:now:)``, and
    /// counts it as a reading, so the other days shown are read again. Call
    /// it after a mark changed, or after a meeting stopped being tracked,
    /// which a series mark then skips.
    public func reskip() throws {
        defer { readings += 1 }
        guard let today else { return }
        let events = today.meetings + today.skipped + today.outOfOffice
        self.today = try MeetingDay(
            today.bounds.start, in: today.calendar, events: events, choices: today.choices, skips: skips(of: events),
        )
        try makeRoom()
    }

    /// The days of `interval` in `calendar`, from midnight to midnight, each
    /// with the events of the listed calendars that count, read once now, so
    /// History marks a past day's Out of office without keeping it. While the
    /// permission is not allowed, or no listed calendar counts, the days have
    /// none, and only days off by hand show.
    public func days(in interval: DateInterval, calendar: Calendar) async throws -> [MeetingDay] {
        let counted = access == .allowed ? Set(groups.flatMap(\.rows).filter(\.isCounted).map(\.id)) : []
        let events = counted.isEmpty ? [] : try await reader.events(touching: interval, in: counted)
        // Read after the wait, so a choice or a mark saved meanwhile is in.
        return try MeetingDay.days(
            in: interval, calendar: calendar, events: events, choices: choices, skips: skips(of: events),
        )
    }

    /// Asks for the permission when nobody asked yet, then reads as
    /// ``reload()`` does. The one place the app asks: "Connect calendars".
    public func connect() async throws {
        guard permission.access() == .notAsked else { return try await reload() }
        access = await permission.requestAccess()
        try await reload()
    }

    /// Keeps whether the calendar `calendarID` counts.
    public func setCounted(_ isCounted: Bool, calendarID: String) throws {
        try change(calendarID) { $0.isCounted = isCounted }
    }

    /// Keeps the workspace `workspaceID` for the calendar `calendarID`, or
    /// none. Another workspace than before sets its meetings back to Ask
    /// each time, and drops its one issue and the issue of every month.
    public func setWorkspace(_ workspaceID: UUID?, calendarID: String) throws {
        let months = try context.fetch(FetchDescriptor<MeetingsMonth>(
            predicate: #Predicate { $0.calendarID == calendarID },
        ))
        try change(calendarID) { choice in
            guard choice.workspaceID != workspaceID else { return }
            choice.workspaceID = workspaceID
            choice.meetingsMode = .askEachTime
            choice.meetingsProjectID = nil
            choice.meetingsIssueKey = nil
            for month in months where !month.isDeleted {
                context.delete(month)
            }
        }
    }

    /// Changes every choice for `calendarID` by `edit`, or a new one when it
    /// has none, so it keeps one choice, and saves. The listed row and
    /// ``choices`` follow. When the save fails, nothing changes.
    func change(_ calendarID: String, by edit: (CalendarChoice) -> Void) throws {
        var choices = try context.fetch(FetchDescriptor<CalendarChoice>(
            predicate: #Predicate { $0.calendarID == calendarID },
        ))
        if choices.isEmpty {
            let choice = CalendarChoice(calendarID: calendarID, isCounted: false, workspaceID: nil)
            context.insert(choice)
            choices = [choice]
        }
        choices.forEach(edit)
        try saveOrRollBack()
        for group in groups.indices {
            for row in groups[group].rows.indices where groups[group].rows[row].id == calendarID {
                groups[group].rows[row].isCounted = choices[0].isCounted
                groups[group].rows[row].workspaceID = choices[0].workspaceID
            }
        }
    }

    /// Saves the local store, then reads ``choices`` again while the
    /// permission is allowed. When the save fails, nothing changes.
    func saveOrRollBack() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        if access == .allowed {
            let kept = try context.fetch(FetchDescriptor<CalendarChoice>())
            choices = try CalendarChoices(kept, months: context.fetch(FetchDescriptor<MeetingsMonth>()))
        }
    }
}
