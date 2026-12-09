@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #137: each workspace sets its rounding step and whether breaks count,
// and Time review follows them on any day. A row in the tracker reads changed
// after a change, a number he typed stays, and no stored entry changes.

/// Read the next day, so the review is of a day other than today.
private let nextDay = at(2000)

/// The review of nine's day, read the next day.
private func pastReview(_ desk: ReviewDesk) throws -> TimeReview {
    try desk.review(now: nextDay)
}

// MARK: - The step's choices

@Test func `the rounding step choices are the owner's six`() {
    #expect(WorkspaceRoster.roundingStepChoices == [1, 5, 10, 15, 30, 60])
}

@Test(arguments: [1, 5, 10, 15, 30, 60])
func `a stored step in the list leaves the choices as they are`(minutes: Int) {
    #expect(WorkspaceRoster.roundingStepChoices(including: minutes) == WorkspaceRoster.roundingStepChoices)
}

@Test func `a stored step outside the list is shown in its sorted place`() {
    #expect(WorkspaceRoster.roundingStepChoices(including: 0) == [0, 1, 5, 10, 15, 30, 60])
    #expect(WorkspaceRoster.roundingStepChoices(including: 20) == [1, 5, 10, 15, 20, 30, 60])
    #expect(WorkspaceRoster.roundingStepChoices(including: 90) == [1, 5, 10, 15, 30, 60, 90])
}

// MARK: - When Round to shows

@Test func `the Round to row shows only for a workspace with a tracked project whose tracker keeps time`() throws {
    let desk = try ReviewDesk()
    let empty = Workspace(name: "New workspace", color: .slate, sortOrder: 3)
    desk.context.insert(empty)
    try desk.context.save()

    // Acme's Web shop is on Jira. Personal's Side project is on Trello, which
    // keeps no time, and its Reading is not tracked. Globex's Data platform has no tracker.
    #expect(TimeReview.isOffered(for: desk.acme, keepsTime: sampleKeepsTime))
    #expect(!TimeReview.isOffered(for: desk.issues.desk.personal, keepsTime: sampleKeepsTime))
    #expect(!TimeReview.isOffered(for: desk.issues.desk.globex, keepsTime: sampleKeepsTime))
    #expect(!TimeReview.isOffered(for: empty, keepsTime: sampleKeepsTime))
    #expect(!TimeReview.isOffered(for: desk.acme) { _ in false })

    // A Jira project whose time is not tracked is not enough.
    try desk.issues.untrackWebShop()
    #expect(!TimeReview.isOffered(for: desk.acme, keepsTime: sampleKeepsTime))
}

@Test func `with the sample data Acme rounds to 15 and counts breaks, and only Acme shows the Round to row`() throws {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: local(12, 9, 10))
    let workspaces = try context.fetch(FetchDescriptor<Workspace>(sortBy: [SortDescriptor(\.sortOrder)]))

    #expect(workspaces.map(\.name) == ["Acme", "Globex", "Personal"])
    #expect(workspaces.map(\.roundingStepMinutes) == [15, 15, 15])
    #expect(workspaces.map(\.breaksCount) == [true, true, false])
    #expect(workspaces.map { TimeReview.isOffered(for: $0, keepsTime: sampleKeepsTime) } == [true, false, false])
}

// MARK: - Time review follows the workspace

@Test func `a changed step rounds the workspace's rows on a day before today`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 53, on: issue412)
    try desk.entry(60, 83, on: issue415)
    try desk.entry(90, 98, on: nil)

    #expect(try reviewLines(pastReview(desk)) == [
        "Web shop ACM-412 53/0 → 60", "Web shop ACM-415 23/0 → 30", "Web shop - 8/0 → 15",
    ])

    for (step, expected) in [
        (5, ["Web shop ACM-412 53/0 → 55", "Web shop ACM-415 23/0 → 25", "Web shop - 8/0 → 10"]),
        (60, ["Web shop ACM-412 53/0 → 60", "Web shop ACM-415 23/0 → 0", "Web shop - 8/0 → 0"]),
        (1, ["Web shop ACM-412 53/0 → 53", "Web shop ACM-415 23/0 → 23", "Web shop - 8/0 → 8"]),
    ] {
        desk.acme.roundingStepMinutes = step
        try desk.context.save()
        let review = try pastReview(desk)
        #expect(reviewLines(review) == expected, "step \(step)")
        #expect(review.rows.map(\.stepMinutes) == [step, step, step])
        // The row without an issue is never sent.
        #expect(review.toSend == review.rows.prefix(2).reduce(0) { $0 + $1.toTracker })
    }
}

@Test func `breaks off leaves the breaks out of Tracked and Goes to the tracker, on a day before today`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 79, on: issue412)
    try desk.entry(79, 91, on: issue412, kind: .break)
    try desk.entry(91, 144, on: issue415)

    let counted = try pastReview(desk)
    #expect(reviewLines(counted) == ["Web shop ACM-412 91/12 → 90", "Web shop ACM-415 53/0 → 60"])
    #expect(counted.tracked == wholeMinutes(144))
    #expect(counted.toSend == wholeMinutes(150))

    desk.acme.breaksCount = false
    try desk.context.save()
    let left = try pastReview(desk)
    #expect(reviewLines(left) == ["Web shop ACM-412 79/0 → 75", "Web shop ACM-415 53/0 → 60"])
    #expect(left.tracked == wholeMinutes(132))
    #expect(left.toSend == wholeMinutes(135))

    // Another workspace's switch leaves Acme's rows alone.
    desk.acme.breaksCount = true
    desk.issues.desk.globex.breaksCount = false
    desk.issues.desk.globex.roundingStepMinutes = 60
    try desk.context.save()
    #expect(try reviewLines(pastReview(desk)) == reviewLines(counted))
}

// MARK: - Rows in the tracker

@Test func `a sent row reads changed after its workspace's step or breaks change, and sent when they go back`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 53, on: issue415)
    // 52 minutes and a 12 minute break: 1:04, which goes as 1:00 in steps of 15.
    try desk.entry(60, 112, on: issue412)
    try desk.entry(112, 124, on: issue412, kind: .break)
    try desk.sentPush("ACM-412", id: "20003", minutes: 60)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60)
    #expect(try stateLines(pastReview(desk)) == ["ACM-412 sent -", "ACM-415 sent -"])

    desk.acme.roundingStepMinutes = 5
    try desk.context.save()
    #expect(try stateLines(pastReview(desk)) == [
        "ACM-412 changed(trackerSeconds: 3600) update", "ACM-415 changed(trackerSeconds: 3600) update",
    ])
    #expect(try desk.row("ACM-412", now: nextDay).toTracker == wholeMinutes(65))
    #expect(try desk.row("ACM-415", now: nextDay).toTracker == wholeMinutes(55))

    desk.acme.roundingStepMinutes = 15
    desk.acme.breaksCount = false
    try desk.context.save()
    // 52 minutes without the break go as 0:45. ACM-415 has no break.
    #expect(try stateLines(pastReview(desk)) == ["ACM-412 changed(trackerSeconds: 3600) update", "ACM-415 sent -"])
    #expect(try desk.row("ACM-412", now: nextDay).toTracker == wholeMinutes(45))

    desk.acme.breaksCount = true
    try desk.context.save()
    #expect(try stateLines(pastReview(desk)) == ["ACM-412 sent -", "ACM-415 sent -"])
}

@Test func `a number he typed stays when the workspace's step or breaks change`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(50, 62, on: issue412, kind: .break)
    try desk.row("ACM-412", now: nextDay).keep(wholeMinutes(70), in: desk.context)
    try desk.sentPush("ACM-412", id: "20003", minutes: 70)

    desk.acme.roundingStepMinutes = 30
    desk.acme.breaksCount = false
    try desk.context.save()

    let row = try desk.row("ACM-412", now: nextDay)
    #expect(row.rounded == wholeMinutes(60))
    #expect(row.ownTime == wholeMinutes(70))
    #expect(row.toTracker == wholeMinutes(70))
    #expect(row.worklogState == .sent)
    #expect(row.pendingAction == nil)
}

@MainActor
@Test func `a row changed by a new step updates its worklog on the next send`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 53, on: issue415)
    try await desk.sendDay(through: tracker)
    #expect(try desk.pushLines() == ["ACM-415 30001 60/53 -"])

    desk.acme.roundingStepMinutes = 5
    try desk.context.save()
    #expect(try stateLines(desk.review()) == ["ACM-415 changed(trackerSeconds: 3600) update"])
    // Nothing goes out until he sends.
    #expect(tracker.calls("update") == [])

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.map(\.action) == [.update])
    #expect(tracker.calls("update") == ["update ACM-415 30001 3300"])
    #expect(try desk.pushLines() == ["ACM-415 30001 55/53 -"])
    #expect(try stateLines(desk.review()) == ["ACM-415 sent -"])
}

// MARK: - Stored entries

@Test func `changing the step and the breaks switch never changes a stored entry`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 53, on: issue412)
    try desk.entry(53, 65, on: issue412, kind: .break)
    try desk.entry(65, 88, on: nil)
    let before = try entryLines(desk.context)
    let durations = try entries(desk.context).map { $0.end?.timeIntervalSince($0.start) }

    for (step, breaks) in [(5, false), (60, true), (1, false), (15, true)] {
        desk.acme.roundingStepMinutes = step
        desk.acme.breaksCount = breaks
        try desk.context.save()
        _ = try pastReview(desk)
        _ = try desk.review()
    }

    #expect(try entryLines(desk.context) == before)
    #expect(try entries(desk.context).map { $0.end?.timeIntervalSince($0.start) } == durations)
    #expect(before == ["work 0–53 ACM-412", "break 53–65 ACM-412", "work 65–88 -"])
}
