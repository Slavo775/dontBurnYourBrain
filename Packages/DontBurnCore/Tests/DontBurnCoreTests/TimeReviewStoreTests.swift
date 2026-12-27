@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #110: what he changed in the review survives a restart.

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
