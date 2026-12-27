@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #129: a store of schema version 5, as 0.4.0 writes it, opens in the
// current version with its data intact and nothing the later versions added,
// and the meeting an entry was made from survives closing and reopening the
// store. Card #136 rests the 0.5.0 migration claim on it. Each store lives in
// a temporary folder that is removed afterwards.

/// The migration plan up to version 5, as the Dev builds before card #129 knew it.
private enum V5MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
        ]
    }
}

/// What a store holds, one line per model, sorted, to compare before and after.
func storeContents(_ context: ModelContext) throws -> [String] {
    let workspaces = try context.fetch(FetchDescriptor<Workspace>()).map {
        "workspace \($0.id) \($0.name) \($0.colorKey) \($0.sortOrder) \($0.isArchived)"
    }
    let projects = try context.fetch(FetchDescriptor<Project>()).map {
        "project \($0.id) \($0.name) \($0.workspace?.name ?? "-") \($0.trackerAccount?.displayName ?? "-")"
    }
    let blockLines = try blocks(context).map {
        "block \($0.id) \($0.plannedStart) \($0.plannedMinutes) \($0.state) \($0.workspace?.name ?? "-") "
            + "\($0.project?.name ?? "-") \($0.issueLink?.key ?? "-")"
    }
    let entryLines = try entries(context).map {
        "entry \($0.id) \($0.start) \($0.end.map { "\($0)" } ?? "…") \($0.kind) \($0.source) "
            + "\($0.workspace?.name ?? "-") \($0.project?.name ?? "-") \($0.block?.id.uuidString ?? "-") "
            + "\($0.issueLink?.key ?? "-") \($0.note)"
    }
    let changes = try context.fetch(FetchDescriptor<ReviewChange>()).map {
        "change \($0.id) \($0.day) \($0.issueKey ?? "-") \($0.minutes.map(String.init) ?? "-") \($0.comment)"
    }
    let pushes = try context.fetch(FetchDescriptor<WorklogPush>()).map {
        "push \($0.id) \($0.day) \($0.issueKey) \($0.worklogID ?? "-") \($0.sentSeconds) \($0.sentComment) "
            + "\($0.isOutcomeUnknown) \($0.failureRaw ?? "-")"
    }
    return (workspaces + projects + blockLines + entryLines + changes + pushes).sorted()
}

/// The sample set at `now`, with its history, review and worklogs, as a Dev
/// build of version 5 wrote it into `folder`, and what it wrote.
private func writeV5Store(in folder: URL, now: Date) throws -> [String] {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try SampleData.seedReview(into: sample, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: sample, now: now, calendar: prague)
    try sample.save()

    let schema = Schema(versionedSchema: SchemaV5.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V5MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    try insertVersion3Copy(of: sample, into: context)
    // A review change is the same model in version 5 as now, and a push says nothing of whose time it holds.
    for old in try sample.fetch(FetchDescriptor<ReviewChange>()) {
        let copy = ReviewChange(day: old.day, projectID: old.projectID, issueKey: old.issueKey)
        copy.id = old.id
        copy.minutes = old.minutes
        copy.comment = old.comment
        copy.isLeftOut = old.isLeftOut
        context.insert(copy)
    }
    for old in try sample.fetch(FetchDescriptor<WorklogPush>()) {
        let copy = SchemaV5.WorklogPush(
            day: old.day, projectID: old.projectID, issueKey: old.issueKey, trackerAccountID: old.trackerAccountID,
        )
        copy.id = old.id
        copy.worklogID = old.worklogID
        copy.trackedSeconds = old.trackedSeconds
        copy.sentSeconds = old.sentSeconds
        copy.sentComment = old.sentComment
        copy.sentStart = old.sentStart
        copy.isOutcomeUnknown = old.isOutcomeUnknown
        copy.failureRaw = old.failureRaw
        copy.sentAt = old.sentAt
        context.insert(copy)
    }
    try context.save()
    return try storeContents(sample)
}

@Test func `a 0.4.0 store opens in the current version with its data intact and nothing later versions added`() throws {
    let now = local(12, 4, 14)
    try withTemporaryFolder { folder in
        let written = try writeV5Store(in: folder.url, now: now)
        #expect(written.count > 100)
        #expect(written.contains { $0.hasPrefix("push ") })
        #expect(written.contains { $0.hasPrefix("entry ") && $0.contains(" meeting calendar ") })

        for _ in 1 ... 2 {
            // Opened twice: the second time, the store is already at the current version.
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeContents(context) == written)
            #expect(try entries(context).allSatisfy { $0.calendarEventKey == nil })
            #expect(try context.fetchCount(FetchDescriptor<TimeOff>()) == 0)
            #expect(try context.fetchCount(FetchDescriptor<AcceptedProposal>()) == 0)
            #expect(try blocks(context).allSatisfy { $0.keptPlannedStart == nil && $0.keptPlannedMinutes == nil })
        }
    }
}

@Test func `the meeting an entry was made from survives closing and reopening the store`() throws {
    try withTemporaryFolder { folder in
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            let acme = Workspace(name: "Acme", color: .teal)
            context.insert(acme)
            try context.save()
            let engine = TimerEngine(context: context)
            try engine.start(acme, minutes: 120, rhythm: .none, at: nine)
            try engine.take(meetingEvent(20, 40, key: "event-1"), in: acme.id, at: at(50))
        }

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let made = try entries(context).filter { $0.calendarEventKey != nil }
        #expect(made.map(\.calendarEventKey) == ["event-1"])
        #expect(made.map(\.note) == ["Design review"])
        #expect(made.map(\.source) == [.calendar])
        #expect(try TimerEngine(context: context).isTaken(meetingEvent(60, 80, title: "Moved", key: "event-1")))
    }
}
