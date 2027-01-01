@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #111, round 2: one row never becomes two worklogs. A sender does one
// thing at a time, a send reads each row again before its add, the row is
// kept as maybe sent before the add goes out, and only a failure that proves
// nothing was made clears that.

@MainActor
@Test(.timeLimit(.minutes(1)))
func `while a send runs, another check or send on the same sender is refused as busy`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    let sender = desk.sender(tracker)
    let steps = try await sender.prepare(desk.review())
    #expect(sender.work == nil)
    tracker.hold("add ACM-412")

    let sending = Task { @MainActor in try await sender.send(steps) { sentTime } }
    try await tracker.waitUntilHolding("add ACM-412")

    #expect(sender.work == .sending)
    await #expect(throws: WorklogSenderError.busy) { try await sender.prepare(desk.review()) }
    await #expect(throws: WorklogSenderError.busy) { try await sender.send(steps) { sentTime } }
    #expect(sender.work == .sending)
    tracker.release("add ACM-412")
    try #require(await end(of: sending), "The send never ended").get()
    #expect(sender.work == nil)
    #expect(tracker.calls("add") == ["add ACM-412 3600"])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `while a check runs, another check or a send is refused, and work ends after a failure too`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    let sender = desk.sender(tracker)
    let review = try desk.review()
    tracker.hold("look up ACM-412")

    let checking = Task { @MainActor in try await sender.prepare(review) }
    try await tracker.waitUntilHolding("look up ACM-412")

    #expect(sender.work == .checking)
    await #expect(throws: WorklogSenderError.busy) { try await sender.prepare(desk.review()) }
    await #expect(throws: WorklogSenderError.busy) { try await sender.send([]) { sentTime } }
    tracker.release("look up ACM-412")
    let steps = try #require(await end(of: checking), "The check never ended").get()
    #expect(steps.map(\.action) == [.add])
    #expect(sender.work == nil)

    tracker.fail("add ACM-412", with: IssueTrackerError.noPermission)
    try await sender.send(steps) { sentTime }
    #expect(sender.work == nil)
    #expect(try desk.pushLines() == ["ACM-412 - 60/60 noPermission"])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `two sends of the same add, the second started before the first is answered, post it once`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    let first = desk.sender(tracker)
    let second = desk.sender(tracker)
    let steps = try await first.prepare(desk.review())
    let again = try await second.prepare(desk.review())
    #expect(again.map(\.action) == [.add])
    tracker.hold("add ACM-412")

    let sending = Task { @MainActor in try await first.send(steps) { sentTime } }
    try await tracker.waitUntilHolding("add ACM-412")
    try await second.send(again) { sentTime }
    tracker.release("add ACM-412")
    try #require(await end(of: sending), "The first send never ended").get()

    #expect(tracker.calls("add") == ["add ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test func `the same steps sent again after they went out add nothing`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    let sender = desk.sender(tracker)
    let steps = try await sender.prepare(desk.review())

    try await sender.send(steps) { sentTime }
    try await sender.send(steps) { sentTime }

    #expect(tracker.calls("add") == ["add ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test(arguments: [("20009", false), (nil, true)] as [(String?, Bool)])
func `an add is skipped when its row gained a worklog, or maybe one, since the sheet`(
    worklogID: String?, isUnknown: Bool,
) async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    let steps = try await desk.sender(tracker).prepare(desk.review())
    try desk.sentPush("ACM-412", id: worklogID, minutes: 60, isUnknown: isUnknown)

    try await desk.sender(tracker).send(steps) { sentTime }

    #expect(tracker.calls("add").isEmpty)
    let push = try desk.push("ACM-412")
    #expect(push.worklogID == worklogID)
    #expect(push.isOutcomeUnknown == isUnknown)
}

@MainActor
@Test func `an add answered with something unreadable may be in the tracker, so the retry finds it`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    tracker.loseAnswer(toAdd: "ACM-412", with: IssueTrackerError.unexpectedResponse)

    try await desk.sendDay(through: tracker)
    #expect(try desk.pushLines() == ["ACM-412 ? 60/60 unexpectedResponse"])
    #expect(try stateLines(desk.review()) == ["ACM-412 failed(unexpectedResponse) add"])

    let retry = try await desk.sendDay(through: tracker)

    #expect(retry.isEmpty)
    #expect(tracker.calls == ["look up ACM-412", "add ACM-412 3600", "match ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test func `an unreadable answer to an add that never took effect is added once on the retry`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    tracker.fail("add ACM-412", with: IssueTrackerError.unexpectedResponse)
    try await desk.sendDay(through: tracker)
    #expect(try desk.pushLines() == ["ACM-412 ? 60/60 unexpectedResponse"])

    try await desk.sendDay(through: tracker)

    #expect(tracker.calls.dropFirst(2) == ["match ACM-412 3600", "look up ACM-412", "add ACM-412 3600"])
    #expect(try await tracker.kept("30001", on: "ACM-412") != nil)
    #expect(try await tracker.kept("30002", on: "ACM-412") == nil)
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test(arguments: [
    (IssueTrackerError.noPermission, "noPermission"), (IssueTrackerError.unreachable, "unreachable"),
    (IssueTrackerError.busy, "busy"), (IssueTrackerError.notFound, "unknownIssue"),
    (IssueTrackerError.signInRefused, "signInRefused"),
] as [(IssueTrackerError, String)])
func `an add refused, or that never left, clears the maybe-sent mark`(
    error: IssueTrackerError, reason: String,
) async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    tracker.fail("add ACM-412", with: error)

    try await desk.sendDay(through: tracker)

    #expect(try desk.pushLines() == ["ACM-412 - 60/60 \(reason)"])
    #expect(try stateLines(desk.review()) == ["ACM-412 failed(\(reason)) add"])
    try await desk.sendDay(through: tracker)
    #expect(tracker.calls("match").isEmpty)
    #expect(tracker.calls("add") == ["add ACM-412 3600", "add ACM-412 3600"])
}

@MainActor
@Test(.timeLimit(.minutes(1)))
func `the row is saved as maybe sent before its add goes out, and reads to send meanwhile`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    let steps = try await desk.sender(tracker).prepare(desk.review())
    tracker.hold("add ACM-412")

    let sender = desk.sender(tracker)
    let sending = Task { @MainActor in try await sender.send(steps) { sentTime } }
    try await tracker.waitUntilHolding("add ACM-412")

    // What a quit now would leave: the store as saved, read afresh.
    let stored = ModelContext(desk.issues.desk.container)
    let push = try #require(try stored.fetch(FetchDescriptor<WorklogPush>()).first)
    #expect(push.issueKey == "ACM-412")
    #expect(push.isOutcomeUnknown)
    #expect(push.worklogID == nil)
    #expect(push.failure == nil)
    #expect(push.sentSeconds == 3600)
    #expect(push.sentStart == at(0))
    let review = try TimeReview(day: nine, in: stored, now: at(600), calendar: prague, keepsTime: sampleKeepsTime)
    #expect(stateLines(review) == ["ACM-412 toSend add"])

    tracker.release("add ACM-412")
    try #require(await end(of: sending), "The send never ended").get()
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test func `after a quit cut off an add, the next send looks for it first and takes the one it finds`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: nil, minutes: 60, start: at(0), isUnknown: true)
    // The add reached the tracker before the quit.
    let draft = WorklogDraft(seconds: 3600, start: at(0), timeZone: prague.timeZone, comment: "")
    _ = try await tracker.addWorklog(draft, to: "ACM-412")

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.isEmpty)
    #expect(tracker.calls == ["add ACM-412 3600", "match ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test func `after a quit cut off an add that never arrived, the next send looks, then adds it once`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: nil, minutes: 60, start: at(0), isUnknown: true)

    try await desk.sendDay(through: tracker)

    #expect(tracker.calls == ["match ACM-412 3600", "look up ACM-412", "add ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test(arguments: [false, true])
func `a lost add never takes another row's worklog of the same issue, start and length`(isMade: Bool) async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try await desk.sendDay(through: tracker)
    // The same hour on the same issue, of another project on the same Jira.
    let other = desk.issues.mobileApp
    other.useTracker(desk.webShop.trackerAccount)
    let entry = try insert(desk.context, desk.acme, at(0), at(60), project: other)
    try entry.link(fitting: issue412)
    try desk.context.save()
    if isMade {
        tracker.loseAnswer(toAdd: "ACM-412")
    } else {
        tracker.fail("add ACM-412", with: IssueTrackerError.noAnswer)
    }
    try await desk.sendDay(through: tracker)
    try await desk.sendDay(through: tracker)

    #expect(try desk.pushLines().sorted() == ["ACM-412 30001 60/60 -", "ACM-412 30002 60/60 -"])
    #expect(try await tracker.kept("30003", on: "ACM-412") == nil)

    // The first one is still that row's, to change and to remove.
    let row = try #require(try desk.review().rows.first { $0.project.id == desk.webShop.id })
    try row.keep(isLeftOut: true, in: desk.context)
    try await desk.sendDay(through: tracker)
    #expect(tracker.calls.last == "remove ACM-412 30001")
    #expect(try desk.pushLines() == ["ACM-412 30002 60/60 -"])
}
