#if DEBUG
import Foundation
import SwiftData
import Synchronization

/// A calendar reader that serves calendars and events kept in memory, with
/// no EventKit and no I/O, for tests and the sample data.
///
/// Its events are those it was given or ``save(_:)`` kept, and those
/// `generated` makes for the interval asked. ``SampleData/calendarReader(in:)``
/// serves a day of sample meetings on any day. With nothing given, it lists
/// no calendar and no event.
public final class SampleCalendar: CalendarReading {
    private struct State {
        var calendars: [EventCalendar]
        var events: [CalendarEvent]
        var watchers: [Int: AsyncStream<Void>.Continuation] = [:]
        var nextWatcher = 0
    }

    private let state: Mutex<State>
    private let generated: @Sendable (DateInterval) -> [CalendarEvent]

    /// A reader of `calendars` that serves `events`, and the events
    /// `generated` makes for each interval asked.
    public init(
        calendars: [EventCalendar] = [],
        events: [CalendarEvent] = [],
        generated: @escaping @Sendable (DateInterval) -> [CalendarEvent] = { _ in [] },
    ) {
        state = Mutex(State(calendars: calendars, events: events))
        self.generated = generated
    }

    /// The calendars it was given.
    public func calendars() async throws -> [EventCalendar] {
        state.withLock { $0.calendars }
    }

    /// Its kept and generated events in the calendars of `calendarIDs` that
    /// lie at least partly inside `interval`. A kept event takes the place of
    /// a generated one with its ``CalendarEvent/id``. With no identifier it
    /// lists none, and generates none.
    public func events(touching interval: DateInterval, in calendarIDs: Set<String>) async throws -> [CalendarEvent] {
        guard !calendarIDs.isEmpty else { return [] }
        let kept = state.withLock { $0.events }
        let made = generated(interval).filter { event in !kept.contains { $0.id == event.id } }
        return (kept + made).filter {
            calendarIDs.contains($0.calendarID) && $0.start < interval.end && $0.end > interval.start
        }
    }

    /// A new stream that yields once for each ``save(_:)``, from the moment it
    /// is made, so a test can wait for the change itself.
    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let watcher = state.withLock { state in
            let watcher = state.nextWatcher
            state.nextWatcher += 1
            state.watchers[watcher] = continuation
            return watcher
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.state.withLock { $0.watchers.removeValue(forKey: watcher) }
        }
        return stream
    }

    /// Keeps `event`, in place of any event with its ``CalendarEvent/id``,
    /// and tells every stream from ``changes()``.
    public func save(_ event: CalendarEvent) {
        change { events in
            events.removeAll { $0.id == event.id }
            events.append(event)
        }
    }

    /// Takes away the kept event whose ``CalendarEvent/id`` is `id`, as if
    /// it were deleted from its calendar, and tells every stream from
    /// ``changes()``. A generated event stays.
    public func remove(_ id: String) {
        change { $0.removeAll { $0.id == id } }
    }

    /// Changes the kept events with `edit`, then tells every stream from ``changes()``.
    private func change(_ edit: (inout [CalendarEvent]) -> Void) {
        let watchers = state.withLock { state in
            edit(&state.events)
            return Array(state.watchers.values)
        }
        for watcher in watchers {
            watcher.yield()
        }
    }
}

public extension SampleData {
    /// The sample calendars: one for Acme and one for Globex, in invented accounts.
    static let calendars = [
        EventCalendar(
            id: "sample-acme-team", title: "Acme team", account: "Acme",
            color: CalendarColor(red: 0.0, green: 0.48, blue: 1.0),
        ),
        EventCalendar(
            id: "sample-globex-projects", title: "Globex projects", account: "Globex",
            color: CalendarColor(red: 1.0, green: 0.58, blue: 0.0),
        ),
    ]

    /// Counts both sample ``calendars``, Acme team for the workspace Acme
    /// and Globex projects for Globex, found by name in `workspaces`, and
    /// records the choices in `context`, a context of the local store.
    ///
    /// Pass a local store in memory, so nothing reaches the store on disk. A
    /// workspace that is not found leaves its calendar in none.
    static func seedCalendarChoices(into context: ModelContext, workspaces: ModelContext) throws {
        let ids = try Dictionary(
            workspaces.fetch(FetchDescriptor<Workspace>()).map { ($0.name, $0.id) },
            uniquingKeysWith: { first, _ in first },
        )
        for (calendar, workspace) in zip(calendars, ["Acme", "Globex"]) {
            context.insert(CalendarChoice(calendarID: calendar.id, isCounted: true, workspaceID: ids[workspace]))
        }
        try context.save()
    }

    /// The sample calendars as the app reads them, from
    /// ``calendarReader(in:)`` with hours read in `calendar`, the choices
    /// kept in `context`, and a stand-in permission that starts as `access`
    /// and never reaches macOS. With `now`, it also reads the meetings of the
    /// day that holds it, see ``CalendarConnection/today``. It also serves
    /// `events`, such as ``outOfOffice(_:on:in:)``. With `synced`, a meeting
    /// that store tracks is never skipped.
    @MainActor
    static func calendarConnection(
        access: CalendarAccess, context: ModelContext, calendar: Calendar, now: (() -> Date)? = nil,
        events: [CalendarEvent] = [], synced: ModelContext? = nil,
    ) -> CalendarConnection {
        CalendarConnection(
            permission: StandInCalendarPermission(access), reader: calendarReader(in: calendar, events: events),
            context: context, today: now.map { (calendar, $0) }, synced: synced,
        )
    }

    /// A reader of the sample ``calendars`` that serves ``meetings(on:in:)``
    /// on every day it is asked about, with hours read in `calendar`, for the
    /// sample data, and `events` beside them. Each call gives a new reader,
    /// whose saved events are its own. Nothing counts until a
    /// ``CalendarChoice`` says so.
    static func calendarReader(in calendar: Calendar, events: [CalendarEvent] = []) -> SampleCalendar {
        SampleCalendar(calendars: calendars, events: events) { interval in
            var meetings: [CalendarEvent] = []
            var day = calendar.startOfDay(for: interval.start)
            while day < interval.end {
                meetings += self.meetings(on: day, in: calendar)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
                day = next
            }
            return meetings
        }
    }

    /// A day of invented meetings on the day that holds `day`, with hours
    /// read in `calendar`, one of each kind the rules tell apart.
    ///
    /// Acme weekly from 9:30 to 10:00, accepted, which repeats: its series
    /// key is `sample-acme-weekly`, and its key that with the occurrence's
    /// start, as EventKit's adapter makes one. Globex planning from 10:00
    /// to 11:00, answered maybe, which touches it, and Acme design review
    /// from 10:30 to 11:30, not answered, which overlaps it, so when both
    /// calendars count the morning is busy from 9:30 to 11:30. Globex all
    /// hands from 13:00 to 14:00, which he declined, the all-day Acme offsite,
    /// and Acme focus time from 15:00 to 16:00, free with nobody else
    /// invited, are no meetings. None of the others repeats. Each event's id
    /// holds its day, so it differs from day to day.
    static func meetings(on day: Date, in calendar: Calendar) -> [CalendarEvent] {
        let bounds = MeetingDay.bounds(ofDayContaining: day, in: calendar)
        let acme = calendars[0].id
        let globex = calendars[1].id
        let stamp = Int(bounds.start.timeIntervalSince1970)

        // An event from `time`, an hour and a minute, lasting `minutes`, of
        // the series `series` when it repeats.
        func event(
            _ name: String, _ calendarID: String, _ time: (Int, Int), _ minutes: Int,
            answer: InvitationAnswer = .accepted, alone: Bool = false, series: String? = nil,
        ) -> CalendarEvent? {
            guard let start = calendar.date(bySettingHour: time.0, minute: time.1, second: 0, of: bounds.start),
                  let end = calendar.date(byAdding: .minute, value: minutes, to: start)
            else { return nil }
            return CalendarEvent(
                id: "sample-\(name.lowercased().replacing(" ", with: "-"))-\(stamp)",
                key: series.map { "\($0) \(Int(start.timeIntervalSince1970))" }, seriesKey: series,
                calendarID: calendarID, title: name, start: start, end: end, answer: answer,
                availability: alone ? .free : .busy, hasOtherAttendees: !alone,
            )
        }

        let timed = [
            event("Acme weekly", acme, (9, 30), 30, series: "sample-acme-weekly"),
            event("Globex planning", globex, (10, 0), 60, answer: .tentative),
            event("Acme design review", acme, (10, 30), 60, answer: .unanswered),
            event("Globex all hands", globex, (13, 0), 60, answer: .declined),
            event("Acme focus time", acme, (15, 0), 60, answer: .notAnInvitation, alone: true),
        ].compactMap(\.self)
        let offsite = CalendarEvent(
            id: "sample-acme-offsite-\(stamp)", calendarID: acme, title: "Acme offsite",
            start: bounds.start, end: bounds.end, isAllDay: true, answer: .notAnInvitation,
        )
        return timed + [offsite]
    }
}

/// The Out of office the Dev build adds to the sample data with
/// `-DontBurnSampleTimeOff`, on the sample's day and the day before, so each
/// state of a day off can be looked at, in History too. The day before,
/// Globex's was worked anyway. Without the argument the sample is as it was.
///
/// The raw values are the values the argument takes.
public enum SampleTimeOff: String, Sendable {
    /// Globex is out of office all day, and the other workspaces start as usual.
    case globex
    /// Acme and Globex are out of office all day in their calendars, and
    /// Personal, which has none, has the day off by hand, so the whole day is off.
    case every
    /// Globex is out of office for the morning, from 9:00 to 13:00.
    case halfDay = "half-day"

    /// The case `raw` names, or `nil` for any other value, or one longer
    /// than 16 characters, which is not read at all.
    public init?(launchArgument raw: String?) {
        guard let raw, raw.utf8.count <= 16 else { return nil }
        self.init(rawValue: raw)
    }
}

public extension SampleData {
    /// The Out of office entries of `timeOff` in the sample ``calendars``, on
    /// the day that holds `day` and on the day before, with hours read in
    /// `calendar`. Each is titled "Out of office" and shows as unavailable.
    static func outOfOffice(_ timeOff: SampleTimeOff, on day: Date, in calendar: Calendar) -> [CalendarEvent] {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: day)
        return outOfOfficeEntries(timeOff, on: day, in: calendar)
            + (yesterday.map { outOfOfficeEntries(timeOff, on: $0, in: calendar) } ?? [])
    }

    /// The entries of ``outOfOffice(_:on:in:)`` on the day that holds `day` alone.
    private static func outOfOfficeEntries(
        _ timeOff: SampleTimeOff, on day: Date, in calendar: Calendar,
    ) -> [CalendarEvent] {
        let bounds = MeetingDay.bounds(ofDayContaining: day, in: calendar)
        let stamp = Int(bounds.start.timeIntervalSince1970)
        func entry(_ name: String, _ calendarID: String, _ start: Date, _ end: Date, allDay: Bool) -> CalendarEvent {
            CalendarEvent(
                id: "sample-out-of-office-\(name)-\(stamp)", calendarID: calendarID, title: "Out of office",
                start: start, end: end, isAllDay: allDay, answer: .notAnInvitation, availability: .unavailable,
            )
        }
        switch timeOff {
        case .globex:
            return [entry("globex", calendars[1].id, bounds.start, bounds.end, allDay: true)]
        case .every:
            return [
                entry("acme", calendars[0].id, bounds.start, bounds.end, allDay: true),
                entry("globex", calendars[1].id, bounds.start, bounds.end, allDay: true),
            ]
        case .halfDay:
            guard let start = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: bounds.start),
                  let end = calendar.date(bySettingHour: 13, minute: 0, second: 0, of: bounds.start)
            else { return [] }
            return [entry("globex-morning", calendars[1].id, start, end, allDay: false)]
        }
    }

    /// Marks the sample workspace Globex's Out of office of `timeOff` on the
    /// day before `now` worked anyway, and for ``SampleTimeOff/every`` takes
    /// the day that holds `now` in `calendar` off by hand for Personal. Pass
    /// the sample store in memory.
    static func seedTimeOff(
        _ timeOff: SampleTimeOff, into context: ModelContext, now: Date, calendar: Calendar,
    ) throws {
        let workspaces = try context.fetch(FetchDescriptor<Workspace>())
        let planner = TimeOffPlanner(context: context)
        let globex = workspaces.first { $0.name == "Globex" }
        if let globex, let yesterday = calendar.date(byAdding: .day, value: -1, to: now) {
            let choices = CalendarChoices([
                CalendarChoice(calendarID: calendars[1].id, isCounted: true, workspaceID: globex.id),
            ])
            let entries = outOfOfficeEntries(timeOff, on: yesterday, in: calendar)
            let day = MeetingDay(yesterday, in: calendar, events: entries, choices: choices)
            for mark in try TimeOffDay(day, in: context).marks {
                try planner.markWorkedAnyway(mark)
            }
        }
        if timeOff == .every, let personal = workspaces.first(where: { $0.name == "Personal" }) {
            try planner.takeDayOff(now, in: calendar, for: personal)
        }
    }
}
#endif
