@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #147: what he accepts in a store 0.5.0 wrote and this version moved on
// survives closing and reopening it, with no issue title in it. Each store
// lives in a temporary folder that is removed afterwards.

@Test func `what he accepted in a migrated store survives reopening it, with no issue title in the store`() throws {
    let now = local(12, 7, 14)
    let title = "Invented agent title for the store check"
    try withTemporaryFolder { folder in
        try writeSample050Store(in: folder.url, now: now)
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
