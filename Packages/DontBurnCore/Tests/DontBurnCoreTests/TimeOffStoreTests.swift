@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #130: a store of schema version 6 opens in version 7 with its data
// intact and no time off, and time off survives closing and reopening the
// store with no Out of office title in it. Each store lives in a temporary
// folder that is removed afterwards.

/// The migration plan up to version 6, as the Dev builds before card #130 knew it.
private enum V6MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
            .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
        ]
    }
}

/// The key of the meeting entry ``writeV6Store(in:now:)`` makes from a calendar event.
private let weeklyKey = "server-weekly 1765098000"

/// The sample set at `now`, with its history, review, worklogs and a meeting
/// entry made from a calendar event, as a Dev build of version 6 wrote it
/// into `folder`, and what it wrote. The set is built in the models of today,
/// in memory, and written as a copy in the models of version 6.
private func writeV6Store(in folder: URL, now: Date) throws -> [String] {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try SampleData.seedReview(into: sample, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: sample, now: now, calendar: prague)
    let acme = try #require(try sample.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
    let weekly = TimeEntry(
        workspace: acme, start: local(12, 7, 9, 30), end: local(12, 7, 10), kind: .meeting, source: .calendar,
        note: "Acme weekly",
    )
    weekly.calendarEventKey = weeklyKey
    sample.insert(weekly)
    try sample.save()

    let schema = Schema(versionedSchema: SchemaV6.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V6MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    try insertVersion6Copy(of: sample, into: context)
    try context.save()
    return try storeContents(sample)
}

@Test func `a store of version 6 opens in version 7 with its data intact and no time off`() throws {
    let now = local(12, 7, 14)
    try withTemporaryFolder { folder in
        let written = try writeV6Store(in: folder.url, now: now)
        #expect(written.count > 100)
        #expect(written.contains { $0.hasPrefix("push ") })
        #expect(written.contains { $0.hasPrefix("change ") })

        for _ in 1 ... 2 {
            // Opened twice: the second time, the store is already at version 7.
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeContents(context) == written)
            #expect(try entries(context).compactMap(\.calendarEventKey) == [weeklyKey])
            #expect(try context.fetchCount(FetchDescriptor<TimeOff>()) == 0)
            let ids = try Dictionary(
                context.fetch(FetchDescriptor<Workspace>()).map { ($0.name, $0.id) },
                uniquingKeysWith: { first, _ in first },
            )
            let choices = counting((acmeTeam, ids["Acme"]), (globexProjects, ids["Globex"]))
            let day = MeetingDay(now, in: prague, events: SampleData.meetings(on: now, in: prague), choices: choices)
            #expect(try TimeOffDay(day, in: context).marks == [])
        }
    }
}

@Test func `time off survives closing and reopening the store, and no Out of office title is ever in it`() throws {
    let title = "OOO: Acme dentist"
    try withTemporaryFolder { folder in
        var acmeID = UUID()
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let acme = Workspace(name: "Acme", color: .teal)
            context.insert(acme)
            try context.save()
            acmeID = acme.id
            let planner = TimeOffPlanner(context: context)
            try planner.takeDayOff(monday(12), in: prague, for: acme)
            try planner.takeDayOff(local(12, 8, 12), in: prague, for: nil)
            let away = outOfOffice(monday(13), monday(15), title: title, key: "server-ooo")
            let day = MeetingDay(monday(12), in: prague, events: [away], choices: counting((acmeTeam, acme.id)))
            for mark in try TimeOffDay(day, in: context).marks where mark.source == .calendar {
                try planner.markWorkedAnyway(mark)
            }
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let records = try context.fetch(FetchDescriptor<TimeOff>(sortBy: [SortDescriptor(\.start)]))
        #expect(records.map(\.source) == [.manual, .calendar, .manual])
        #expect(records.map(\.workspaceID) == [acmeID, acmeID, nil])
        #expect(records.map(\.calendarEventKey) == [nil, "server-ooo", nil])
        #expect(records.map(\.isWorkedAnyway) == [false, true, false])
        #expect(records.map(\.start) == [monday(0), monday(13), local(12, 8)])
        #expect(records.map(\.end) == [local(12, 8), monday(15), local(12, 9)])

        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix(ModelStore.fileName) }
        #expect(!files.isEmpty)
        for file in files {
            let bytes = try Data(contentsOf: folder.url.appending(path: file))
            #expect(bytes.range(of: Data("dentist".utf8)) == nil, "\(file)")
        }
    }
}
