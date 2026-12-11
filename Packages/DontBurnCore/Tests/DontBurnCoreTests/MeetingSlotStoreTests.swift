@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #176: version 14 adds a meeting's key to every block, optional, so a
// store of version 13 that holds blocks opens with each one as it was and
// no key, and a meeting slot then counted in it stays after a restart.

/// The migration plan as it stood at version 13, to write a store of that version.
private enum V13MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        Array(DontBurnMigrationPlan.schemas.prefix(13))
    }

    static var stages: [MigrationStage] {
        Array(DontBurnMigrationPlan.stages.prefix(12))
    }
}

/// Writes into `folder` a store of version 13, with version 13's own
/// models: Acme's done block on Web shop with its work, a planned Acme block
/// with a note, and a planned lunch break.
private func writeV13Store(in folder: URL) throws {
    let context = try ModelContext(storeContainer(SchemaV13.self, plan: V13MigrationPlan.self, in: folder))
    let acme = SchemaV12.Workspace(name: "Acme", color: .teal)
    acme.id = v11WorkspaceIDs[0]
    context.insert(acme)
    let webShop = SchemaV12.Project(name: "Web shop", workspace: acme)
    context.insert(webShop)
    let done = SchemaV12.TimeBlock(workspace: acme, plannedStart: monday(9), plannedMinutes: 60, state: .done)
    context.insert(done)
    done.project = webShop
    let work = SchemaV12.TimeEntry(workspace: acme, start: monday(9), end: monday(10), block: done, note: "Checkout")
    context.insert(work)
    work.project = webShop
    let planned = SchemaV12.TimeBlock(workspace: acme, plannedStart: monday(15), plannedMinutes: 45)
    planned.note = "Release"
    context.insert(planned)
    context.insert(SchemaV12.TimeBlock(.break, plannedStart: monday(12), plannedMinutes: 60, note: "Lunch"))
    try context.save()
}

@Test func `a store of version 13 keeps every block with no meeting key, and a slot counted after it stays`() throws {
    try withTemporaryFolder { folder in
        try writeV13Store(in: folder.url)
        let weekly = calendarEvent("Acme weekly", monday(10), monday(11))
        var records: [String] = []

        for open in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let all = try context.fetch(FetchDescriptor<TimeBlock>())
            #expect(all.allSatisfy { $0.calendarEventKey == nil })
            #expect(try blockLines(blocks(context)) == ["Acme 9:00+60", "Acme 15:00+45"])
            #expect(all.map { "\($0.kindRaw) \($0.note)" }.sorted() == ["break Lunch", "work ", "work Release"])
            let entry = try #require(try entries(context).first)
            #expect(entry.block?.project?.name == "Web shop")
            #expect(entry.note == "Checkout")
            if open == 1 {
                records = try storeLines(context)
            } else {
                #expect(try storeLines(context) == records)
            }
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let acme = try #require(try context.fetch(FetchDescriptor<Workspace>()).first)
        try TimerEngine(context: context).count(weekly, for: acme.id, at: morning)

        let reopened = try ModelContext(ModelStore.onDisk(in: folder.url))
        let choices = counting((acmeTeam, acme.id))
        let day = MeetingDay(monday(12), in: prague, events: [weekly], choices: choices)
        let slots = try MeetingSlots(day, in: reopened)
        #expect(slots.workspace(for: weekly)?.name == "Acme")
        #expect(try reopened.fetch(FetchDescriptor<TimeBlock>()).compactMap(\.calendarEventKey) == [weekly.key])
    }
}
