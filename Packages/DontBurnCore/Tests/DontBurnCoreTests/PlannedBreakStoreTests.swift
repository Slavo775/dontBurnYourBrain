@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153: a store of version 9, as 0.5.0 writes it, opens in version 11
// with its plan intact and no planned break, and a break planned afterwards
// survives closing and reopening the store. The Dev build's sample plan has a
// lunch break, and `lunch` and `evening` change it. Each store lives in a
// temporary folder that is removed afterwards.

/// The migration plan up to version 9, as 0.5.0 knew it.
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

/// Each planned block with its plan, its kept plan, its rhythm and its
/// issue, and each time off record, sorted.
private func planLines(_ context: ModelContext) throws -> [String] {
    let planned = try blocks(context).map {
        "block \($0.id) \($0.stateRaw) \($0.plannedStart) \($0.plannedMinutes) "
            + "\($0.keptPlannedStart.map { "\($0)" } ?? "-") \($0.keptPlannedMinutes.map(String.init) ?? "-") "
            + "\($0.focusMinutes) \($0.breakMinutes) \($0.focusPreset?.name ?? "-") \($0.issueLink?.key ?? "-")"
    }
    let timeOff = try context.fetch(FetchDescriptor<TimeOff>()).map {
        "off \($0.id) \($0.workspaceID?.uuidString ?? "-") \($0.start) \($0.end) \($0.source)"
    }
    return (planned + timeOff).sorted()
}

/// The sample set at `now` with its history and a day of planned blocks,
/// one started from the plan so it keeps it and runs, written into `folder` as a Dev
/// build of version 9 wrote it, and what it wrote.
private func writeV9Store(in folder: URL, now: Date) throws -> [String] {
    let schema = Schema(versionedSchema: SchemaV9.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V9MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    // Version 9's models are this version's, but for the planned break, which
    // the sample adds only with a calendar.
    try SampleData.seed(into: context, now: now)
    try SampleData.seedHistory(into: context, now: now, calendar: prague)
    try SampleData.seedReview(into: context, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: context, now: now, calendar: prague)
    try SamplePlan.history.seedHistory(into: context, now: now, calendar: prague)
    let acme = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
    let globex = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Globex" })
    let planner = DayPlanner(context: context)
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    let started = try planner.add(acme, at: local(12, 7, 15), minutes: 30, on: day, now: now)
    try TimerEngine(context: context).start(planned: started, at: local(12, 7, 15, 5))
    try planner.add(globex, at: local(12, 7, 19), minutes: 60, on: day, now: now)
    try TimeOffPlanner(context: context).takeDayOff(local(12, 4, 12), in: prague, for: acme)
    try context.save()
    #expect(try context.fetchCount(FetchDescriptor<PlannedBreak>()) == 0)
    return try storeContents(context) + planLines(context)
}

@Test func `a store from 0.5.0 opens in version 11 with its plan intact and no planned break`() throws {
    let now = local(12, 7, 14)
    try withTemporaryFolder { folder in
        let written = try writeV9Store(in: folder.url, now: now)
        #expect(written.count > 100)
        #expect(written.contains { $0.hasPrefix("block ") && $0.contains(" planned ") })
        #expect(written.contains { $0.hasPrefix("off ") })

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeContents(context) + planLines(context) == written)
            #expect(try context.fetchCount(FetchDescriptor<PlannedBreak>()) == 0)
            let kept = try blocks(context).filter { $0.keptPlannedStart != nil }
            #expect(kept.contains { $0.keptPlan == stretch(local(12, 7, 15), local(12, 7, 15, 30)) })
            let today = try DayPlan(
                MeetingDay(now, in: prague, events: [], choices: CalendarChoices([])), in: context, now: now,
            )
            #expect(blockLines(today.blocks).contains("Globex 19:00+60"))
            #expect(today.breaks.isEmpty)
        }
    }
}

@Test func `a break planned in a migrated store survives closing and reopening it, beside the old plan`() throws {
    let now = local(12, 7, 14)
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    try withTemporaryFolder { folder in
        let written = try writeV9Store(in: folder.url, now: now)
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            try DayPlanner(context: context)
                .addBreak(at: local(12, 7, 20, 30), minutes: 45, name: "Walk", on: day, now: now)
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        #expect(try breakLines(DayPlan(day, in: context, now: now).breaks) == ["Walk 20:30+45"])
        #expect(try storeContents(context) + planLines(context) == written)
    }
}

// MARK: - The Dev build's sample plan

@Test func `the sample plan's argument also takes history, lunch and evening`() {
    #expect(SamplePlan(launchArgument: "history") == .history)
    #expect(SamplePlan(launchArgument: "lunch") == .lunch)
    #expect(SamplePlan(launchArgument: "evening") == .evening)
    #expect(SamplePlan(launchArgument: "Lunch") == nil)
}

@Test func `with a calendar the sample has a lunch break from 12:00 for an hour, and without one none`() throws {
    let now = tuesday(9, 5)
    let withCalendar = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: withCalendar, now: now, calendar: prague)
    let without = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: without, now: now)

    #expect(try withCalendar.fetch(FetchDescriptor<PlannedBreak>()).map(breakLine) == ["Lunch 12:00+60"])
    #expect(try without.fetchCount(FetchDescriptor<PlannedBreak>()) == 0)
}

@Test func `lunch moves the only break to ten minutes before launch, so it is due, and none removes it`() throws {
    let now = tuesday(16).addingTimeInterval(0.4)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now, calendar: prague)
    let plannedBefore = try blocks(context).filter(\.isPlanned).count

    try SamplePlan.lunch.apply(to: context, now: now)

    let breaks = try context.fetch(FetchDescriptor<PlannedBreak>())
    #expect(breaks.map(breakLine) == ["Lunch 15:50+60"])
    #expect(breaks.first?.plannedStart == tuesday(15, 50).addingTimeInterval(1))
    #expect(try blocks(context).filter(\.isPlanned).count == plannedBefore)
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    #expect(try itemLine(DuePlan(DayPlan(day, in: context, now: now), dayOff: DayOff()).offeredItem)
        == "Lunch 15:50+60")

    try SamplePlan.empty.apply(to: context, now: now)
    #expect(try context.fetchCount(FetchDescriptor<PlannedBreak>()) == 0)
    #expect(try blocks(context).filter(\.isPlanned).isEmpty)
}

@Test func `evening adds an Acme block on Web shop from 19:00 for an hour, outside the working hours`() throws {
    let now = tuesday(10)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now, calendar: prague)
    let before = try blocks(context).filter(\.isPlanned).map(\.id)

    try SamplePlan.evening.apply(to: context, now: now)
    try SamplePlan.lunch.seedEvening(into: context, now: now, calendar: prague)
    #expect(try blocks(context).filter(\.isPlanned).map(\.id) == before)
    try SamplePlan.evening.seedEvening(into: context, now: now, calendar: prague)

    let evening = try #require(try blocks(context).first { $0.isPlanned && !before.contains($0.id) })
    #expect(blockLine(evening) == "Acme 19:00+60")
    #expect(evening.project?.name == "Web shop")
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    let planning = try PlanningDay(day, workingHours: .standard, in: context, now: now)
    #expect(planning.isOutsideHours(PlannedItem.block(evening).plannedInterval, of: evening.workspace))
    #expect(try planning.summary().outsideHours == mins(60))
    #expect(try planning.summary().breaks == mins(60))
}
