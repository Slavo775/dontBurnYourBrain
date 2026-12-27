@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Cards #274, #275 and #280: a main store as 0.5.4 writes it, version 16 by 0.5.4's
// own migration plan, opens in the current version, twice, with every record
// and every reading as it was, and every worklog that was sent counts as the
// owner's, with a comment of his own. The 0.5.4 store is the 0.5.1 sample store of card #208 that 0.5.4
// opened, with an own task. Each store lives in a temporary folder that is
// removed afterwards.

/// The migration plan of v0.5.4, which knew versions 1 to 16. Released
/// versions and stages never change, so it is the current plan's first ones.
private enum Released054Plan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        Array(DontBurnMigrationPlan.schemas.prefix(16))
    }

    static var stages: [MigrationStage] {
        Array(DontBurnMigrationPlan.stages.prefix(15))
    }
}

/// Opens the 0.5.1 store in `folder` as 0.5.4 does, which makes it a store of
/// version 16, adds an own task, and returns one line per worklog it holds
/// and the task's identifier.
private func write054Store(in folder: URL) throws -> (sent: [String], task: UUID) {
    let schema = Schema(versionedSchema: SchemaV16.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let released = try ModelContext(
        ModelContainer(for: schema, migrationPlan: Released054Plan.self, configurations: configuration),
    )
    let project = try #require(try released.fetch(FetchDescriptor<Project>()).first { $0.name == "Data platform" })
    project.usesOwnTasks = true
    let task = OwnTask(title: "Nightly import fails", reference: nil, note: "", project: project)
    released.insert(task)
    try released.save()
    let sent = try released.fetch(FetchDescriptor<SchemaV5.WorklogPush>()).map { push in
        "\(push.id) \(push.issueKey) \(push.worklogID ?? "-") \(push.sentSeconds) \(push.trackerAccountID)"
    }
    return (sent.sorted(), task.id)
}

@Test func `a 0.5.4 store opens in the current version twice with each record intact, all that was sent his`() throws {
    let now = tuesday(10)
    #expect(Released054Plan.schemas.map { ObjectIdentifier($0) }.last == ObjectIdentifier(SchemaV16.self))
    try withTemporaryFolder { folder in
        let written = try write051Store(in: folder.url, now: now)
        let kept = try write054Store(in: folder.url)
        #expect(!kept.sent.isEmpty)

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeRecordLines(context) == written.records)
            #expect(try shownLines(context, now: now) == written.shown)
            let pushes = try context.fetch(FetchDescriptor<WorklogPush>())
            #expect(pushes.map { push in
                "\(push.id) \(push.issueKey) \(push.worklogID ?? "-") \(push.sentSeconds) \(push.trackerAccountID)"
            }.sorted() == kept.sent)
            #expect(pushes.allSatisfy { !$0.isAgents && !$0.isCommentOffered && $0.elsewhereSeconds == 0 })
            let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>())
            #expect(!accepted.isEmpty)
            #expect(accepted.allSatisfy { $0.trackerAccountID == nil })
            #expect(try context.fetch(FetchDescriptor<OwnTask>()).map(\.id) == [kept.task])
            // Nothing is written beside a tracker before he switches that on.
            #expect(try context.fetchCount(FetchDescriptor<TimeCopyPlace>()) == 0)
            #expect(try context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)
        }
    }
}
