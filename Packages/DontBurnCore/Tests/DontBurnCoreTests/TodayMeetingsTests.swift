@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #128: the connection reads today's meetings, from the listed calendars
// that count only, and follows a moved meeting. Nothing here touches EventKit.

/// A clock the test moves by hand.
private final class HandClock {
    var now: Date

    init(_ now: Date) {
        self.now = now
    }
}

/// Keeps `choices` in `context`, a context of the local store.
private func keep(_ choices: [CalendarChoice], in context: ModelContext) throws {
    for choice in choices {
        context.insert(choice)
    }
    try context.save()
}

/// Choices that count both sample calendars, Acme's in `acme` and Globex's in `globex`.
private func bothCountedChoices(acme: UUID? = acmeWorkspace, globex: UUID? = globexWorkspace) -> [CalendarChoice] {
    [
        CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acme),
        CalendarChoice(calendarID: globexProjects, isCounted: true, workspaceID: globex),
    ]
}

/// A connection to `reader` whose clock is `now` in `calendar`, Prague unless said otherwise.
@MainActor
private func connection(
    _ permission: FakeCalendarPermission, reader: any CalendarReading, context: ModelContext,
    calendar: Calendar = prague, now: @escaping () -> Date,
) -> CalendarConnection {
    CalendarConnection(permission: permission, reader: reader, context: context, today: (calendar, now))
}

// MARK: - When there is no today

@MainActor
@Test func `without a clock there is no today, and no event is read, though both calendars count`() async throws {
    let context = try localCalendarContext()
    try keep(bothCountedChoices(), in: context)
    let reader = CountingCalendarReader()
    let calendars = CalendarConnection(permission: FakeCalendarPermission(.allowed), reader: reader, context: context)

    try await calendars.reload()

    #expect(calendars.today == nil)
    #expect(calendars.choices == bothCounted)
    #expect(reader.eventReadings.isEmpty)
}

@MainActor
@Test(arguments: [CalendarAccess.refused, .notAsked])
func `while the permission is not allowed there is no today and no choice, and no event is read`(
    access: CalendarAccess,
) async throws {
    let context = try localCalendarContext()
    try keep(bothCountedChoices(), in: context)
    let permission = FakeCalendarPermission(access)
    let reader = CountingCalendarReader()
    let calendars = connection(permission, reader: reader, context: context) { monday(9, 10) }

    try await calendars.reload()
    #expect(calendars.today == nil)
    #expect(reader.eventReadings.isEmpty)

    permission.set(.allowed)
    try await calendars.reload()
    #expect(calendars.today?.bounds == MeetingDay.bounds(ofDayContaining: monday(12), in: prague))

    permission.set(access)
    try await calendars.reload()
    #expect(calendars.today == nil)
    #expect(calendars.choices == CalendarChoices([]))
    #expect(reader.eventReadings == [bothCalendars])
    #expect(permission.requests == 0)
}

@MainActor
@Test func `with no listed calendar that counts there is no today, and no event is read`() async throws {
    let setups: [[CalendarChoice]] = [
        [],
        [
            CalendarChoice(calendarID: acmeTeam, isCounted: false, workspaceID: acmeWorkspace),
            CalendarChoice(calendarID: globexProjects, isCounted: false, workspaceID: nil),
        ],
        // Counted, but for a calendar the reader does not list.
        [CalendarChoice(calendarID: "sample-gone", isCounted: true, workspaceID: acmeWorkspace)],
    ]
    for choices in setups {
        let context = try localCalendarContext()
        try keep(choices, in: context)
        let reader = CountingCalendarReader()
        let calendars = connection(FakeCalendarPermission(.allowed), reader: reader, context: context) {
            monday(9, 10)
        }

        try await calendars.reload()

        #expect(calendars.groups.count == 2)
        #expect(calendars.today == nil)
        #expect(reader.eventReadings.isEmpty)
    }
}

// MARK: - Reading today

@MainActor
@Test func `only the listed calendars that count are read for today`() async throws {
    let context = try localCalendarContext()
    try keep([
        CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace),
        CalendarChoice(calendarID: globexProjects, isCounted: false, workspaceID: globexWorkspace),
        CalendarChoice(calendarID: "sample-gone", isCounted: true, workspaceID: nil),
    ], in: context)
    let reader = CountingCalendarReader()
    let calendars = connection(FakeCalendarPermission(.allowed), reader: reader, context: context) { monday(9, 10) }

    try await calendars.reload()

    #expect(reader.eventReadings == [[acmeTeam]])
    #expect(calendars.today?.meetings == [])
}

@MainActor
@Test func `today is the day that holds the clock's moment, and a reload follows the clock to the next day`(
) async throws {
    let context = try localCalendarContext()
    try keep(bothCountedChoices(), in: context)
    let clock = HandClock(monday(9, 10))
    let calendars = connection(
        FakeCalendarPermission(.allowed), reader: SampleData.calendarReader(in: prague), context: context,
    ) { clock.now }

    try await calendars.reload()
    let monday = try #require(calendars.today)
    #expect(monday == MeetingDay(
        clock.now, in: prague, events: SampleData.meetings(on: clock.now, in: prague), choices: bothCounted,
    ))
    #expect(monday.meetings.map(\.title) == ["Acme weekly", "Globex planning", "Acme design review"])

    clock.now = local(12, 8, 23, 30)
    try await calendars.reload()
    let tuesday = try #require(calendars.today)
    #expect(tuesday.bounds == MeetingDay.bounds(ofDayContaining: local(12, 8, 12), in: prague))
    #expect(tuesday.meetings.map(\.start) == [local(12, 8, 9, 30), local(12, 8, 10), local(12, 8, 10, 30)])
    #expect(Set(tuesday.meetings.map(\.id)).isDisjoint(with: monday.meetings.map(\.id)))
}

@MainActor
@Test func `the choices and today follow a reload after a calendar is switched on or off`() async throws {
    let context = try localCalendarContext()
    try keep([CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace)], in: context)
    let calendars = connection(
        FakeCalendarPermission(.allowed), reader: SampleData.calendarReader(in: prague), context: context,
    ) { monday(9, 10) }
    try await calendars.reload()
    #expect(calendars.today?.meetings.map(\.title) == ["Acme weekly", "Acme design review"])
    #expect(calendars.choices.workspaceID(ofCalendar: acmeTeam) == acmeWorkspace)
    #expect(!calendars.choices.counts(globexProjects))

    try calendars.setCounted(true, calendarID: globexProjects)
    try await calendars.reload()
    #expect(calendars.choices.counts(globexProjects))
    #expect(calendars.today?.meetings.map(\.title) == ["Acme weekly", "Globex planning", "Acme design review"])

    try calendars.setCounted(false, calendarID: acmeTeam)
    try calendars.setCounted(false, calendarID: globexProjects)
    try await calendars.reload()
    #expect(calendars.today == nil)
    #expect(!calendars.choices.counts(acmeTeam))
}

// MARK: - The time zone

/// Gregorian in Asia/Tokyo, eight hours ahead of Prague in December.
private let tokyo: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
    return calendar
}()

// The app passes `Calendar.autoupdatingCurrent` and reloads at
// `.NSSystemTimeZoneDidChange`. Neither can be driven here without changing
// the time zone of the system or of the whole test process, so these tests
// pin what a reading does with the zone its clock gives.

@MainActor
@Test func `today is the day in the clock's time zone, and a timeline in that zone keeps its meetings`() async throws {
    let context = try localCalendarContext()
    try keep(bothCountedChoices(), in: context)
    let reader = SampleData.calendarReader(in: prague)
    // Monday 20:00 in Prague is Tuesday 4:00 in Tokyo.
    let moment = monday(20)
    let inPrague = connection(FakeCalendarPermission(.allowed), reader: reader, context: context) { moment }
    let inTokyo = connection(FakeCalendarPermission(.allowed), reader: reader, context: context, calendar: tokyo) {
        moment
    }

    try await inPrague.reload()
    try await inTokyo.reload()

    #expect(inPrague.today?.bounds == MeetingDay.bounds(ofDayContaining: moment, in: prague))
    let tuesday = MeetingDay.bounds(ofDayContaining: moment, in: tokyo)
    #expect(inTokyo.today?.bounds == tuesday)
    #expect(tuesday.start == monday(16))
    // Tokyo's Tuesday holds Prague's Tuesday morning, and none of Monday's meetings.
    #expect(inTokyo.today?.meetings.map(\.start) == [local(12, 8, 9, 30), local(12, 8, 10), local(12, 8, 10, 30)])
    let desk = try Desk()
    let kept = try DayTimeline(
        day: moment, entries: [], meetings: inTokyo.today, choices: inTokyo.choices, in: desk.context, now: moment,
        calendar: tokyo,
    )
    let dropped = try DayTimeline(
        day: moment, entries: [], meetings: inTokyo.today, choices: inTokyo.choices, in: desk.context, now: moment,
        calendar: prague,
    )
    #expect(kept.items.count == 3)
    #expect(dropped.items.isEmpty)
}

// MARK: - A moved meeting

@MainActor
@Test(.timeLimit(.minutes(1)))
func `a meeting moved in the calendar moves in today and on the timeline while the connection follows`() async throws {
    let (heard, hearing) = AsyncStream<CalendarStep>.makeStream()
    var steps = heard.makeAsyncIterator()
    let desk = try Desk()
    let context = try localCalendarContext()
    try keep([CalendarChoice(calendarID: acmeTeam, isCounted: true, workspaceID: desk.acme.id)], in: context)
    let reader = SampleData.calendarReader(in: prague)
    let calendars = connection(FakeCalendarPermission(.allowed, reads: hearing), reader: reader, context: context) {
        monday(9, 10)
    }
    #expect(await steps.next() == .permissionRead)
    try await calendars.reload()
    #expect(await steps.next() == .permissionRead)
    let weekly = try #require(calendars.today?.meetings.first { $0.title == "Acme weekly" })
    #expect(try meetingStarts(on: desk, calendars) == [
        "Acme weekly": monday(9, 30), "Acme design review": monday(10, 30),
    ])

    let following = Task {
        do {
            try await calendars.follow()
        } catch {
            Issue.record(error)
        }
        hearing.yield(.ended)
    }
    // Each wait ends on the step itself, or with nil when the time limit cancels the test.
    #expect(await steps.next() == .permissionRead)
    reader.save(CalendarEvent(
        id: weekly.id, calendarID: weekly.calendarID, title: weekly.title, start: monday(14), end: monday(14, 30),
    ))
    #expect(await steps.next() == .permissionRead)
    following.cancel()
    #expect(await steps.next() == .ended)

    #expect(calendars.today?.meetings.map(\.title) == ["Acme design review", "Acme weekly"])
    #expect(try meetingStarts(on: desk, calendars) == ["Acme weekly": monday(14), "Acme design review": monday(10, 30)])
}

/// Each meeting's start on Monday's timeline, read from `desk` with the
/// meetings and choices of `calendars`, by title. Each is in Acme.
@MainActor
private func meetingStarts(on desk: Desk, _ calendars: CalendarConnection) throws -> [String: Date] {
    let timeline = try DayTimeline(
        day: monday(12), entries: [], meetings: calendars.today, choices: calendars.choices, in: desk.context,
        now: monday(9, 10), calendar: prague,
    )
    var starts: [String: Date] = [:]
    for item in timeline.items {
        guard case let .meeting(meeting) = item.kind else { continue }
        #expect(item.workspace === desk.acme)
        starts[meeting.title] = item.start
    }
    return starts
}
