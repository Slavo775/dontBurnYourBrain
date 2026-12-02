@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// A store written by v0.3.0 holds schema version 2. Version 3 opens it with a
// lightweight stage: every field and link comes back, presets and rhythm
// copies included, and the tracker fields and models start empty.

/// The migration plan of v0.3.0, which knew versions 1 and 2.
private enum V030MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self]
    }

    static var stages: [MigrationStage] {
        [.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)]
    }
}

/// The identifiers of what ``writeV030Store(in:)`` wrote.
private struct WrittenIDs {
    let workspaces: [UUID]
    let projects: [UUID]
    let blocks: [UUID]
    /// Earliest first.
    let entries: [UUID]
    let preset: UUID
}

/// The sample set as v0.3.0 stored it, in the models of version 2: a preset
/// that Acme follows, and a done block that copied it.
private struct V030Set {
    let acme = SchemaV2.Workspace(name: "Acme", color: .teal)
    let globex = SchemaV2.Workspace(name: "Globex", color: .indigo, sortOrder: 1)
    let personal = SchemaV2.Workspace(name: "Personal", color: .ochre, sortOrder: 2)
    let preset = SchemaV2.FocusPreset(
        name: "Long focus", focusMinutes: 50, breakMinutes: 10, longBreakMinutes: 20, roundsBeforeLongBreak: 3,
        resumesAfterBreak: false,
    )
    let webShop: SchemaV2.Project
    let dataPlatform: SchemaV2.Project
    let reading: SchemaV2.Project
    let finished: SchemaV2.TimeBlock
    let planned: SchemaV2.TimeBlock
    let work: SchemaV2.TimeEntry
    let pause: SchemaV2.TimeEntry
    let moreWork: SchemaV2.TimeEntry
    let meeting: SchemaV2.TimeEntry
    let manual: SchemaV2.TimeEntry

    init() {
        acme.defaultBlockMinutes = 90
        acme.focusPreset = preset
        globex.roundingStepMinutes = 30
        personal.breaksCount = false
        personal.isArchived = true

        webShop = SchemaV2.Project(name: "Web shop", workspace: acme)
        dataPlatform = SchemaV2.Project(name: "Data platform", workspace: globex)
        reading = SchemaV2.Project(name: "Reading", workspace: personal, isTimeTracked: false, sortOrder: 1)
        reading.isArchived = true

        finished = SchemaV2.TimeBlock(workspace: acme, plannedStart: nine, plannedMinutes: 90, state: .done)
        finished.project = webShop
        finished.focusPreset = preset
        finished.focusMinutes = 50
        finished.breakMinutes = 10
        finished.longBreakMinutes = 20
        finished.roundsBeforeLongBreak = 3
        finished.resumesAfterBreak = false
        planned = SchemaV2.TimeBlock(workspace: globex, plannedStart: at(180), plannedMinutes: 45)
        planned.project = dataPlatform

        work = SchemaV2.TimeEntry(workspace: acme, start: nine, end: at(50), block: finished, note: "ACM-412")
        work.project = webShop
        pause = SchemaV2.TimeEntry(workspace: acme, start: at(50), end: at(60), kind: .break, block: finished)
        pause.plannedMinutes = 10
        moreWork = SchemaV2.TimeEntry(workspace: acme, start: at(60), end: at(90), block: finished)
        moreWork.project = webShop
        meeting = SchemaV2.TimeEntry(
            workspace: globex, start: at(120), end: at(150), kind: .meeting, source: .calendar, note: "GLX-88",
        )
        meeting.project = dataPlatform
        manual = SchemaV2.TimeEntry(
            workspace: personal, start: at(-1440), end: at(-1380), source: .manual, note: "Release checklist",
        )
    }

    /// Every model of the set.
    var models: [any PersistentModel] {
        [
            acme, globex, personal, preset, webShop, dataPlatform, reading, finished, planned,
            work, pause, moreWork, meeting, manual,
        ]
    }

    /// The identifiers of the set.
    var ids: WrittenIDs {
        WrittenIDs(
            workspaces: [acme.id, globex.id, personal.id],
            projects: [webShop.id, dataPlatform.id, reading.id],
            blocks: [finished.id, planned.id],
            entries: [manual.id, work.id, pause.id, moreWork.id, meeting.id],
            preset: preset.id,
        )
    }
}

/// Writes the sample set into `folder` with version 2, as v0.3.0 did, and closes the store.
private func writeV030Store(in folder: URL) throws -> WrittenIDs {
    let schema = Schema(versionedSchema: SchemaV2.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(
        for: schema, migrationPlan: V030MigrationPlan.self, configurations: configuration,
    )
    let context = ModelContext(container)
    let set = V030Set()
    for model in set.models {
        context.insert(model)
    }
    try context.save()
    return set.ids
}

/// Checks that the workspaces, projects and preset came back intact, with no tracker.
private func expectSettingsMigrated(_ context: ModelContext, ids: WrittenIDs) throws {
    let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
    #expect(workspaces.map(\.id) == ids.workspaces)
    #expect(workspaces.map(\.name) == ["Acme", "Globex", "Personal"])
    #expect(workspaces.map(\.color) == [.teal, .indigo, .ochre])
    #expect(workspaces.map(\.defaultBlockMinutes) == [90, 60, 60])
    #expect(workspaces.map(\.roundingStepMinutes) == [15, 30, 15])
    #expect(workspaces.map(\.breaksCount) == [true, true, false])
    #expect(workspaces.map(\.isArchived) == [false, false, true])
    #expect(workspaces.map { $0.focusPreset?.id } == [ids.preset, nil, nil])
    #expect(workspaces.map { $0.projects?.count } == [1, 1, 1])
    #expect(workspaces.map { $0.blocks?.count } == [1, 1, 0])
    #expect(workspaces.map { $0.entries?.count } == [3, 1, 1])

    let projects = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.name)]))
    #expect(projects.map(\.name) == ["Data platform", "Reading", "Web shop"])
    #expect(projects.map(\.id) == [ids.projects[1], ids.projects[2], ids.projects[0]])
    #expect(projects.map { $0.workspace?.name } == ["Globex", "Personal", "Acme"])
    #expect(projects.map(\.sortOrder) == [0, 1, 0])
    #expect(projects.map(\.isTimeTracked) == [true, false, true])
    #expect(projects.map(\.isArchived) == [false, true, false])
    #expect(projects.allSatisfy { $0.trackerScope == nil && $0.trackerAccount == nil })

    let presets = try context.fetch(FetchDescriptor<FocusPreset>())
    #expect(presets.map(\.id) == [ids.preset])
    let preset = try #require(presets.first)
    #expect(preset.name == "Long focus")
    let plan: [Int] = [preset.focusMinutes, preset.breakMinutes, preset.longBreakMinutes, preset.roundsBeforeLongBreak]
    #expect(plan == [50, 10, 20, 3])
    #expect(!preset.resumesAfterBreak)
    #expect(preset.workspaces?.map(\.name) == ["Acme"])
    #expect(preset.blocks?.map(\.id) == [ids.blocks[0]])
}

/// Checks that the blocks and entries came back intact, with no issue link.
private func expectTimeMigrated(_ context: ModelContext, ids: WrittenIDs) throws {
    let migratedBlocks = try blocks(context)
    #expect(migratedBlocks.map(\.id) == ids.blocks)
    #expect(migratedBlocks.map(\.plannedStart) == [nine, at(180)])
    #expect(migratedBlocks.map(\.plannedMinutes) == [90, 45])
    #expect(migratedBlocks.map(\.state) == [.done, .planned])
    #expect(migratedBlocks.map { $0.workspace?.name } == ["Acme", "Globex"])
    #expect(migratedBlocks.map { $0.project?.name } == ["Web shop", "Data platform"])
    #expect(migratedBlocks.map { $0.entries?.count } == [3, 0])
    #expect(migratedBlocks.map(rhythmCopy(of:)) == [[50, 10, 20, 3], [0, 0, 0, 0]])
    #expect(migratedBlocks.map(\.resumesAfterBreak) == [false, true])
    #expect(migratedBlocks.map { $0.focusPreset?.id } == [ids.preset, nil])
    #expect(migratedBlocks.allSatisfy { $0.issueLink == nil })

    let migratedEntries = try entries(context)
    #expect(migratedEntries.map(\.id) == ids.entries)
    #expect(migratedEntries.map(\.start) == [at(-1440), nine, at(50), at(60), at(120)])
    #expect(migratedEntries.map(\.end) == [at(-1380), at(50), at(60), at(90), at(150)])
    #expect(migratedEntries.map(\.kind) == [.work, .work, .break, .work, .meeting])
    #expect(migratedEntries.map(\.source) == [.manual, .timer, .timer, .timer, .calendar])
    #expect(migratedEntries.map(\.note) == ["Release checklist", "ACM-412", "", "", "GLX-88"])
    #expect(migratedEntries.map(\.plannedMinutes) == [nil, nil, 10, nil, nil])
    #expect(migratedEntries.map { $0.workspace?.name } == ["Personal", "Acme", "Acme", "Acme", "Globex"])
    #expect(migratedEntries.map { $0.project?.name } == [nil, "Web shop", nil, "Web shop", "Data platform"])
    #expect(migratedEntries.map { $0.block?.id } == [nil, ids.blocks[0], ids.blocks[0], ids.blocks[0], nil])
    #expect(migratedEntries.allSatisfy { $0.issueLink == nil })

    #expect(try context.fetchCount(FetchDescriptor<TrackerAccount>()) == 0)
    #expect(try context.fetchCount(FetchDescriptor<IssueLink>()) == 0)
}

@Test func `a store from 0.3.0 opens in version 3 with its data intact and no tracker or issue link`() throws {
    try withTemporaryFolder { folder in
        let ids = try writeV030Store(in: folder.url)

        for _ in 1 ... 2 {
            // Opened twice: the second time, the store is already at version 3.
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            try expectSettingsMigrated(context, ids: ids)
            try expectTimeMigrated(context, ids: ids)
        }
    }
}

@Test func `after the migration a project takes a tracker account and its block and entry an issue`() throws {
    try withTemporaryFolder { folder in
        let ids = try writeV030Store(in: folder.url)
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let webShop = try #require(context.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
            let account = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
            context.insert(account)
            webShop.trackerAccount = account
            webShop.trackerScope = "ACM"
            let block = try #require(blocks(context).first)
            let work = try #require(entries(context).first { $0.note == "ACM-412" })
            try block.link(SampleData.issues[0], from: account)
            try work.link(SampleData.issues[0], from: account)
            try context.save()
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let links = try context.fetch(FetchDescriptor<IssueLink>())
        #expect(links.map(\.key) == ["ACM-412", "ACM-412"])
        #expect(Set(links.compactMap { $0.block?.id }) == [ids.blocks[0]])
        #expect(Set(links.compactMap { $0.entry?.id }) == [ids.entries[1]])
        #expect(links.allSatisfy { $0.trackerAccount?.displayName == "Acme Jira" })
        let webShop = try #require(context.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
        #expect(webShop.trackerScope == "ACM")
        #expect(webShop.trackerAccount?.projects?.count == 1)
    }
}
