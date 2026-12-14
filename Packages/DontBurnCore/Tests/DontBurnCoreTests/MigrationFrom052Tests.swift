@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #209: a main store as 0.5.2 writes it, version 15 by 0.5.2's own
// migration plan, opens in the current version, twice, with every record and
// every reading as it was, every project's own tasks off and no task. The
// 0.5.2 store is the 0.5.1 sample store of card #208 that 0.5.2 opened, with
// two blocks keeping what card #207 adds when a meeting makes room. Each
// store lives in a temporary folder that is removed afterwards.

/// The migration plan of v0.5.2, which knew versions 1 to 15. Released
/// versions and stages never change, so it is the current plan's first ones.
private enum Released052Plan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        Array(DontBurnMigrationPlan.schemas.prefix(15))
    }

    static var stages: [MigrationStage] {
        Array(DontBurnMigrationPlan.stages.prefix(14))
    }
}

/// A block of version 15 or later, with what making room for a meeting keeps.
private protocol KeptRoom {
    var id: UUID { get }
    var roomOriginalID: UUID? { get }
    var roomOriginalStart: Date? { get }
    var roomOriginalMinutes: Int? { get }
    var roomMeetingKeys: String? { get }
    var roomUndoneKeys: String? { get }
}

extension SchemaV15.TimeBlock: KeptRoom {}
extension SchemaV16.TimeBlock: KeptRoom {}

/// One line per block in `blocks` that keeps anything of a meeting's room,
/// with those fields, sorted. Their other fields are in ``storeRecordLines(_:)``.
private func keptRoomLines(_ blocks: [some KeptRoom]) -> [String] {
    blocks.compactMap { block -> String? in
        let fields = [
            block.roomOriginalID?.uuidString, block.roomOriginalStart.map { "\($0)" },
            block.roomOriginalMinutes.map(String.init), block.roomMeetingKeys, block.roomUndoneKeys,
        ]
        guard fields.contains(where: { $0 != nil }) else { return nil }
        return "room \(block.id) " + fields.map { $0 ?? "-" }.joined(separator: " ")
    }
    .sorted()
}

/// Opens the 0.5.1 store in `folder` as 0.5.2 does, which makes it a store of
/// version 15, gives two blocks what making room keeps, and returns their lines.
private func write052Store(in folder: URL) throws -> [String] {
    let schema = Schema(versionedSchema: SchemaV15.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let released = try ModelContext(
        ModelContainer(for: schema, migrationPlan: Released052Plan.self, configurations: configuration),
    )
    let blocks = try released.fetch(FetchDescriptor<SchemaV15.TimeBlock>())
    let roomy = try #require(blocks.first { $0.note == "Release notes" })
    roomy.roomOriginalID = UUID()
    roomy.roomOriginalStart = roomy.plannedStart.addingTimeInterval(-1800)
    roomy.roomOriginalMinutes = roomy.plannedMinutes + 30
    roomy.roomMeetingKeys = "sample-acme-standup\nsample-acme-retro"
    let kept = try #require(blocks.first { $0.id != roomy.id && $0.kind == .work && $0.state == .done })
    kept.roomUndoneKeys = "sample-globex-sync"
    try released.save()
    return keptRoomLines(blocks)
}

@Test func `a 0.5.2 store opens in the current version twice with each record intact, own tasks off and no task`(
) throws {
    let now = tuesday(10)
    #expect(Released052Plan.schemas.map { ObjectIdentifier($0) }.last == ObjectIdentifier(SchemaV15.self))
    try withTemporaryFolder { folder in
        let written = try write051Store(in: folder.url, now: now)
        let room = try write052Store(in: folder.url)
        #expect(room.count == 2)

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeRecordLines(context) == written.records)
            #expect(try shownLines(context, now: now) == written.shown)
            #expect(try keptRoomLines(context.fetch(FetchDescriptor<TimeBlock>())) == room)
            let projects = try context.fetch(FetchDescriptor<Project>())
            #expect(projects.count == written.records.count { $0.hasPrefix("project ") })
            #expect(projects.allSatisfy { !$0.usesOwnTasks && ($0.ownTasks ?? []).isEmpty && $0.ownTaskTracker == nil })
            #expect(projects.allSatisfy {
                $0.trackerChoice == ($0.trackerAccount.map { TrackerChoice.account($0.id) } ?? TrackerChoice.none)
            })
            #expect(try context.fetchCount(FetchDescriptor<OwnTask>()) == 0)
            let kinds = try context.fetch(FetchDescriptor<IssueLink>()).map(\.trackerKind)
            #expect(kinds.contains(.jira) && !kinds.contains(.ownTasks))
        }
    }
}
