@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Cards #286 and #287: a main store as 0.5.5 writes it, version 20 by 0.5.5's
// own migration plan, with a project whose time is also copied, opens in the
// current version, twice, with every record, copy and reading as it was. No
// project says when its tracker changed, because 0.5.5 did not keep that.
// The store lives in a temporary folder that is removed afterwards.

/// One line for each place and each copy. What a place holds since version 20 is the same in both versions.
private func copyLines(_ context: ModelContext, places: [String]) throws -> [String] {
    let copies = try context.fetch(FetchDescriptor<TimeCopy>()).map { copy in
        "copy \(copy.id) \(copy.day) \(copy.projectID) '\(copy.topicKey)' \(copy.isAgents) \(copy.trackerAccountID) "
            + "\(copy.scope) \(copy.worklogID ?? "-") \(copy.sentSeconds) \(copy.sentComment) \(copy.sentStart) "
            + "\(copy.isOutcomeUnknown) \(copy.failureRaw ?? "-")"
    }
    return (places + copies).sorted()
}

@Test func `a 0.5.5 store opens in the current version twice, with its copies and no day of a change`() throws {
    let now = tuesday(10)
    try withTemporaryFolder { folder in
        let old = try storeContext(SchemaV20.self, in: folder.url)
        try SampleData.seed(into: old, now: now)
        try SampleData.seedHistory(into: old, now: now, calendar: prague)
        try SampleData.seedReview(into: old, now: now, calendar: prague)
        try SampleData.seedWorklogs(into: old, now: now, calendar: prague)
        let project = try #require(try old.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
        let account = TrackerAccount(kind: .tasksApp, baseAddress: acmeTasksAddress, displayName: "Tasks app")
        old.insert(account)
        let day = prague.startOfDay(for: now)
        let place = SchemaV20.TimeCopyPlace(
            projectID: project.id, trackerAccountID: account.id, scope: "acme-web", isPrivate: true, since: day,
        )
        old.insert(place)
        // The model of a copy is the same in both versions, and this place only gives it its names.
        let named = TimeCopyPlace(projectID: project.id, trackerAccountID: account.id, scope: "acme-web", since: day)
        let copy = TimeCopy(day: day, topicKey: "", isAgents: false, place: named)
        copy.worklogID = "h1"
        copy.sentSeconds = 4800
        old.insert(copy)
        try old.save()
        let places = try old.fetch(FetchDescriptor<SchemaV20.TimeCopyPlace>()).map {
            "place \($0.id) \($0.projectID) \($0.trackerAccountID) \($0.scope) \($0.isPrivate) \($0.since) "
                + "\($0.waitsSince)"
        }
        let (records, shown) = try (storeRecordLines(old), shownLines(old, now: now))
        let copies = try copyLines(old, places: places)
        #expect(copies.count == 2)

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeRecordLines(context) == records)
            #expect(try shownLines(context, now: now) == shown)
            let kept = try context.fetch(FetchDescriptor<TimeCopyPlace>())
            #expect(kept.map(\.becameOwnAt) == [nil])
            #expect(try copyLines(context, places: kept.map {
                "place \($0.id) \($0.projectID) \($0.trackerAccountID) \($0.scope) \($0.isPrivate) \($0.since) "
                    + "\($0.waitsSince)"
            }) == copies)
        }
    }
}
