@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #111: sending a day. Each key is looked up before it is added, a sent
// worklog is read before it is changed or removed, one failure never stops
// the others, every result is saved as it comes, and sending twice never
// makes two worklogs.

/// `ACM-436`, a Web shop issue the sample Jira finds only by its key.
private let issue436 = SampleData.otherIssues[0]

/// The worklogs the tracker started with: what card #111's sample data says was sent.
private let alreadySent = [
    "ACM-415": [Worklog(id: "20001", seconds: 3600, comment: "Currency fix")],
    "ACM-398": [Worklog(id: "20002", seconds: 1800, comment: "")],
]

@MainActor
@Test func `sending looks each key up, adds each row once, and saves what was sent`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 80, on: issue436)
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.map(\.action) == [.add, .add])
    #expect(steps.map(\.site) == ["https://acme.example", "https://acme.example"])
    #expect(tracker.calls == ["look up ACM-412", "look up ACM-436", "add ACM-412 3600", "add ACM-436 900"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -", "ACM-436 30002 15/20 -"])
    let push = try desk.push("ACM-412")
    #expect(push.sentComment == "Checkout")
    #expect(push.sentStart == at(0))
    #expect(push.sentAt == sentTime)
    #expect(push.trackerAccountID == desk.issues.jira.id)
    #expect(try await tracker.kept("30001", on: "ACM-412") == Worklog(id: "30001", seconds: 3600, comment: "Checkout"))
    #expect(try stateLines(desk.review()) == ["ACM-412 sent -", "ACM-436 sent -"])
}

@MainActor
@Test func `sending the same day twice adds nothing the second time`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try await desk.sendDay(through: tracker)

    let again = try await desk.sendDay(through: tracker)

    #expect(again.isEmpty)
    #expect(tracker.calls("add") == ["add ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test func `a sent row whose hours change is updated, never added again`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try await desk.sendDay(through: tracker)

    try desk.row("ACM-412").keep(wholeMinutes(75), in: desk.context)
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.map(\.action) == [.update])
    #expect(steps.first?.trackerHas == nil)
    #expect(tracker.calls.dropFirst(2) == ["read ACM-412 30001", "update ACM-412 30001 4500"])
    #expect(try await tracker.kept("30001", on: "ACM-412") == Worklog(id: "30001", seconds: 4500, comment: "Checkout"))
    #expect(try desk.pushLines() == ["ACM-412 30001 75/60 -"])
    #expect(try desk.push("ACM-412").sentStart == at(0))
}

@MainActor
@Test func `a left-out row is never sent, whether or not it failed before`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try desk.entry(60, 120, on: issue415)
    try desk.entry(120, 150, on: nil)
    try desk.sentPush("ACM-415", id: nil, minutes: 0).failure = .unreachable
    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)
    try desk.row(nil).keep(wholeMinutes(30), in: desk.context)

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.isEmpty)
    #expect(tracker.calls.isEmpty)
}

@MainActor
@Test func `a key the tracker does not know is not sent, and the row says so`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: typed413)
    try desk.entry(60, 120, on: issue412)

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.map(\.issueKey) == ["ACM-412"])
    #expect(tracker.calls("add") == ["add ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -", "ACM-413 - 0/0 unknownIssue"])
    #expect(try stateLines(desk.review()) == ["ACM-412 sent -", "ACM-413 failed(unknownIssue) add"])
}

@MainActor
@Test func `a look-up that fails keeps its own reason, and the next press looks again`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    tracker.fail("look up ACM-412", with: IssueTrackerError.busy)

    #expect(try await desk.sendDay(through: tracker).isEmpty)
    #expect(try stateLines(desk.review()) == ["ACM-412 failed(busy) add"])

    try await desk.sendDay(through: tracker)
    #expect(tracker.calls == ["look up ACM-412", "look up ACM-412", "add ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
}

@MainActor
@Test func `one failure does not stop the others, and each result is in the store as it comes`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 30, on: issue398)
    try desk.entry(30, 90, on: issue412)
    try desk.entry(90, 150, on: issue415)
    tracker.fail("add ACM-412", with: IssueTrackerError.noPermission)

    try await desk.sendDay(through: tracker)

    #expect(tracker.calls("add") == ["add ACM-398 1800", "add ACM-412 3600", "add ACM-415 3600"])
    let stored = ModelContext(desk.issues.desk.container)
    let lines = try stored.fetch(FetchDescriptor<WorklogPush>(sortBy: [SortDescriptor(\.issueKey)])).map {
        "\($0.issueKey) \($0.worklogID ?? "-") \($0.failure.map { "\($0)" } ?? "-")"
    }
    #expect(lines == ["ACM-398 30001 -", "ACM-412 - noPermission", "ACM-415 30002 -"])
}

@MainActor
@Test func `with the network gone midway, what went out is sent, and a retry sends only the rest`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: alreadySent)
    try desk.entry(0, 45, on: issue398)
    try desk.entry(45, 105, on: issue412)
    try desk.entry(105, 125, on: issue436)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30)
    // The update goes through, then the connection drops before either add is answered.
    tracker.fail("add", with: IssueTrackerError.noAnswer)
    tracker.fail("add", with: IssueTrackerError.noAnswer)

    try await desk.sendDay(through: tracker)

    #expect(try desk.pushLines() == ["ACM-398 20002 45/45 -", "ACM-412 ? 60/60 noAnswer", "ACM-436 ? 15/20 noAnswer"])
    #expect(try stateLines(desk.review()) == [
        "ACM-398 sent -", "ACM-412 failed(noAnswer) add", "ACM-436 failed(noAnswer) add",
    ])

    tracker.heal()
    let before = tracker.calls.count
    let retry = try await desk.sendDay(through: tracker)

    #expect(retry.map(\.issueKey) == ["ACM-412", "ACM-436"])
    #expect(tracker.calls.dropFirst(before) == [
        "match ACM-412 3600", "look up ACM-412", "match ACM-436 900", "look up ACM-436",
        "add ACM-412 3600", "add ACM-436 900",
    ])
    #expect(try desk.pushLines() == ["ACM-398 20002 45/45 -", "ACM-412 30001 60/60 -", "ACM-436 30002 15/20 -"])
}

@MainActor
@Test func `an add whose answer was lost is found on the retry and taken as sent, never posted twice`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    tracker.loseAnswer(toAdd: "ACM-412")

    try await desk.sendDay(through: tracker)
    #expect(try desk.pushLines() == ["ACM-412 ? 60/60 noAnswer"])

    let retry = try await desk.sendDay(through: tracker)

    #expect(retry.isEmpty)
    #expect(tracker.calls == ["look up ACM-412", "add ACM-412 3600", "match ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 30001 60/60 -"])
    #expect(try stateLines(desk.review()) == ["ACM-412 sent -"])
}

@MainActor
@Test func `a lost add he changed since is found, then updated to his hours`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    tracker.loseAnswer(toAdd: "ACM-412")
    try await desk.sendDay(through: tracker)

    try desk.row("ACM-412").keep(wholeMinutes(90), in: desk.context)
    let retry = try await desk.sendDay(through: tracker)

    #expect(retry.map(\.action) == [.update])
    #expect(tracker.calls("add", "update") == ["add ACM-412 3600", "update ACM-412 30001 5400"])
    #expect(try desk.pushLines() == ["ACM-412 30001 90/60 -"])
}

@MainActor
@Test func `a failed search for a lost add keeps the row unknown, so nothing is posted`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    try desk.sentPush("ACM-412", id: nil, minutes: 60, start: at(0), isUnknown: true)
    tracker.fail("match ACM-412", with: IssueTrackerError.unreachable)

    #expect(try await desk.sendDay(through: tracker).isEmpty)

    #expect(tracker.calls == ["match ACM-412 3600"])
    #expect(try desk.pushLines() == ["ACM-412 ? 60/60 unreachable"])
    #expect(try stateLines(desk.review()) == ["ACM-412 failed(unreachable) add"])
}

@MainActor
@Test func `a cancelled add counts as unanswered, so the retry looks for it first`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 60, on: issue412)
    tracker.fail("add ACM-412", with: CancellationError())

    try await desk.sendDay(through: tracker)

    #expect(try desk.pushLines() == ["ACM-412 ? 60/60 noAnswer"])
}

@MainActor
@Test func `his values win over a worklog changed by hand in the tracker, which the sheet shows first`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: alreadySent)
    try desk.entry(0, 45, on: issue398)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30)
    _ = try await tracker.updateWorklog("20002", on: "ACM-398", seconds: 3000, comment: "Edited in Jira")

    let steps = try await desk.sender(tracker).prepare(desk.review())
    #expect(steps.map(\.action) == [.update])
    #expect(steps.first?.trackerHas == Worklog(id: "20002", seconds: 3000, comment: "Edited in Jira"))
    #expect(steps.first?.seconds == 2700)
    #expect(steps.first?.comment == "")

    try await desk.sender(tracker).send(steps) { sentTime }
    #expect(try await tracker.kept("20002", on: "ACM-398") == Worklog(id: "20002", seconds: 2700, comment: ""))
    #expect(try desk.pushLines() == ["ACM-398 20002 45/45 -"])
}

@MainActor
@Test func `a removal shows on the sheet what the tracker holds when it changed there`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: alreadySent)
    try desk.entry(0, 60, on: issue415)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60, comment: "Currency fix")
    try desk.row("ACM-415").keep(comment: "Currency fix", in: desk.context)
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)
    _ = try await tracker.updateWorklog("20001", on: "ACM-415", seconds: 4200, comment: "Currency fix")

    let steps = try await desk.sender(tracker).prepare(desk.review())

    #expect(steps.map(\.action) == [.remove])
    #expect(steps.first?.seconds == 3600)
    #expect(steps.first?.comment == "Currency fix")
    #expect(steps.first?.trackerHas?.seconds == 4200)
}

@MainActor
@Test func `removing deletes the worklog in the tracker and forgets the push`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: alreadySent)
    try desk.entry(0, 60, on: issue415)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60, comment: "Currency fix")
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)

    try await desk.sendDay(through: tracker)

    #expect(tracker.calls == ["read ACM-415 20001", "remove ACM-415 20001"])
    #expect(try await tracker.kept("20001", on: "ACM-415") == nil)
    #expect(try desk.pushLines().isEmpty)
    #expect(try stateLines(desk.review()) == ["ACM-415 leftOut -"])
}

@MainActor
@Test func `a worklog gone from the tracker turns the row back to not sent, and it is added again`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker()
    try desk.entry(0, 45, on: issue398)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30)

    let steps = try await desk.sender(tracker).prepare(desk.review())

    #expect(steps.map(\.action) == [.add])
    #expect(tracker.calls == ["read ACM-398 20002", "look up ACM-398"])
    #expect(try desk.pushLines().isEmpty)
    #expect(try stateLines(desk.review()) == ["ACM-398 toSend add"])
}

@MainActor
@Test func `a worklog gone between the sheet and Send drops the push instead of failing`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: alreadySent)
    try desk.entry(0, 45, on: issue398)
    try desk.entry(45, 105, on: issue415)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30)
    try desk.sentPush("ACM-415", id: "20001", minutes: 60)
    try desk.row("ACM-415").keep(isLeftOut: true, in: desk.context)
    let steps = try await desk.sender(tracker).prepare(desk.review())
    tracker.fail("update", with: IssueTrackerError.notFound)
    tracker.fail("remove", with: IssueTrackerError.notFound)

    try await desk.sender(tracker).send(steps) { sentTime }

    #expect(steps.map(\.action) == [.update, .remove])
    #expect(try desk.pushLines().isEmpty)
    #expect(try stateLines(desk.review()) == ["ACM-398 toSend add", "ACM-415 leftOut -"])
}

@MainActor
@Test func `a read that fails before a change keeps its reason and sends nothing for that row`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: alreadySent)
    try desk.entry(0, 45, on: issue398)
    try desk.entry(45, 105, on: issue412)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30)
    tracker.fail("read ACM-398", with: IssueTrackerError.signInRefused)

    let steps = try await desk.sendDay(through: tracker)

    #expect(steps.map(\.issueKey) == ["ACM-412"])
    #expect(tracker.calls("update").isEmpty)
    #expect(try desk.pushLines() == ["ACM-398 20002 30/30 signInRefused", "ACM-412 30001 60/60 -"])
    #expect(try stateLines(desk.review()) == ["ACM-398 failed(signInRefused) update", "ACM-412 sent -"])
}

@MainActor
@Test func `a failed update keeps what was sent before, and the next press sends it again`() async throws {
    let desk = try ReviewDesk()
    let tracker = WorklogTracker(worklogs: alreadySent)
    try desk.entry(0, 45, on: issue398)
    try desk.sentPush("ACM-398", id: "20002", minutes: 30)
    tracker.fail("update", with: IssueTrackerError.busy)

    try await desk.sendDay(through: tracker)
    #expect(try desk.pushLines() == ["ACM-398 20002 30/30 busy"])

    try await desk.sendDay(through: tracker)
    #expect(try desk.pushLines() == ["ACM-398 20002 45/45 -"])
    #expect(tracker.calls("update") == ["update ACM-398 20002 2700", "update ACM-398 20002 2700"])
}
