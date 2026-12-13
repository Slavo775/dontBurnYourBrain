@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153: a store of version 9, as 0.5.0 writes it with its own models, opens in the current version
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

/// A planned block of version 9 or of this version, as ``StoreLine`` reads it.
private protocol StoredBlock {
    var id: UUID { get }
    var stateRaw: String { get }
    var plannedStart: Date { get }
    var plannedMinutes: Int { get }
    var keptPlannedStart: Date? { get }
    var keptPlannedMinutes: Int? { get }
    var workspaceName: String? { get }
}

extension SchemaV9.TimeBlock: StoredBlock {
    var workspaceName: String? {
        workspace?.name
    }
}

extension TimeBlock: StoredBlock {
    var workspaceName: String? {
        workspace?.name
    }
}

/// One line per workspace, project, block, entry and time off, from their fields, so a store of
/// version 9 and one of the current version read the same.
private enum StoreLine {
    static func workspace(_ id: UUID, _ name: String, _ order: Int, _ minutes: Int) -> String {
        "workspace \(id) \(name) \(order) \(minutes)"
    }

    static func project(_ id: UUID, _ name: String, _ workspace: String?) -> String {
        "project \(id) \(name) \(workspace ?? "-")"
    }

    static func block(_ block: some StoredBlock) -> String {
        "block \(block.id) \(block.workspaceName ?? "-") \(block.stateRaw) \(block.plannedStart) "
            + "\(block.plannedMinutes) \(block.keptPlannedStart.map { "\($0)" } ?? "-") "
            + "\(block.keptPlannedMinutes.map(String.init) ?? "-")"
    }

    static func entry(_ id: UUID, _ workspace: String?, _ project: String?, _ start: Date, _ end: Date?) -> String {
        "entry \(id) \(workspace ?? "-") \(project ?? "-") \(start) \(end.map { "\($0)" } ?? "open")"
    }

    static func timeOff(_ context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<TimeOff>()).map {
            "off \($0.id) \($0.workspaceID?.uuidString ?? "-") \($0.start) \($0.end) \($0.source)"
        }
    }
}

/// What a store of version 9 holds, sorted.
private func v9Lines(_ context: ModelContext) throws -> [String] {
    let workspaces = try context.fetch(FetchDescriptor<SchemaV9.Workspace>())
        .map { StoreLine.workspace($0.id, $0.name, $0.sortOrder, $0.defaultBlockMinutes) }
    let projects = try context.fetch(FetchDescriptor<SchemaV9.Project>())
        .map { StoreLine.project($0.id, $0.name, $0.workspace?.name) }
    let blocks = try context.fetch(FetchDescriptor<SchemaV9.TimeBlock>()).map { StoreLine.block($0) }
    let entries = try context.fetch(FetchDescriptor<SchemaV9.TimeEntry>())
        .map { StoreLine.entry($0.id, $0.workspace?.name, $0.project?.name, $0.start, $0.end) }
    return try (workspaces + projects + blocks + entries + StoreLine.timeOff(context)).sorted()
}

/// What a store of this version holds, in the lines of ``v9Lines(_:)``.
private func planLines(_ context: ModelContext) throws -> [String] {
    let workspaces = try context.fetch(FetchDescriptor<Workspace>())
        .map { StoreLine.workspace($0.id, $0.name, $0.sortOrder, $0.defaultBlockMinutes) }
    let projects = try context.fetch(FetchDescriptor<Project>())
        .map { StoreLine.project($0.id, $0.name, $0.workspace?.name) }
    let blocks = try blocks(context).map { StoreLine.block($0) }
    let entries = try context.fetch(FetchDescriptor<TimeEntry>())
        .map { StoreLine.entry($0.id, $0.workspace?.name, $0.project?.name, $0.start, $0.end) }
    return try (workspaces + projects + blocks + entries + StoreLine.timeOff(context)).sorted()
}

/// A store of version 9 in `folder`, written with version 9's own models as 0.5.0 wrote it, and
/// what it holds: the three workspaces, Acme's Web shop project, Acme's work of the morning, an Acme
/// block planned 15:00–15:30 and started from the plan at 15:05, so it keeps its plan and runs, a
/// Globex block planned 19:00–20:00, a Personal block planned on Friday and never started, and
/// Acme's day off by hand on Friday.
private func writeV9Store(in folder: URL) throws -> [String] {
    let schema = Schema(versionedSchema: SchemaV9.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V9MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    let workspaces = ["Acme", "Globex", "Personal"].enumerated().map { index, name in
        SchemaV9.Workspace(name: name, color: .teal, sortOrder: index)
    }
    workspaces.forEach(context.insert)
    let (acme, globex, personal) = (workspaces[0], workspaces[1], workspaces[2])
    let webShop = SchemaV9.Project(name: "Web shop", workspace: acme)
    context.insert(webShop)
    let morning = SchemaV9.TimeEntry(workspace: acme, start: local(12, 7, 9), end: local(12, 7, 10))
    morning.project = webShop
    context.insert(morning)
    let started = SchemaV9.TimeBlock(
        workspace: acme, plannedStart: local(12, 7, 15, 5), plannedMinutes: 30, state: .running,
    )
    started.keptPlannedStart = local(12, 7, 15)
    started.keptPlannedMinutes = 30
    context.insert(started)
    context.insert(SchemaV9.TimeEntry(workspace: acme, start: local(12, 7, 15, 5), end: nil, block: started))
    context.insert(SchemaV9.TimeBlock(workspace: globex, plannedStart: local(12, 7, 19), plannedMinutes: 60))
    context.insert(SchemaV9.TimeBlock(workspace: personal, plannedStart: local(12, 4, 10), plannedMinutes: 25))
    context.insert(TimeOff(workspaceID: acme.id, start: local(12, 4, 0), end: local(12, 5, 0), source: .manual))
    try context.save()
    return try v9Lines(context)
}

@Test func `a store from 0.5.0 opens in the current version with its plan intact and no planned break`() throws {
    let now = local(12, 7, 16)
    try withTemporaryFolder { folder in
        let written = try writeV9Store(in: folder.url)
        #expect(written.count == 10)
        #expect(written.filter { $0.hasPrefix("block ") }.count == 3)

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try planLines(context) == written)
            #expect(try plannedBreaks(context).isEmpty)
            let kept = try blocks(context).filter { $0.keptPlannedStart != nil }
            #expect(kept.map(\.keptPlan) == [stretch(local(12, 7, 15), local(12, 7, 15, 30))])
            let today = try DayPlan(
                MeetingDay(now, in: prague, events: [], choices: CalendarChoices([])), in: context, now: now,
            )
            #expect(blockLines(today.blocks).contains("Globex 19:00+60"))
            #expect(today.breaks.isEmpty)
        }
    }
}

/// Card #173: the step from 0.5.0 crosses versions 12 and 13 in one launch.
@Test func `a store from 0.5.0 opens with every block of kind work and an empty note, its entries unchanged`() throws {
    try withTemporaryFolder { folder in
        let written = try writeV9Store(in: folder.url)

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let all = try context.fetch(FetchDescriptor<TimeBlock>())
        #expect(all.count == 3)
        #expect(all.allSatisfy { $0.kindRaw == "work" && $0.kind == .work && $0.note.isEmpty })
        #expect(try entries(context).map(\.note) == ["", ""])
        #expect(try planLines(context).filter { $0.hasPrefix("entry ") } == written.filter { $0.hasPrefix("entry ") })
        #expect(try TimerEngine(context: context).runningBlock()?.keptPlannedStart == local(12, 7, 15))
    }
}

@Test func `a break planned in a migrated store survives closing and reopening it, beside the old plan`() throws {
    let now = local(12, 7, 16)
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    try withTemporaryFolder { folder in
        let written = try writeV9Store(in: folder.url)
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            try DayPlanner(context: context)
                .addBreak(at: local(12, 7, 20, 30), minutes: 45, name: "Walk", on: day, now: now)
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        #expect(try breakLines(DayPlan(day, in: context, now: now).breaks) == ["Walk 20:30+45"])
        #expect(try planLines(context) == written)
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

    #expect(try plannedBreaks(withCalendar).map(breakLine) == ["Lunch 12:00+60"])
    #expect(try plannedBreaks(without).isEmpty)
}

@Test func `lunch moves the only break to ten minutes before launch, so it is due, and none removes it`() throws {
    let now = tuesday(16).addingTimeInterval(0.4)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now, calendar: prague)
    let plannedBefore = try blocks(context).filter(\.isPlanned).count

    try SamplePlan.lunch.apply(to: context, now: now)

    let breaks = try plannedBreaks(context)
    #expect(breaks.map(breakLine) == ["Lunch 15:50+60"])
    #expect(breaks.first?.plannedStart == tuesday(15, 50).addingTimeInterval(1))
    #expect(try blocks(context).filter(\.isPlanned).count == plannedBefore)
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    #expect(try itemLine(DuePlan(DayPlan(day, in: context, now: now), dayOff: DayOff()).offeredItem)
        == "Lunch 15:50+60")

    try SamplePlan.empty.apply(to: context, now: now)
    #expect(try plannedBreaks(context).isEmpty)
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
