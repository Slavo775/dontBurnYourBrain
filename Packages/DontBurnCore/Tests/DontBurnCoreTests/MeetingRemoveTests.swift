@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #176: "Remove from tracked time" takes a meeting back. Its entries in
// a block become that block's work again, its entries with no block and
// every slot with its key are deleted, and nothing is taken back from the
// tracker. Times are minutes after nine, and the meeting is the Acme
// calendar's design review from 20 to 40 unless a test says otherwise.

private let review = meetingEvent(20, 40)

/// Acme's Web shop block of two hours from nine on `ACM-412`, with the note
/// "Checkout", and `meeting`, the review unless said otherwise, taken from
/// it at 50 in `workspace`.
private func reviewTakenFromWebShop(
    _ meeting: CalendarEvent = review, in workspace: (IssueDesk) -> Workspace = { $0.desk.acme },
) throws -> IssueDesk {
    let issues = try IssueDesk()
    try issues.engine.start(
        issues.desk.acme, minutes: 120, project: issues.webShop, issue: issue412, rhythm: .none, at: nine,
    )
    try issues.block().note = "Checkout"
    try issues.engine.take(meeting, in: workspace(issues).id, at: at(50))
    return issues
}

/// The offer of the review at `now`, as ``offerLine(_:)`` writes it.
private func reviewOffer(_ desk: Desk, at now: Date) throws -> String {
    let offers = try desk.meetingOffers([review], on: nine, at: now)
    return try offerLine(#require(offers.offer(for: review)))
}

@Test func `a meeting's time in a block is its work again, with its project, note and its own issue`() throws {
    let issues = try reviewTakenFromWebShop()
    // The work before the review moved to ACM-415, and the piece keeps the issue it still has.
    try entries(issues.context)[0].link(fitting: issue415)
    try issues.context.save()
    let links = try linkCount(issues.context)
    #expect(try entryLines(issues.context) == ["work 0–20 ACM-415", "meeting 20–40 ACM-412", "work 40–… ACM-412"])

    try issues.engine.removeFromTrackedTime(review, at: at(60))

    // Not joined back into one entry, a known limit.
    #expect(try entryLines(issues.context) == ["work 0–20 ACM-415", "work 20–40 ACM-412", "work 40–… ACM-412"])
    let piece = try entries(issues.context)[1]
    #expect(try piece.block === issues.block())
    #expect(piece.workspace === issues.desk.acme)
    #expect(piece.project === issues.webShop)
    #expect(piece.note == "Checkout")
    #expect(piece.source == .timer)
    #expect(piece.calendarEventKey == nil)
    // The piece keeps its own link, and none is added.
    #expect(try linkCount(issues.context) == links)
    #expect(try !issues.engine.isTaken(review))
    #expect(try reviewOffer(issues.desk, at: at(60)) == "add Acme [Acme Globex Personal]")
    try expectHistoryKeepsRules(issues.context)
}

@Test func `a meeting of another workspace in a block goes back to the block's workspace, project and issue`() throws {
    let issues = try reviewTakenFromWebShop { $0.desk.globex }
    let taken = try #require(try entries(carrying: review, in: issues.context).first)
    #expect(taken.workspace === issues.desk.globex)
    #expect(taken.project == nil)

    try issues.engine.removeFromTrackedTime(review, at: at(60))

    #expect(try entryLines(issues.context) == ["work 0–20 ACM-412", "work 20–40 ACM-412", "work 40–… ACM-412"])
    let piece = try entries(issues.context)[1]
    #expect(piece.workspace === issues.desk.acme)
    #expect(piece.project === issues.webShop)
    #expect(piece.note == "Checkout")
    try expectHistoryKeepsRules(issues.context)
}

/// A meeting from `start` taken from Web shop's work in Globex, so its
/// piece has no issue, then entry `relinked` given the issue `relinkedTo`
/// names, or none, and the entries once it is removed from tracked time.
struct IssueFallbackCase: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let start: Double
    let relinked: Int
    let relinkedTo: String?
    let expected: [String]
}

@Test(arguments: [
    IssueFallbackCase(
        testDescription: "the issue of the work before", start: 20, relinked: 0, relinkedTo: issue415.key,
        expected: ["work 0–20 ACM-415", "work 20–40 ACM-415", "work 40–… ACM-412"],
    ),
    // The work after moved to ACM-415, so the block's issue is seen taken, not the next work's.
    IssueFallbackCase(
        testDescription: "the block's issue with no work before", start: 0, relinked: 1, relinkedTo: issue415.key,
        expected: ["work 0–20 ACM-412", "work 20–… ACM-415"],
    ),
    IssueFallbackCase(
        testDescription: "none when the work before has none", start: 20, relinked: 0, relinkedTo: nil,
        expected: ["work 0–20 -", "work 20–40 -", "work 40–… ACM-412"],
    ),
])
func `a piece with no issue takes the work before's, else the block's`(fallback: IssueFallbackCase) throws {
    let meeting = meetingEvent(fallback.start, fallback.start + 20)
    let issues = try reviewTakenFromWebShop(meeting) { $0.desk.globex }
    let taken = try #require(try entries(carrying: meeting, in: issues.context).first)
    #expect(taken.issueLink == nil)
    let issue = SampleData.issues.first { $0.key == fallback.relinkedTo }
    try entries(issues.context)[fallback.relinked].link(fitting: issue)
    try issues.context.save()

    try issues.engine.removeFromTrackedTime(meeting, at: at(60))

    #expect(try entryLines(issues.context) == fallback.expected)
    #expect(try issues.block().issueLink?.key == issue412.key)
}

@Test func `a meeting with no block is deleted, and so is every slot with its key`() throws {
    let desk = try Desk()
    try desk.engine.count(review, for: desk.acme.id, at: at(0))
    // A second slot with the same key, as another Mac can sync in.
    let synced = TimeBlock(.meeting, plannedStart: review.start, plannedMinutes: 20, note: "")
    desk.context.insert(synced)
    synced.workspace = desk.globex
    synced.calendarEventKey = review.key
    try desk.engine.take(review, in: desk.acme.id, at: at(50))
    #expect(try inBlock(desk.context) == [false])

    let tracked = try #require(try desk.engine.trackedTime(of: review, in: prague))
    #expect(tracked.workspace === desk.acme)
    #expect(!tracked.wasSent)
    try desk.engine.removeFromTrackedTime(review, at: at(60))

    #expect(try entries(desk.context).isEmpty)
    #expect(try desk.context.fetchCount(FetchDescriptor<TimeBlock>()) == 0)
    #expect(try desk.engine.trackedTime(of: review, in: prague) == nil)
    #expect(try reviewOffer(desk, at: at(60)) == "add Acme [Acme Globex Personal]")
}

/// Each entry that carries `meeting`'s key, as `kind start–end workspace` with
/// `block` when it lies in one, then each meeting slot with its key, as
/// `slot workspace start+minutes`.
private func heldLines(of meeting: CalendarEvent, in context: ModelContext) throws -> [String] {
    let kind = TimeEntryKind.meeting.rawValue
    let key: String? = meeting.key
    let slots = try context.fetch(FetchDescriptor<TimeBlock>(
        predicate: #Predicate { $0.kindRaw == kind && $0.calendarEventKey == key },
        sortBy: [SortDescriptor(\.plannedStart)],
    ))
    func minutes(_ date: Date?) -> String {
        date.map { "\(Int($0.timeIntervalSince(nine) / 60))" } ?? "…"
    }
    return try entries(carrying: meeting, in: context).map { entry in
        "\(entry.kind.rawValue) \(minutes(entry.start))–\(minutes(entry.end)) \(entry.workspace?.name ?? "-")"
            + (entry.block == nil ? "" : " block")
    } + slots.map { "slot \($0.workspace?.name ?? "-") \(minutes($0.plannedStart))+\($0.plannedMinutes)" }
}

@Test func `removing one meeting leaves another's entries, in a block or not, and its slot as they were`() throws {
    // Both counted before they start, then a block from 30 to 70, the review
    // from 20 to 40 and Planning from 60 to 80, each half in it, both added after.
    let desk = try Desk()
    let planning = meetingEvent(60, 80, title: "Planning")
    try desk.engine.count(review, for: desk.acme.id, at: at(0))
    try desk.engine.count(planning, for: desk.globex.id, at: at(0))
    try desk.engine.start(desk.acme, minutes: 40, rhythm: .none, at: at(30))
    try desk.engine.take(review, in: desk.acme.id, at: at(90))
    try desk.engine.take(planning, in: desk.globex.id, at: at(90))
    let held = try heldLines(of: planning, in: desk.context)
    #expect(held == ["meeting 60–70 Globex block", "meeting 70–80 Globex", "slot Globex 60+20"])
    #expect(try heldLines(of: review, in: desk.context) == [
        "meeting 20–30 Acme", "meeting 30–40 Acme block", "slot Acme 20+20",
    ])

    try desk.engine.removeFromTrackedTime(review, at: at(90))

    #expect(try heldLines(of: review, in: desk.context).isEmpty)
    #expect(try heldLines(of: planning, in: desk.context) == held)
    try expectMade(from: planning, count: 2, in: desk.context)
    #expect(try pieces(desk.context) == [work(30, 40), work(40, 60), meeting(60, 70), meeting(70, 80)])
    let offers = try desk.meetingOffers([review, planning], on: nine, at: at(90))
    #expect(try offerLine(#require(offers.offer(for: planning))) == "remove - [] counted for Globex added")
}

@Test func `a counted meeting that was never added loses its slot and offers Count again`() throws {
    let desk = try Desk()
    try desk.engine.count(review, for: desk.acme.id, at: at(0))
    #expect(try reviewOffer(desk, at: at(10)) == "remove - [] counted for Acme")
    let tracked = try #require(try desk.engine.trackedTime(of: review, in: prague))
    #expect(tracked.workspace === desk.acme)

    try desk.engine.removeFromTrackedTime(review, at: at(10))

    #expect(try desk.context.fetchCount(FetchDescriptor<TimeBlock>()) == 0)
    #expect(try reviewOffer(desk, at: at(10)) == "count Acme [Acme]")
}

@Test func `pieces split by hand, with and without a block, are all taken back together`() throws {
    // A block from 30 to 70, and the review from 10 to 50 taken after the block ended.
    let desk = try acmeBlock(from: 30, minutes: 40)
    let long = meetingEvent(10, 50)
    try desk.engine.take(long, in: desk.acme.id, at: at(80))
    let inside = try #require(try entries(carrying: long, in: desk.context).first { $0.block != nil })
    try EntryEditor(context: desk.context).split(inside, at: at(40), now: at(80), calendar: prague)
    #expect(try pieces(desk.context) == [meeting(10, 30), meeting(30, 40), meeting(40, 50), work(50, 70)])
    try expectMade(from: long, count: 3, in: desk.context)

    try desk.engine.removeFromTrackedTime(long, at: at(80))

    #expect(try pieces(desk.context) == [work(30, 40), work(40, 50), work(50, 70)])
    #expect(try inBlock(desk.context) == [true, true, true])
    #expect(try entries(carrying: long, in: desk.context).isEmpty)
    try expectHistoryKeepsRules(desk.context)
}

/// A worklog of Web shop's `ACM-412` on nine's day: sent as `id`, lost
/// with no answer when `isUnknown`, or failed with neither.
@discardableResult
private func push(_ issues: IssueDesk, id: String?, isUnknown: Bool = false) throws -> WorklogPush {
    let push = WorklogPush(
        day: prague.startOfDay(for: nine), projectID: issues.webShop.id, issueKey: issue412.key,
        trackerAccountID: issues.jira.id,
    )
    push.worklogID = id
    push.isOutcomeUnknown = isUnknown
    push.sentSeconds = 2400
    issues.context.insert(push)
    try issues.context.save()
    return push
}

/// A worklog as sending left it, and whether the confirmation names it as sent.
struct SentWorklogCase: Sendable, CustomTestStringConvertible {
    let id: String?
    let isUnknown: Bool
    let wasSent: Bool

    var testDescription: String {
        id.map { "sent as \($0)" } ?? (isUnknown ? "no answer" : "failed")
    }
}

@Test(arguments: [
    SentWorklogCase(id: "10001", isUnknown: false, wasSent: true),
    SentWorklogCase(id: nil, isUnknown: true, wasSent: true),
    SentWorklogCase(id: nil, isUnknown: false, wasSent: false),
])
func `a sent worklog is named, kept, and the piece that becomes work keeps its project and issue`(
    sent: SentWorklogCase,
) throws {
    let issues = try reviewTakenFromWebShop()
    let worklog = try push(issues, id: sent.id, isUnknown: sent.isUnknown)

    let tracked = try #require(try issues.engine.trackedTime(of: review, in: prague))
    #expect(tracked.wasSent == sent.wasSent)
    #expect(tracked.workspace === issues.desk.acme)
    try issues.engine.removeFromTrackedTime(review, at: at(60))

    // Nothing is taken back from the tracker, and the time still counts on the issue it was sent for.
    let pushes = try issues.context.fetch(FetchDescriptor<WorklogPush>())
    #expect(pushes.count == 1)
    #expect(pushes.first?.worklogID == sent.id)
    #expect(pushes.first?.sentSeconds == 2400)
    #expect(worklog.isOutcomeUnknown == sent.isUnknown)
    let piece = try entries(issues.context)[1]
    #expect(piece.project === issues.webShop)
    #expect(piece.issueLink?.key == issue412.key)
}

@Test func `a worklog of another day or issue is not named as sent`() throws {
    let issues = try reviewTakenFromWebShop()
    let dayBefore = prague.startOfDay(for: at(-24 * 60))
    for (day, key) in [(dayBefore, issue412.key), (prague.startOfDay(for: nine), "ACM-415")] {
        let other = WorklogPush(day: day, projectID: issues.webShop.id, issueKey: key, trackerAccountID: issues.jira.id)
        other.worklogID = "10002"
        issues.context.insert(other)
    }
    try issues.context.save()

    #expect(try issues.engine.trackedTime(of: review, in: prague)?.wasSent == false)
}

@Test func `a worklog that stays in Jira is named, also once the project is on the Tasks app`() throws {
    let issues = try reviewTakenFromWebShop()
    try push(issues, id: "10001")
    let tasks = TrackerAccount(kind: .tasksApp, baseAddress: "tasks-app://acme", displayName: "Tasks app")
    issues.context.insert(tasks)
    issues.webShop.useTracker(tasks)
    try issues.context.save()
    let day = prague.startOfDay(for: nine)
    #expect(try issues.engine.trackedTime(of: review, in: prague, writesSince: day)?.wasSent == true)

    // One that went there is taken back by itself, so it is not named.
    try #require(issues.context.fetch(FetchDescriptor<WorklogPush>()).first).trackerAccountID = tasks.id
    try issues.context.save()
    #expect(try issues.engine.trackedTime(of: review, in: prague, writesSince: day)?.wasSent == false)
    #expect(try issues.engine.trackedTime(of: review, in: prague)?.wasSent == true)
}

@Test func `removing a meeting that holds nothing changes nothing`() throws {
    let desk = try acmeBlock()
    try desk.engine.settle(at: at(50))
    let before = try pieces(desk.context)

    #expect(try desk.engine.trackedTime(of: review, in: prague) == nil)
    try desk.engine.removeFromTrackedTime(review, at: at(50))

    #expect(try pieces(desk.context) == before)
    #expect(try reviewOffer(desk, at: at(50)) == "add Acme [Acme Globex Personal]")
}
