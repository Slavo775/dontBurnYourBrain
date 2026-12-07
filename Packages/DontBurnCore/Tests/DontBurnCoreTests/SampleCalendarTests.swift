@testable import DontBurnCore
import Foundation
import Synchronization
import Testing

// Card #126: the calendar reader kept in memory, for tests and the sample
// data, and the sample day of invented meetings for Acme and Globex.

/// The day that holds `date` in Prague.
private func dayOf(_ date: Date) -> DateInterval {
    MeetingDay.bounds(ofDayContaining: date, in: prague)
}

/// `hour`:`minute` on the Prague day that holds `date`.
private func clock(_ hour: Int, _ minute: Int, on date: Date) throws -> Date {
    try #require(prague.date(bySettingHour: hour, minute: minute, second: 0, of: date))
}

// MARK: - The reader kept in memory

@Test func `a sample calendar given nothing lists no calendar and no event`() async throws {
    let reader = SampleCalendar()

    #expect(try await reader.calendars() == [])
    #expect(try await reader.events(touching: dayOf(monday(12)), in: bothCalendars) == [])
}

@Test func `events are listed whole when they touch the interval asked, never when they meet its edge`() async throws {
    let before = calendarEvent("Acme breakfast", monday(8), monday(9))
    let inside = calendarEvent("Acme weekly", monday(9), monday(10))
    let after = calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects)
    let release = calendarEvent("Globex release", monday(23), local(12, 8, 1), in: globexProjects)
    let reader = SampleCalendar(calendars: SampleData.calendars, events: [before, inside, after, release])

    #expect(try await reader.events(touching: stretch(monday(9), monday(10)), in: bothCalendars) == [inside])
    #expect(
        try await reader.events(touching: stretch(local(12, 8, 0, 30), local(12, 8, 0, 45)), in: bothCalendars)
            == [release],
    )
    #expect(try await reader.events(touching: dayOf(local(12, 9, 12)), in: bothCalendars) == [])
}

@Test(.timeLimit(.minutes(1)))
func `a save tells every stream of changes made before it, and the saved event is listed`() async throws {
    let reader = SampleCalendar(calendars: SampleData.calendars)
    var first = reader.changes().makeAsyncIterator()
    var second = reader.changes().makeAsyncIterator()
    let weekly = calendarEvent("Acme weekly", monday(9, 30), monday(10))

    let saving = Task { reader.save(weekly) }
    // Each wait ends on the change itself, or with nil when the time limit cancels the test.
    let firstChange: Void? = await first.next()
    let secondChange: Void? = await second.next()
    await saving.value

    #expect(firstChange != nil)
    #expect(secondChange != nil)
    #expect(try await reader.events(touching: dayOf(monday(12)), in: bothCalendars) == [weekly])
}

@Test func `saving an event again keeps only the last one with its id`() async throws {
    let reader = SampleCalendar()
    let moved = calendarEvent("Acme weekly", monday(14), monday(14, 30))

    reader.save(calendarEvent("Acme weekly", monday(9, 30), monday(10)))
    reader.save(moved)

    #expect(try await reader.events(touching: dayOf(monday(12)), in: bothCalendars) == [moved])
}

@Test func `a saved event takes the place of the generated one with its id`() async throws {
    let reader = SampleData.calendarReader(in: prague)
    let weekly = try #require(
        try await reader.events(touching: dayOf(monday(12)), in: bothCalendars).first { $0.title == "Acme weekly" },
    )
    let moved = CalendarEvent(
        id: weekly.id, calendarID: weekly.calendarID, title: weekly.title, start: monday(14), end: monday(14, 30),
    )

    reader.save(moved)

    let events = try await reader.events(touching: dayOf(monday(12)), in: bothCalendars)
    #expect(events.count == 6)
    #expect(events.filter { $0.id == weekly.id } == [moved])
    #expect(
        try await reader.events(touching: stretch(monday(9, 30), monday(10)), in: bothCalendars).map(\.title)
            == ["Acme offsite"],
    )
    #expect(try await reader.events(touching: dayOf(local(12, 8, 12)), in: bothCalendars).count == 6)
}

/// How often a reader's `generated` closure ran.
private final class Generations: Sendable {
    private let count = Mutex(0)

    var value: Int {
        count.withLock { $0 }
    }

    func add() {
        count.withLock { $0 += 1 }
    }
}

@Test func `asked about no calendar, a sample calendar lists no event and generates none`() async throws {
    let generations = Generations()
    let reader = SampleCalendar(
        calendars: SampleData.calendars, events: [calendarEvent("Acme weekly", monday(9, 30), monday(10))],
    ) { interval in
        generations.add()
        return SampleData.meetings(on: interval.start, in: prague)
    }

    #expect(try await reader.events(touching: dayOf(monday(12)), in: []) == [])
    #expect(generations.value == 0)
    #expect(try await reader.events(touching: dayOf(monday(12)), in: [acmeTeam]).count == 5)
    #expect(generations.value == 1)
}

@Test func `a sample calendar lists only the events of the calendars asked about`() async throws {
    let weekly = calendarEvent("Acme weekly", monday(9, 30), monday(10))
    let planning = calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects)
    let reader = SampleCalendar(calendars: SampleData.calendars, events: [weekly, planning])
    let day = dayOf(monday(12))

    #expect(try await reader.events(touching: day, in: [acmeTeam]) == [weekly])
    #expect(try await reader.events(touching: day, in: [globexProjects]) == [planning])
    #expect(try await reader.events(touching: day, in: bothCalendars) == [weekly, planning])
    #expect(try await reader.events(touching: day, in: ["sample-gone"]) == [])
    let globex = try await SampleData.calendarReader(in: prague).events(touching: day, in: [globexProjects])
    #expect(globex.map(\.title) == ["Globex planning", "Globex all hands"])
}

// MARK: - The sample day

@Test func `the sample reader lists the Acme and Globex calendars, each in its own account`() async throws {
    let calendars = try await SampleData.calendarReader(in: prague).calendars()

    #expect(calendars == SampleData.calendars)
    #expect(calendars.map(\.id) == [acmeTeam, globexProjects])
    #expect(calendars.map(\.title) == ["Acme team", "Globex projects"])
    #expect(calendars.map(\.account) == ["Acme", "Globex"])
}

@Test(arguments: [local(12, 7, 12), local(3, 29, 12), local(10, 25, 12)])
func `the sample reader serves six invented meetings on any day, the days the clocks change included`(
    date: Date,
) async throws {
    let events = try await SampleData.calendarReader(in: prague).events(touching: dayOf(date), in: bothCalendars)

    #expect(events.count == 6)
    #expect(Set(events.map(\.id)).count == 6)
    #expect(Set(events.map(\.title)) == [
        "Acme weekly", "Globex planning", "Acme design review", "Globex all hands", "Acme offsite", "Acme focus time",
    ])
    #expect(events.filter(\.countsAsMeeting).map(\.title) == ["Acme weekly", "Globex planning", "Acme design review"])
    #expect(try events.first { $0.title == "Acme weekly" }?.start == clock(9, 30, on: date))
    #expect(events.first { $0.isAllDay }?.start == dayOf(date).start)
    #expect(events.first { $0.isAllDay }?.end == dayOf(date).end)
}

@Test func `the sample meetings' ids differ from day to day`() async throws {
    let reader = SampleData.calendarReader(in: prague)
    let firstDay = try await Set(reader.events(touching: dayOf(local(12, 7, 12)), in: bothCalendars).map(\.id))
    let secondDay = try await Set(reader.events(touching: dayOf(local(12, 8, 12)), in: bothCalendars).map(\.id))

    #expect(firstDay.count == 6)
    #expect(secondDay.count == 6)
    #expect(firstDay.isDisjoint(with: secondDay))
}

@Test func `the sample reader serves each day an interval touches, and only what touches it`() async throws {
    let reader = SampleData.calendarReader(in: prague)
    let twoDays = try await reader.events(touching: stretch(local(12, 7), local(12, 9)), in: bothCalendars)
    let aroundMidnight = try await reader.events(
        touching: stretch(local(12, 7, 23), local(12, 8, 1)), in: bothCalendars,
    )

    #expect(twoDays.count == 12)
    #expect(aroundMidnight.map(\.title) == ["Acme offsite", "Acme offsite"])
    #expect(Set(aroundMidnight.map(\.start)) == [local(12, 7), local(12, 8)])
}

@Test(arguments: [local(12, 7, 12), local(3, 29, 12), local(10, 25, 12)])
func `on a sample day with both calendars counted, the morning is busy from 9:30 to 11:30 and the rest is free`(
    date: Date,
) async throws {
    let events = try await SampleData.calendarReader(in: prague).events(touching: dayOf(date), in: bothCalendars)
    let day = MeetingDay(date, in: prague, events: events, choices: bothCounted)
    let workStart = try clock(9, 0, on: date)
    let workEnd = try clock(17, 0, on: date)
    let busyStart = try clock(9, 30, on: date)
    let busyEnd = try clock(11, 30, on: date)

    #expect(day.meetings.map(\.title) == ["Acme weekly", "Globex planning", "Acme design review"])
    #expect(day.meetings.map { bothCounted.workspaceID(of: $0) } == [acmeWorkspace, globexWorkspace, acmeWorkspace])
    #expect(day.busy == [stretch(busyStart, busyEnd)])
    #expect(day.freeGaps(from: workStart, to: workEnd) == [stretch(workStart, busyStart), stretch(busyEnd, workEnd)])
    #expect(try day.freeUntil(clock(12, 0, on: date), from: workStart, to: workEnd) == workEnd)
}

@Test func `with only the Acme calendar counted, only Acme's meetings make the sample day busy`() async throws {
    let events = try await SampleData.calendarReader(in: prague).events(touching: dayOf(monday(12)), in: bothCalendars)
    let day = meetingDay(events, choices: counting((acmeTeam, acmeWorkspace)))

    #expect(day.meetings.map(\.title) == ["Acme weekly", "Acme design review"])
    #expect(day.busy == [stretch(monday(9, 30), monday(10)), stretch(monday(10, 30), monday(11, 30))])
}
