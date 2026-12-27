@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #135: a store of version 8 opens in version 9 with its data intact,
// and every block in it kept no plan, so History counts its work as
// unplanned. A block started from the plan after the change keeps its plan.

private enum V8MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [
            SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self,
            SchemaV8.self,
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
        ]
    }
}

/// Each time off record and accepted proposal in `context`, sorted.
private func laterModelLines(_ context: ModelContext) throws -> [String] {
    let timeOff = try context.fetch(FetchDescriptor<TimeOff>()).map {
        "off \($0.id) \($0.workspaceID?.uuidString ?? "-") \($0.start) \($0.end) \($0.source) \($0.isWorkedAnyway)"
    }
    let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>()).map {
        "accepted \($0.id) \($0.day) \($0.projectID) \($0.issueKey) \($0.minutes) \($0.start)"
    }
    return (timeOff + accepted).sorted()
}

/// The sample set at `now`, with its history, review, worklogs, a day off
/// and one accepted proposal, as a Dev build of version 8 wrote it into
/// `folder`, and what it wrote.
private func writeV8Store(in folder: URL, now: Date) throws -> [String] {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try SampleData.seedReview(into: sample, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: sample, now: now, calendar: prague)
    let acme = try #require(try sample.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
    try TimeOffPlanner(context: sample).takeDayOff(local(12, 4, 12), in: prague, for: acme)
    let webShop = try #require(try sample.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
    let accepted = AcceptedProposal(day: prague.startOfDay(for: now), projectID: webShop.id, issueKey: "ACM-436")
    accepted.minutes = 75
    accepted.start = now.addingTimeInterval(-3600)
    sample.insert(accepted)
    try sample.save()

    let schema = Schema(versionedSchema: SchemaV8.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V8MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    try insertVersion6Copy(of: sample, into: context)
    for old in try sample.fetch(FetchDescriptor<AcceptedProposal>()) {
        let copy = SchemaV8.AcceptedProposal(day: old.day, projectID: old.projectID, issueKey: old.issueKey)
        copy.id = old.id
        copy.minutes = old.minutes
        copy.start = old.start
        context.insert(copy)
    }
    try context.save()
    return try storeContents(sample) + laterModelLines(sample)
}

@Test func `a store of version 8 opens in version 9 with its data intact and no block keeping a plan`() throws {
    let now = local(12, 7, 14)
    try withTemporaryFolder { folder in
        let written = try writeV8Store(in: folder.url, now: now)
        #expect(written.count > 100)
        #expect(written.contains { $0.hasPrefix("off ") })
        #expect(written.contains { $0.hasPrefix("accepted ") })
        #expect(written.contains { $0.hasPrefix("push ") })

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeContents(context) + laterModelLines(context) == written)
            let all = try blocks(context)
            #expect(all.contains { $0.state == .planned })
            #expect(all.contains { $0.state == .done })
            #expect(all.allSatisfy { $0.keptPlannedStart == nil && $0.keptPlannedMinutes == nil })
        }
    }
}

@Test func `a block started from the plan in a migrated store keeps its plan after reopening`() throws {
    let now = local(12, 7, 14)
    try withTemporaryFolder { folder in
        _ = try writeV8Store(in: folder.url, now: now)
        let plan: DateInterval
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let planned = try #require(try blocks(context).first { $0.state == .planned && $0.plannedStart > now })
            plan = planned.plannedInterval
            try TimerEngine(context: context).start(planned: planned, at: plan.start.addingTimeInterval(600))
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let kept = try blocks(context).filter { $0.keptPlannedStart != nil }
        #expect(kept.count == 1)
        #expect(kept.first?.keptPlan == plan)
        #expect(kept.first?.plannedStart == plan.start.addingTimeInterval(600))
        #expect(kept.first?.state == .running)
    }
}
