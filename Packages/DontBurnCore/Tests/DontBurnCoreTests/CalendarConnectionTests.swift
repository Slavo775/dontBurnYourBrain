@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #127. Nothing here touches EventKit or asks macOS for anything: the
// permission and the calendars are the stand-ins of CalendarConnectionFixture.

// MARK: - The permission

@MainActor
@Test(arguments: [CalendarAccess.notAsked, .allowed, .refused])
func `making, reloading and following the connection never asks, and only connecting from not asked asks once`(
    access: CalendarAccess,
) async throws {
    let permission = FakeCalendarPermission(access)
    let calendars = try CalendarConnection(
        permission: permission, reader: CountingCalendarReader(changes: 2), context: localCalendarContext(),
    )

    try await calendars.reload()
    try await calendars.follow()
    #expect(permission.requests == 0)

    try await calendars.connect()
    try await calendars.connect()
    #expect(permission.requests == (access == .notAsked ? 1 : 0))
}

@MainActor
@Test func `connecting from not asked lists the calendars once the owner allows them`() async throws {
    let calendars = try CalendarConnection(
        permission: FakeCalendarPermission(.notAsked, answer: .allowed), reader: CountingCalendarReader(),
        context: localCalendarContext(),
    )
    #expect(calendars.access == .notAsked)
    #expect(calendars.groups.isEmpty)

    try await calendars.connect()

    #expect(calendars.access == .allowed)
    #expect(calendars.groups.map(\.account) == ["Acme", "Globex"])
    #expect(listedRows(calendars.groups).map(\.calendar) == SampleData.calendars)
}

@MainActor
@Test func `after the owner refuses, connecting again asks nothing and lists nothing`() async throws {
    let permission = FakeCalendarPermission(.notAsked, answer: .refused)
    let reader = CountingCalendarReader()
    let calendars = try CalendarConnection(permission: permission, reader: reader, context: localCalendarContext())

    try await calendars.connect()
    try await calendars.connect()
    try await calendars.reload()

    #expect(permission.requests == 1)
    #expect(calendars.access == .refused)
    #expect(calendars.groups.isEmpty)
    #expect(reader.listings == 0)
}

@MainActor
@Test(arguments: [CalendarAccess.notAsked, .allowed, .refused])
func `the calendars are read, and fetched afresh, only while the permission is allowed`(
    access: CalendarAccess,
) async throws {
    let reader = CountingCalendarReader(changes: 2)
    let calendars = try CalendarConnection(
        permission: FakeCalendarPermission(access), reader: reader, context: localCalendarContext(),
    )

    try await calendars.follow()

    let allowed = access == .allowed
    #expect(reader.listings == (allowed ? 3 : 0))
    #expect(reader.refetches == (allowed ? 1 : 0))
    #expect(calendars.groups.count == (allowed ? 2 : 0))
}

@MainActor
@Test func `a permission taken away while the app runs is refused with no calendars on the next reload`() async throws {
    let permission = FakeCalendarPermission(.allowed)
    let reader = CountingCalendarReader()
    let calendars = try CalendarConnection(permission: permission, reader: reader, context: localCalendarContext())
    try await calendars.reload()
    #expect(calendars.groups.count == 2)

    permission.set(.refused)
    try await calendars.reload()

    #expect(calendars.access == .refused)
    #expect(calendars.groups.isEmpty)
    #expect(reader.listings == 1)
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `following reads again at each change of the calendars, and ends when its task is cancelled`() async throws {
    let (heard, hearing) = AsyncStream<CalendarStep>.makeStream()
    var steps = heard.makeAsyncIterator()
    let permission = FakeCalendarPermission(.allowed, reads: hearing)
    let reader = SampleData.calendarReader(in: prague)
    let calendars = try CalendarConnection(permission: permission, reader: reader, context: localCalendarContext())
    #expect(await steps.next() == .permissionRead)

    let following = Task {
        do {
            try await calendars.follow()
        } catch {
            Issue.record(error)
        }
        hearing.yield(.ended)
    }
    // The first reading read the permission as allowed, so it lists both
    // calendars. Only a reading after the change sees the refusal.
    #expect(await steps.next() == .permissionRead)
    permission.set(.refused)
    reader.save(calendarEvent("Acme weekly", monday(9, 30), monday(10)))
    #expect(await steps.next() == .permissionRead)
    following.cancel()

    #expect(await steps.next() == .ended)
    #expect(calendars.access == .refused)
    #expect(calendars.groups.isEmpty)
}

// MARK: - The choices

@MainActor
@Test func `switching a calendar and choosing its workspace keep one choice for it`() async throws {
    let context = try localCalendarContext()
    let calendars = allowedConnection(context)
    try await calendars.reload()

    try calendars.setCounted(true, calendarID: acmeTeam)
    try calendars.setWorkspace(acmeWorkspace, calendarID: acmeTeam)
    try calendars.setCounted(false, calendarID: acmeTeam)

    let choices = try context.fetch(FetchDescriptor<CalendarChoice>())
    #expect(choices.count == 1)
    #expect(choices.first?.calendarID == acmeTeam)
    #expect(choices.first?.isCounted == false)
    #expect(choices.first?.workspaceID == acmeWorkspace)
    #expect(listedRows(calendars.groups) == [
        CalendarRow(calendar: sampleAcmeCalendar, isCounted: false, workspaceID: acmeWorkspace),
        CalendarRow(calendar: sampleGlobexCalendar, isCounted: false, workspaceID: nil),
    ])
}

@MainActor
@Test func `a choice already kept is updated, never joined by a second`() async throws {
    let context = try localCalendarContext()
    let kept = CalendarChoice(calendarID: globexProjects, isCounted: true, workspaceID: globexWorkspace)
    context.insert(kept)
    try context.save()
    let calendars = allowedConnection(context)
    try await calendars.reload()

    try calendars.setWorkspace(nil, calendarID: globexProjects)

    let choices = try context.fetch(FetchDescriptor<CalendarChoice>())
    #expect(choices.map(\.persistentModelID) == [kept.persistentModelID])
    #expect(kept.isCounted)
    #expect(kept.workspaceID == nil)
    let globex = CalendarRow(calendar: sampleGlobexCalendar, isCounted: true, workspaceID: nil)
    #expect(listedRows(calendars.groups).last == globex)
}

@MainActor
@Test func `two choices kept for one calendar both change, so the one listed follows the switch`() throws {
    let context = try localCalendarContext()
    context.insert(CalendarChoice(calendarID: globexProjects, isCounted: false, workspaceID: globexWorkspace))
    context.insert(CalendarChoice(calendarID: globexProjects, isCounted: false, workspaceID: acmeWorkspace))
    try context.save()
    let calendars = allowedConnection(context)

    try calendars.setCounted(true, calendarID: globexProjects)

    let choices = try context.fetch(FetchDescriptor<CalendarChoice>())
    #expect(choices.map(\.isCounted) == [true, true])
}

@MainActor
@Test func `a choice that cannot be saved is rolled back, a new one and a changed one alike`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.url.appending(path: "Store", directoryHint: .isDirectory)
        do {
            let context = try ModelContext(ModelStore.localOnDisk(in: directory))
            context.insert(CalendarChoice(calendarID: acmeTeam, isCounted: false, workspaceID: acmeWorkspace))
            try context.save()
        }
        let readOnly = ModelConfiguration(
            "Local", schema: ModelStore.localSchema, url: directory.appending(path: ModelStore.localFileName),
            allowsSave: false, cloudKitDatabase: .none,
        )
        let context = try ModelContext(ModelContainer(for: ModelStore.localSchema, configurations: readOnly))
        let calendars = allowedConnection(context)

        #expect(throws: (any Error).self) {
            try calendars.setCounted(true, calendarID: acmeTeam)
        }
        #expect(throws: (any Error).self) {
            try calendars.setWorkspace(globexWorkspace, calendarID: globexProjects)
        }

        let choices = try context.fetch(FetchDescriptor<CalendarChoice>())
        #expect(!context.hasChanges)
        #expect(choices.map(\.calendarID) == [acmeTeam])
        #expect(choices.map(\.isCounted) == [false])
        #expect(choices.map(\.workspaceID) == [acmeWorkspace])
    }
}

@MainActor
@Test func `choices made through the connection survive closing and reopening the local store on disk`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.url.appending(path: "Store", directoryHint: .isDirectory)

        do {
            let calendars = try CalendarConnection(
                permission: StandInCalendarPermission(.allowed), reader: SampleData.calendarReader(in: prague),
                context: ModelContext(ModelStore.localOnDisk(in: directory)),
            )
            try calendars.setCounted(true, calendarID: acmeTeam)
            try calendars.setWorkspace(acmeWorkspace, calendarID: acmeTeam)
            try calendars.setWorkspace(globexWorkspace, calendarID: globexProjects)
        }

        let reopened = try ModelContext(ModelStore.localOnDisk(in: directory))
        let choices = try reopened.fetch(FetchDescriptor<CalendarChoice>())
        #expect(choices.count == 2)
        #expect(listedRows(CalendarGroup.grouping(SampleData.calendars, choices: choices)) == [
            CalendarRow(calendar: sampleAcmeCalendar, isCounted: true, workspaceID: acmeWorkspace),
            CalendarRow(calendar: sampleGlobexCalendar, isCounted: false, workspaceID: globexWorkspace),
        ])
    }
}

/// Card #133: a later day's meetings are read again after each reading.
@MainActor
@Test func `every reading counts, also while the permission is refused and while following changes`() async throws {
    let permission = FakeCalendarPermission(.allowed)
    let calendars = try CalendarConnection(
        permission: permission, reader: CountingCalendarReader(changes: 2), context: localCalendarContext(),
    )
    #expect(calendars.readings == 0)

    try await calendars.reload()
    try await calendars.reload()
    #expect(calendars.readings == 2)
    permission.set(.refused)
    try await calendars.reload()
    #expect(calendars.readings == 3)
    permission.set(.allowed)
    try await calendars.follow()
    // The first reading, then one for each of the two changes.
    #expect(calendars.readings == 6)
}
