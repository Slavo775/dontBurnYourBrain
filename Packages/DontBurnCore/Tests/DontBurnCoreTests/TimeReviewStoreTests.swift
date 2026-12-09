@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #110: what he changed in the review survives a restart, and a store of
// schema version 3 opens in version 4 with its data intact.

/// The migration plan up to version 3, as the Dev builds before card #110 knew it.
private enum V3MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaV1.self, SchemaV2.self, SchemaV3.self]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
        ]
    }
}

/// The sample set at `now` with its history, as a Dev build of version 3 wrote it into `folder`,
/// and what it wrote.
private func writeV3Store(in folder: URL, now: Date) throws -> [String] {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try sample.save()

    let schema = Schema(versionedSchema: SchemaV3.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let container = try ModelContainer(for: schema, migrationPlan: V3MigrationPlan.self, configurations: configuration)
    let context = ModelContext(container)
    try insertVersion3Copy(of: sample, into: context)
    try context.save()
    return try contents(sample)
}

/// What a store holds, model by model, to compare it before and after.
private func contents(_ context: ModelContext) throws -> [String] {
    let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))
    let projects = try context.fetch(FetchDescriptor<Project>(sortBy: [SortDescriptor(\.name)]))
    let accounts = try context.fetch(FetchDescriptor<TrackerAccount>(sortBy: [SortDescriptor(\.displayName)]))
    let presets = try context.fetch(FetchDescriptor<FocusPreset>(sortBy: [SortDescriptor(\.name)]))
    return try workspaces.map { "\($0.id) \($0.name) \($0.roundingStepMinutes) \($0.breaksCount)" }
        + projects.map {
            "\($0.id) \($0.name) \($0.workspace?.name ?? "-") \($0.isTimeTracked) "
                + "\($0.trackerAccount?.displayName ?? "-") \($0.trackerScope ?? "-")"
        }
        + accounts.map { "\($0.id) \($0.kind) \($0.baseAddress)" }
        + presets.map { "\($0.id) \($0.name) \($0.focusMinutes)/\($0.breakMinutes)" }
        + blocks(context).map {
            "\($0.id) \($0.plannedStart) \($0.state) \($0.project?.name ?? "-") \($0.issueLink?.key ?? "-")"
        }
        + entries(context).map {
            "\($0.id) \($0.start) \($0.end.map { "\($0)" } ?? "…") \($0.kind) \($0.project?.name ?? "-") "
                + "\($0.issueLink?.key ?? "-") \($0.issueLink?.trackerAccount?.displayName ?? "-") \($0.note)"
        }
}

@Test func `a store of version 3 opens in version 4 with its data intact and no review change`() throws {
    let now = local(12, 4, 1, 55)
    try withTemporaryFolder { folder in
        let written = try writeV3Store(in: folder.url, now: now)

        for _ in 1 ... 2 {
            // Opened twice: the second time, the store is already at version 4.
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try contents(context) == written)
            #expect(written.count > 100)
            #expect(try context.fetchCount(FetchDescriptor<ReviewChange>()) == 0)
            #expect(try context.fetchCount(FetchDescriptor<IssueLink>()) > 3)
            #expect(try TimeReview.isOffered(in: context, keepsTime: sampleKeepsTime))
        }
    }
}

/// The review of Tuesday 1 December in `context`, read on Thursday at 14:00.
private func tuesdayReview(in context: ModelContext) throws -> TimeReview {
    try TimeReview(day: local(12, 1), in: context, now: local(12, 3, 14), calendar: prague, keepsTime: sampleKeepsTime)
}

@Test func `what he changed in the review survives closing and reopening the store`() throws {
    let now = local(12, 3, 14)
    try withTemporaryFolder { folder in
        var before: [String] = []
        do {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            try SampleData.seed(into: context, now: now)
            try SampleData.seedReview(into: context, now: now, calendar: prague)
            func row(_ key: String?) throws -> TimeReview.Row {
                try #require(try tuesdayReview(in: context).rows.first { $0.issue?.key == key })
            }
            try row("ACM-412").keep(wholeMinutes(191), in: context)
            try row("ACM-412").keep(comment: "Checkout, \"the redirect\"\nfixed", in: context)
            try row("ACM-415").keep(isLeftOut: true, in: context)
            try row(nil).relink(to: SampleData.issues[2], in: context, at: now)
            before = try reviewLines(tuesdayReview(in: context))
        }
        #expect(before == [
            "Web shop ACM-398 23/0 → 30", "Web shop ACM-412 91/12 → 191", "Web shop ACM-415 53/0 → 60 out",
        ])

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let review = try tuesdayReview(in: context)
        #expect(reviewLines(review) == before)
        #expect(review.rows[1].comment == "Checkout, \"the redirect\"\nfixed")
        #expect(review.rows[1].ownTime == wholeMinutes(191))
        #expect(review.toSend == wholeMinutes(30 + 191))
        #expect(try context.fetchCount(FetchDescriptor<ReviewChange>()) == 2)
    }
}
