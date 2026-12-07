@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #127. Nothing here touches EventKit or asks macOS for anything: the
// permission and the calendars are the stand-ins of CalendarConnectionFixture.

// MARK: - Grouping

@Test func `calendars are grouped by account, accounts and calendars sorted as Finder sorts names`() {
    let groups = CalendarGroup.grouping([
        namedCalendar("globex", "Globex projects", in: "Globex"),
        namedCalendar("acme-10", "Team 10", in: "Acme"),
        namedCalendar("acme-2", "team 2", in: "Acme"),
        namedCalendar("board-10", "Board", in: "Acme 10"),
        namedCalendar("home-b", "Home", in: "Personal"),
        namedCalendar("board-2", "Board", in: "Acme 2"),
        namedCalendar("home-a", "Home", in: "Personal"),
    ], choices: [])

    #expect(groups.map(\.account) == ["Acme", "Acme 2", "Acme 10", "Globex", "Personal"])
    #expect(groups.map { $0.rows.map(\.id) } == [["acme-2", "acme-10"], ["board-2"], ["board-10"], ["globex"], [
        "home-a", "home-b",
    ]])
}

@Test func `accounts whose names differ only in case each keep one group`() {
    let groups = CalendarGroup.grouping([
        namedCalendar("upper-b", "Beta", in: "Acme"),
        namedCalendar("lower-a", "Alpha", in: "acme"),
        namedCalendar("upper-a", "Alpha", in: "Acme"),
    ], choices: [])

    #expect(groups.count == 2)
    #expect(Set(groups.map(\.account)) == ["Acme", "acme"])
    #expect(groups.allSatisfy { group in group.rows.allSatisfy { $0.calendar.account == group.account } })
}

@Test func `a calendar without a choice is off in no workspace, and of two choices for one calendar the first wins`() {
    let choices = [
        CalendarChoice(calendarID: globexProjects, isCounted: true, workspaceID: globexWorkspace),
        CalendarChoice(calendarID: globexProjects, isCounted: false, workspaceID: acmeWorkspace),
    ]

    #expect(listedRows(CalendarGroup.grouping(SampleData.calendars, choices: choices)) == [
        CalendarRow(calendar: sampleAcmeCalendar, isCounted: false, workspaceID: nil),
        CalendarRow(calendar: sampleGlobexCalendar, isCounted: true, workspaceID: globexWorkspace),
    ])
    #expect(CalendarGroup.grouping([], choices: choices).isEmpty)
}

// MARK: - The stand-ins

@Test(arguments: [
    (CalendarAccess.notAsked, CalendarAccess.allowed),
    (.allowed, .allowed),
    (.refused, .refused),
])
func `the stand-in permission turns not asked into allowed when asked, and keeps a refusal`(
    before: CalendarAccess, after: CalendarAccess,
) async {
    let permission = StandInCalendarPermission(before)
    #expect(permission.access() == before)

    #expect(await permission.requestAccess() == after)
    #expect(permission.access() == after)
    #expect(await permission.requestAccess() == after)
}

@Test(arguments: [
    ("notAsked", CalendarAccess.notAsked),
    ("allowed", .allowed),
    ("refused", .refused),
])
func `the calendar access argument names not asked, allowed or refused`(raw: String, access: CalendarAccess) {
    #expect(CalendarAccess(launchArgument: raw) == access)
}

@Test(arguments: [
    nil, "", "Allowed", "ALLOWED", "notasked", "denied", "YES", " allowed", "allowed ",
    String(repeating: "a", count: 17), "allowed" + String(repeating: " ", count: 10),
    String(repeating: "refused", count: 10000),
])
func `any other calendar access argument, or one over 16 characters, stands in for nothing`(raw: String?) {
    #expect(CalendarAccess(launchArgument: raw) == nil)
}

/// 2026-01-15 08:41:30 UTC, the sample data's now.
private let sampleNow = Date(timeIntervalSince1970: 1_768_466_490)

@Test func `the sample choices count Acme team in Acme and Globex projects in Globex`() throws {
    let workspaces = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: workspaces, now: sampleNow)
    let local = try localCalendarContext()

    try SampleData.seedCalendarChoices(into: local, workspaces: workspaces)

    let named = try workspaces.fetch(FetchDescriptor<Workspace>())
    let acme = try #require(named.first { $0.name == "Acme" })
    let globex = try #require(named.first { $0.name == "Globex" })
    let choices = try local.fetch(FetchDescriptor<CalendarChoice>())
    #expect(choices.count == 2)
    #expect(listedRows(CalendarGroup.grouping(SampleData.calendars, choices: choices)) == [
        CalendarRow(calendar: sampleAcmeCalendar, isCounted: true, workspaceID: acme.id),
        CalendarRow(calendar: sampleGlobexCalendar, isCounted: true, workspaceID: globex.id),
    ])
}

@Test func `a sample workspace that is missing leaves its calendar counted in no workspace`() throws {
    let local = try localCalendarContext()

    try SampleData.seedCalendarChoices(into: local, workspaces: ModelContext(ModelStore.inMemory()))

    let choices = try local.fetch(FetchDescriptor<CalendarChoice>())
    #expect(listedRows(CalendarGroup.grouping(SampleData.calendars, choices: choices)) == [
        CalendarRow(calendar: sampleAcmeCalendar, isCounted: true, workspaceID: nil),
        CalendarRow(calendar: sampleGlobexCalendar, isCounted: true, workspaceID: nil),
    ])
}

@Test(.timeLimit(.minutes(1)))
func `a stream of changes from the sample calendar ends when the task that reads it is cancelled`() async {
    let reader = SampleCalendar(calendars: SampleData.calendars)
    let changes = reader.changes()
    let (heard, hearing) = AsyncStream<CalendarStep>.makeStream()
    var steps = heard.makeAsyncIterator()
    let reading = Task {
        for await _ in changes {
            hearing.yield(.change)
        }
        hearing.yield(.ended)
    }

    reader.save(calendarEvent("Acme weekly", monday(9, 30), monday(10)))
    #expect(await steps.next() == .change)
    reading.cancel()

    #expect(await steps.next() == .ended)
}
