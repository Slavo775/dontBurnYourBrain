@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #146: time off read during each workspace's own working hours, on
// Monday 7 December 2026 in Prague, with Acme 7:00–9:00 and Globex 9:00–17:00
// of their own, as in the sample data, and Personal on the day's 9:00–17:00.
// Then a store of version 9 opening in version 10.

private let acmeMorning = outOfOffice(monday(7), monday(9), key: "acme")

private let globexDay = outOfOffice(monday(9), monday(17), in: globexProjects, key: "globex")

/// Monday's timeline at 10:30 with `events` in the desk's calendars.
private func mondayTimeline(_ desk: Desk, _ events: [CalendarEvent]) throws -> DayTimeline {
    try DayTimeline(
        day: halfPastTen, entries: [], meetings: desk.day(events, on: halfPastTen), choices: desk.calendars,
        in: desk.context, now: halfPastTen, calendar: prague,
    )
}

// MARK: - Off all day

@Test func `an Out of office over a workspace's own hours makes it off all day, as it would not without them`() throws {
    let desk = try Desk()
    let plain = try dayOff(desk, [acmeMorning])
    #expect(plain.off(desk.acme.id) == nil)
    #expect(try mondayTimeline(desk, [acmeMorning]).offHours.map(\.workspace?.name) == ["Acme"])

    try desk.giveSampleHours()
    let acme = try dayOff(desk, [acmeMorning])
    let globex = try dayOff(desk, [globexDay], at: monday(8))

    #expect(acme.off(desk.acme.id) == .allDay)
    #expect(acme.off(desk.globex.id) == nil)
    #expect(!acme.isQuiet)
    // Off all day has its band alone, and Today hatches no hours for it.
    #expect(try mondayTimeline(desk, [acmeMorning]).offHours.isEmpty)
    #expect(globex.off(desk.globex.id) == .allDay)
    #expect(globex.off(desk.acme.id) == nil)
}

@Test func `history notes time off as all day only where it covers the workspace's own hours`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    let globexMorning = outOfOffice(monday(9), monday(13), in: globexProjects, key: "globex")

    let notes = try desk.offDay([acmeMorning, globexMorning]).notes()

    let allDay = Dictionary(uniqueKeysWithValues: notes.map { ($0.workspaceID, $0.isAllDay) })
    #expect(allDay == [desk.acme.id: true, desk.globex.id: false])
}

// MARK: - The whole day off

@Test func `the whole day is off once every workspace with a calendar is off for its own hours`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()

    #expect(try !desk.planningDay([acmeMorning], at: monday(6)).isDayOff)
    #expect(try desk.planningDay([acmeMorning, globexDay], at: monday(6)).isDayOff)
    #expect(try dayOff(desk, [acmeMorning, globexDay]).isQuiet)
    #expect(try !dayOff(desk, [acmeMorning, outOfOffice(monday(9), monday(16), in: globexProjects)]).isQuiet)
}

@Test func `a day off by hand for every workspace covers the whole working day, Acme's early hours too`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)

    let day = try desk.planningDay([], at: monday(6))

    #expect(day.isDayOff)
    #expect(day.workingStretches.isEmpty)
    // Card #153: the whole day still takes new items, as one opening with no part drawn.
    #expect(day.openings.map(\.interval) == [stretch(monday(6), tuesday(0))])
    #expect(day.openings.allSatisfy { $0.workingParts.isEmpty })
    #expect(try day.summary().target == 0)
    #expect(try dayOff(desk, at: monday(7, 30)).off(nil) == .allDay)
    #expect(try dayOff(desk, at: monday(7, 30)).off(desk.acme.id) == .allDay)
}

// MARK: - A past day

@Test func `a past day's plan spans every workspace's own hours, and a day off during them does not compare`() throws {
    let desk = try Desk()
    try desk.stored(desk.globex, monday(10), 45)
    let log = try DayLog(day: monday(0), in: desk.context, now: tuesday(9), calendar: prague)
    func plan(_ events: [CalendarEvent] = []) throws -> PastPlan {
        try PastPlan(desk.day(events), log: log, workingHours: nineToFive, in: desk.context, now: tuesday(9))
    }
    // Without own hours, Acme's Out of office from 7:00 to 9:00 leaves it working.
    #expect(try plan([acmeMorning, globexDay]).compares)

    try desk.giveSampleHours()

    #expect(try plan().workingDay == stretch(monday(7), monday(17)))
    #expect(try plan().compares)
    #expect(try !plan([acmeMorning, globexDay]).compares)
}

// MARK: - The store

private enum V9MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [
            SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self,
            SchemaV8.self, SchemaV9.self,
        ]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
            .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
            .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self),
            .lightweight(fromVersion: SchemaV7.self, toVersion: SchemaV8.self),
            .lightweight(fromVersion: SchemaV8.self, toVersion: SchemaV9.self),
        ]
    }
}

/// Writes the three sample workspaces into a store of version 9 in `folder`, as a Dev build of 0.5 would.
private func writeV9Workspaces(in folder: URL) throws {
    let schema = Schema(versionedSchema: SchemaV9.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V9MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    for (index, name) in ["Acme", "Globex", "Personal"].enumerated() {
        context.insert(SchemaV9.Workspace(name: name, color: .teal, sortOrder: index))
    }
    try context.save()
}

@Test func `a store of version 9 opens in version 10 with no own hours, and keeps hours set after`() throws {
    try withTemporaryFolder { folder in
        try writeV9Workspaces(in: folder.url)

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(workspaces.map(\.name) == ["Acme", "Globex", "Personal"])
        #expect(workspaces.allSatisfy { $0.workingHoursStart == nil && $0.workingHoursEnd == nil })
        #expect(workspaces.allSatisfy { $0.workingHours == nil })
        workspaces.first?.workingHours = clockHours(7, 9)
        try context.save()

        let reopened = try ModelContext(ModelStore.onDisk(in: folder.url))
        let hours = try reopened.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
            .map(\.workingHours)
        #expect(hours == [clockHours(7, 9), nil, nil])
    }
}
