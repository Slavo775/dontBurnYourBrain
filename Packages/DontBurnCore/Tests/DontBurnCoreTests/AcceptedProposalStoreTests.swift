@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #147, a schema change: a store of version 7 opens in version 8 with
// its data intact and nothing accepted, and what he accepts survives closing
// and reopening the store with no issue title in it. Each store lives in a
// temporary folder that is removed afterwards.

/// The migration plan up to version 7, as the Dev builds before card #147 knew it.
private enum V7MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
            .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
            .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self),
        ]
    }
}

/// The time off of a store, each as `workspace start end`, sorted.
private func timeOffLines(_ context: ModelContext) throws -> [String] {
    try context.fetch(FetchDescriptor<TimeOff>()).map {
        "\($0.workspaceID?.uuidString ?? "-") \($0.start) \($0.end) \($0.source)"
    }.sorted()
}

/// The sample set at `now`, with its history, review, worklogs and a day
/// off, as a Dev build of version 7 wrote it into `folder`, and what it wrote.
/// The set is built in the models of today, in memory, and written as a copy
/// in the models of version 7.
private func writeV7Store(in folder: URL, now: Date) throws -> (contents: [String], timeOff: [String]) {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try SampleData.seedReview(into: sample, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: sample, now: now, calendar: prague)
    let acme = try #require(try sample.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
    try TimeOffPlanner(context: sample).takeDayOff(local(12, 4, 12), in: prague, for: acme)
    try sample.save()

    let schema = Schema(versionedSchema: SchemaV7.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V7MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    try insertVersion6Copy(of: sample, into: context)
    try context.save()
    return try (storeContents(sample), timeOffLines(sample))
}

@Test func `a store of version 7 opens in version 8 with its data intact and nothing accepted`() throws {
    let now = local(12, 7, 14)
    try withTemporaryFolder { folder in
        let written = try writeV7Store(in: folder.url, now: now)
        #expect(written.contents.count > 100)
        #expect(written.contents.contains { $0.hasPrefix("push ") })
        #expect(written.timeOff.count == 1)

        for _ in 1 ... 2 {
            // Opened twice: the second time, the store is already at version 8.
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeContents(context) == written.contents)
            #expect(try timeOffLines(context) == written.timeOff)
            #expect(try context.fetchCount(FetchDescriptor<AcceptedProposal>()) == 0)
        }
    }
}

@Test func `what he accepted in a migrated store survives reopening it, with no issue title in the store`() throws {
    let now = local(12, 7, 14)
    let title = "Invented agent title for the store check"
    try withTemporaryFolder { folder in
        _ = try writeV7Store(in: folder.url, now: now)
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let webShop = try #require(try context.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
            let log = agentLog([
                workStretch(webShop.id, "ACM-436", now.addingTimeInterval(-3600), now, title: title),
            ])
            let proposed = try ProposedTime(
                log: log, ownMinutes: 15, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime,
            )
            try #require(proposed.proposals.first).accept(in: context)
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>())
        #expect(accepted.map(\.issueKey) == ["ACM-436"])
        #expect(accepted.map(\.minutes) == [75])
        #expect(accepted.map(\.day) == [prague.startOfDay(for: now)])
        #expect(accepted.map(\.start) == [now.addingTimeInterval(-3600)])
        let review = try TimeReview(day: now, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
        #expect(review.rows.first { $0.issue?.key == "ACM-436" }?.proposed == wholeMinutes(75))

        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix(ModelStore.fileName) }
        #expect(!files.isEmpty)
        for file in files {
            let bytes = try Data(contentsOf: folder.url.appending(path: file))
            #expect(bytes.range(of: Data("Invented agent title".utf8)) == nil, "\(file)")
        }
    }
}
