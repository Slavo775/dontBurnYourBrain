@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #185: the connection keeps the "Not going" marks in the local store
// and sets the meetings apart at once, today and on every day read later,
// with the sample calendar on Monday 7 December 2026 at 9:00 in Prague. A
// local store of version 2 opens in version 3 with its choices intact.

/// The sample calendars as the app reads them at 9:00 on Monday, both
/// counted in the desk's workspaces, the marks and choices kept in `kept`,
/// with `access` and the desk's store as the synced one.
@MainActor
private func sampleConnection(
    _ desk: Desk, kept: ModelContext, access: CalendarAccess = .allowed, counted: Bool = true,
) throws -> CalendarConnection {
    for (calendar, workspace) in zip(SampleData.calendars, [desk.acme, desk.globex]) {
        kept.insert(CalendarChoice(calendarID: calendar.id, isCounted: counted, workspaceID: workspace.id))
    }
    try kept.save()
    return SampleData.calendarConnection(
        access: access, context: kept, calendar: prague, now: { monday(9) }, synced: desk.context,
    )
}

/// Monday's sample weekly, which repeats, as `calendars` read it today.
@MainActor
private func todaysWeekly(_ calendars: CalendarConnection) throws -> CalendarEvent {
    try #require((calendars.today?.meetings ?? []).first { $0.title == "Acme weekly" })
}

/// From Sunday to Tuesday, as History or a later day reads them.
private let threeDays = DateInterval(start: local(12, 6), end: local(12, 9))

// MARK: - At once

@MainActor
@Test func `a mark sets today's meeting apart at once and counts as a reading, so other days follow`() async throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let calendars = try sampleConnection(desk, kept: kept)
    try await calendars.reload()
    let weekly = try todaysWeekly(calendars)
    let readings = calendars.readings

    try calendars.mark(.notGoingToAny, weekly)

    #expect(calendars.readings == readings + 1)
    #expect(calendars.today?.skipped.map(\.title) == ["Acme weekly"])
    #expect(calendars.today?.meetings.map(\.title) == ["Globex planning", "Acme design review"])
    #expect(calendars.today?.busy == [stretch(monday(10), monday(11, 30))])
    let days = try await calendars.days(in: threeDays, calendar: prague)
    #expect(days.map { $0.skipped.map(\.title) } == [["Acme weekly"], ["Acme weekly"], ["Acme weekly"]])

    try calendars.mark(.goingAfterAll, weekly)

    #expect(calendars.readings == readings + 2)
    #expect(calendars.today?.skipped == [])
    #expect(calendars.today?.meetings.map(\.title) == ["Acme weekly", "Globex planning", "Acme design review"])
    #expect(try await calendars.days(in: threeDays, calendar: prague).allSatisfy(\.skipped.isEmpty))
}

@MainActor
@Test func `a counted occurrence under a series mark counts, and the mark skips it once removed`() async throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let calendars = try sampleConnection(desk, kept: kept)
    try await calendars.reload()
    let weekly = try todaysWeekly(calendars)
    try desk.engine.count(weekly, for: desk.acme.id, at: monday(9))

    try calendars.mark(.notGoingToAny, weekly)

    #expect(calendars.today?.meetings.map(\.title) == ["Acme weekly", "Globex planning", "Acme design review"])
    #expect(try await calendars.days(in: threeDays, calendar: prague).map { $0.skipped.map(\.title) }
        == [["Acme weekly"], [], ["Acme weekly"]])

    try desk.engine.removeFromTrackedTime(weekly, at: monday(9))
    try calendars.reskip()

    #expect(calendars.today?.skipped.map(\.title) == ["Acme weekly"])
}

@MainActor
@Test func `the marks kept before a relaunch are read with the first reading`() async throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let weekly = try #require(SampleData.meetings(on: monday(12), in: prague).first { $0.title == "Acme weekly" })
    try Attendance.notGoing.apply(to: weekly, in: kept)
    let calendars = try sampleConnection(desk, kept: kept)

    try await calendars.reload()

    #expect(calendars.today?.skipped.map(\.title) == ["Acme weekly"])
    #expect(try await calendars.days(in: threeDays, calendar: prague).map { $0.skipped.map(\.title) }
        == [[], ["Acme weekly"], []])
}

// MARK: - With no calendar

@MainActor
@Test(arguments: [CalendarAccess.refused, .notAsked])
func `with no calendar allowed there is no today, the marks change nothing and no day has a skipped meeting`(
    access: CalendarAccess,
) async throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let weekly = try #require(SampleData.meetings(on: monday(12), in: prague).first { $0.title == "Acme weekly" })
    try Attendance.notGoingToAny.apply(to: weekly, in: kept)
    let calendars = try sampleConnection(desk, kept: kept, access: access)
    try await calendars.reload()

    try calendars.mark(.notGoing, weekly)

    #expect(calendars.today == nil)
    let days = try await calendars.days(in: threeDays, calendar: prague)
    #expect(days.allSatisfy { $0.meetings.isEmpty && $0.skipped.isEmpty && $0.busy.isEmpty })
    #expect(MeetingDay.shown(on: monday(12), today: calendars.today, later: nil, in: prague).skipped.isEmpty)
}

@MainActor
@Test func `with no calendar that counts there is no today, and no day has a meeting, skipped or not`() async throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let weekly = try #require(SampleData.meetings(on: monday(12), in: prague).first { $0.title == "Acme weekly" })
    try Attendance.notGoingToAny.apply(to: weekly, in: kept)
    let calendars = try sampleConnection(desk, kept: kept, counted: false)

    try await calendars.reload()

    #expect(calendars.today == nil)
    let days = try await calendars.days(in: threeDays, calendar: prague)
    #expect(days.allSatisfy { $0.meetings.isEmpty && $0.skipped.isEmpty })
}

// MARK: - A local store of version 2

/// The local migration plan of the releases that knew versions 1 and 2.
private enum ReleasedLocalPlanV2: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [LocalSchemaV1.self, LocalSchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: LocalSchemaV1.self, toVersion: LocalSchemaV2.self)]
    }
}

@Test func `a local store of version 2 opens in version 3 with its folders and choices, and keeps marks`() throws {
    try withTemporaryFolder { temporary in
        let directory = temporary.url.appending(path: "Store", directoryHint: .isDirectory)
        let webShop = UUID()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let schema = Schema(versionedSchema: LocalSchemaV2.self)
            let url = directory.appending(path: ModelStore.localFileName)
            let configuration = ModelConfiguration("Local", schema: schema, url: url, cloudKitDatabase: .none)
            let released = try ModelContext(
                ModelContainer(for: schema, migrationPlan: ReleasedLocalPlanV2.self, configurations: configuration),
            )
            released.insert(ProjectFolder(projectID: webShop, path: "~/code/acme-web"))
            released.insert(LocalSchemaV2.CalendarChoice(
                calendarID: acmeTeam, isCounted: true, workspaceID: acmeWorkspace,
            ))
            // A calendar he switched off, with no workspace: card #154 needs every choice back as it was.
            released.insert(LocalSchemaV2.CalendarChoice(
                calendarID: globexProjects, isCounted: false, workspaceID: nil,
            ))
            try released.save()
        }

        do {
            let local = try ModelContext(ModelStore.localOnDisk(in: directory))
            let folders = try local.fetch(FetchDescriptor<ProjectFolder>())
            #expect(folders.map { "\($0.projectID) \($0.path)" } == ["\(webShop) ~/code/acme-web"])
            let choices = try local.fetch(FetchDescriptor<CalendarChoice>(sortBy: [SortDescriptor(\.calendarID)]))
            #expect(choices.map { "\($0.calendarID) \($0.isCounted) \($0.workspaceID?.uuidString ?? "-")" } == [
                "\(acmeTeam) true \(acmeWorkspace)", "\(globexProjects) false -",
            ])
            #expect(try local.fetchCount(FetchDescriptor<SkippedMeeting>()) == 0)
            try Attendance.notGoingToAny.apply(
                to: #require(SampleData.meetings(on: monday(12), in: prague).first { $0.seriesKey != nil }), in: local,
            )
        }

        let local = try ModelContext(ModelStore.localOnDisk(in: directory))
        let marks = try local.fetch(FetchDescriptor<SkippedMeeting>())
        #expect(marks.map(\.key) == ["sample-acme-weekly"])
        #expect(marks.map(\.isSeries) == [true])
        #expect(try local.fetchCount(FetchDescriptor<CalendarChoice>()) == 2)
    }
}
