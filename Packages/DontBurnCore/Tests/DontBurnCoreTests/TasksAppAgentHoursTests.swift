@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #274: on tasks of the Tasks app, the owner's hours and those of his
// agents are two entries. Jira knows one worklog per person, so there the
// two stay one sum.

/// The stored pushes, each as `key whose worklogID minutes failure`, his first.
private func pushLines(_ desk: TasksAppDesk) throws -> [String] {
    try desk.context.fetch(FetchDescriptor<WorklogPush>()).map { push in
        let id = push.isOutcomeUnknown ? "?" : push.worklogID ?? "-"
        let whose = push.isAgents ? "agents" : "owner"
        return "\(push.issueKey) \(whose) \(id) \(push.sentSeconds / 60) \(push.failure.map { "\($0)" } ?? "-")"
    }
    .sorted { !$0.contains("agents") && $1.contains("agents") }
}

@MainActor
@Test func `tracked and accepted time on a task are one row here and two entries there`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(30, 77, note: "Skipped empty rows")
    try desk.accept(75, from: 10)

    let row = try desk.row("T-5")
    let steps = try await desk.sendDay()

    #expect(try desk.review().rows.count == 1)
    #expect(row.toTracker == wholeMinutes(122))
    #expect(row.pendingAction == .add)
    #expect(row.pendingSteps.map(\.seconds) == [47 * 60, 75 * 60])
    #expect(steps.map(\.isAgents) == [false, true])
    #expect(Set(steps.map(\.id)).count == 2)
    #expect(desk.app.hours("T-5") == [
        "h1 2026-01-15 10:30 47 owner Skipped empty rows", "h2 2026-01-15 10:10 75 agent",
    ])
    #expect(try pushLines(desk) == ["T-5 owner h1@2026-01-15 47 -", "T-5 agents h2@2026-01-15@agent 75 -"])
    #expect(try desk.row("T-5").worklogState == .sent)
}

@MainActor
@Test func `a number he types changes his part, and theirs stays`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 45)
    try desk.accept(75)
    try await desk.sendDay()

    try desk.row("T-5").keep(wholeMinutes(100), in: desk.context)
    #expect(try desk.row("T-5").worklogState == .changed(trackerSeconds: 120 * 60))
    let steps = try await desk.sendDay()

    #expect(steps.map(\.action) == [.update])
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 25 owner", "h2 2026-01-15 10:00 75 agent"])
}

@MainActor
@Test func `a number smaller than their part leaves him nothing, and theirs is the number`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 45)
    try desk.accept(75)
    try await desk.sendDay()

    try desk.row("T-5").keep(wholeMinutes(50), in: desk.context)
    let steps = try await desk.sendDay()

    #expect(steps.map(\.action) == [.remove, .update])
    #expect(desk.app.hours("T-5") == ["h2 2026-01-15 10:00 50 agent"])
    #expect(try pushLines(desk) == ["T-5 agents h2@2026-01-15@agent 50 -"])

    // Back above their part, his comes back.
    try desk.row("T-5").keep(wholeMinutes(90), in: desk.context)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h2 2026-01-15 10:00 75 agent", "h3 2026-01-15 10:00 15 owner"])
}

@MainActor
@Test func `clearing the accepted time takes away theirs alone, and leaving the row out takes both`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 45)
    try desk.accept(75)
    try await desk.sendDay()

    try desk.row("T-5").clearProposed(in: desk.context)
    #expect(try desk.row("T-5").pendingAction == .update)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:00 45 owner"])

    try desk.accept(30)
    try await desk.sendDay()
    try desk.row("T-5").keep(isLeftOut: true, in: desk.context)
    #expect(try desk.row("T-5").worklogState == .toRemove)
    let steps = try await desk.sendDay()
    #expect(steps.map(\.action) == [.remove, .remove])
    #expect(desk.app.hours("T-5").isEmpty)
    #expect(try pushLines(desk).isEmpty)
}

@MainActor
@Test(arguments: [
    // What he typed, his minutes then, and what is there once theirs is cleared.
    (100, 25, ["h1 2026-01-15 10:00 25 owner"]), (150, 75, ["h1 2026-01-15 10:00 75 owner"]), (50, 0, []),
])
func `none of the cleared time becomes his, when he typed a number over both`(
    typed: Int, his: Int, there: [String],
) async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 45)
    try desk.accept(75)
    try desk.row("T-5").keep(wholeMinutes(typed), in: desk.context)
    try await desk.sendDay()

    try desk.row("T-5").clearProposed(in: desk.context)
    let steps = try await desk.sendDay()

    #expect(steps.map(\.action) == [.remove])
    #expect(desk.app.hours("T-5") == there)
    #expect(try desk.row("T-5").toTracker == wholeMinutes(his))
}

@MainActor
@Test func `a number typed over accepted time alone goes with it`() async throws {
    let desk = try TasksAppDesk()
    try desk.accept(60)
    try desk.row("T-5").keep(wholeMinutes(75), in: desk.context)
    try desk.row("T-5").clearProposed(in: desk.context)
    #expect(try desk.review().rows.isEmpty)

    // So what he does on the task later that day is not 1:15.
    try desk.entry(200, 230)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 13:20 30 owner"])
}

@MainActor
@Test func `time accepted for one folder's task never goes to the other folder's task of that number`() throws {
    let desk = try TasksAppDesk()
    let log = agentLog([workStretch(desk.project.id, "T-5", at(0), at(30))])
    let proposed = try ProposedTime(log: log, ownMinutes: 15, in: desk.context, now: at(600), calendar: prague) {
        $0.kind.capabilities.contains(.keepTime)
    }
    let proposal = try #require(proposed.proposals.first { $0.issueKey == "T-5" })
    try proposal.accept(in: desk.context)
    let accepted = try desk.context.fetch(FetchDescriptor<AcceptedProposal>())
    #expect(accepted.map(\.trackerAccountID) == [desk.account.id])

    // Connected again, to another folder of tasks.
    let other = TrackerAccount(kind: .tasksApp, baseAddress: "tasks-app://9c41e0b7d2a6358f", displayName: "Tasks app")
    desk.context.insert(other)
    desk.project.useTracker(other)
    try desk.context.save()
    #expect(try desk.row("T-5").worklogState == .otherAccount)
    #expect(try desk.row("T-5").pendingAction == nil)

    // What he accepts from now on is that task's, and goes alone.
    try proposal.accept(in: desk.context)
    #expect(try desk.row("T-5").proposed == wholeMinutes(45))
    #expect(try desk.row("T-5").pendingAction == .add)
    #expect(try desk.context.fetchCount(FetchDescriptor<AcceptedProposal>()) == 2)

    // Cleared, the first one shows again, to clear or to move to a task there.
    try desk.row("T-5").clearProposed(in: desk.context)
    #expect(try desk.row("T-5").worklogState == .otherAccount)
    try desk.row("T-5").relink(to: TasksAppDesk.footer, in: desk.context, at: at(600))
    #expect(try desk.row("T-1").pendingAction == .add)
}

@MainActor
@Test func `accepted time alone is one entry of the agents, and the comment goes with it`() async throws {
    let desk = try TasksAppDesk()
    try desk.accept(75, from: 10)
    try desk.row("T-5").keep(comment: "Import reads the dates", in: desk.context)

    try await desk.sendDay()
    #expect(desk.app.hours("T-5") == ["h1 2026-01-15 10:10 75 agent Import reads the dates"])

    // Once he worked on it too, the comment is his.
    try desk.entry(200, 230)
    let steps = try await desk.sendDay()
    #expect(steps.map(\.action) == [.add, .update])
    #expect(desk.app.hours("T-5") == [
        "h1 2026-01-15 10:10 75 agent", "h2 2026-01-15 13:20 30 owner Import reads the dates",
    ])
}

@MainActor
@Test func `cleared time that was sent alone is taken away by the next send`() async throws {
    let desk = try TasksAppDesk()
    try desk.accept(75)
    try await desk.sendDay()

    try desk.row("T-5").clearProposed(in: desk.context)
    let steps = try await desk.sendDay()

    #expect(steps.map(\.action) == [.remove])
    #expect(desk.app.hours("T-5").isEmpty)
}

@MainActor
@Test func `once its time is gone, each part goes with what was sent of it until he changes it`() async throws {
    let desk = try TasksAppDesk()
    let entry = try desk.entry(0, 45)
    let accepted = try desk.accept(75)
    try await desk.sendDay()
    desk.context.delete(entry)
    desk.context.delete(accepted)
    try desk.context.save()

    #expect(try desk.row("T-5").toTracker == wholeMinutes(120))
    #expect(try desk.row("T-5").worklogState == .sent)

    try desk.row("T-5").keep(0, in: desk.context)
    try await desk.sendDay()
    #expect(desk.app.hours("T-5").isEmpty)
}

@MainActor
@Test(arguments: [false, true])
func `a lost answer to either of the two is found again, though both look the same`(losesAgents: Bool) async throws {
    let desk = try TasksAppDesk()
    // The same start and the same minutes.
    try desk.entry(0, 45)
    try desk.accept(45)
    let steps = try await desk.sender().prepare(desk.review())
    let (first, second) = losesAgents ? (steps[0], steps[1]) : (steps[1], steps[0])
    try await desk.sender().send([first]) { sentTime }
    desk.app.loseAnswer(to: "logTime")
    try await desk.sender().send([second]) { sentTime }

    #expect(try desk.row("T-5").worklogState == .failed(.noAnswer))
    let rest = try await desk.sendDay()

    #expect(rest.isEmpty)
    #expect(desk.app.hours("T-5").count == 2)
    #expect(try desk.row("T-5").worklogState == .sent)
    let kept = try desk.context.fetch(FetchDescriptor<WorklogPush>())
    // His was written first in the one case, and theirs in the other.
    let (his, theirs) = losesAgents ? ("h1", "h2") : ("h2", "h1")
    #expect(Set(kept.map(\.worklogID)) == ["\(his)@2026-01-15", "\(theirs)@2026-01-15@agent"])
}

@MainActor
@Test func `an entry of the agents that was changed there shows on its own step`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 45)
    try desk.accept(75)
    try await desk.sendDay()
    desk.app.change { $0.tasks[4].time[1].minutes = 10 }
    try desk.accept(5, on: "T-1")
    try desk.row("T-5").keep(isLeftOut: true, in: desk.context)

    let steps = try await desk.sender().prepare(desk.review()).filter { $0.issueKey == "T-5" }

    #expect(steps.map { $0.trackerHas?.seconds } == [nil, 600])
}

@MainActor
@Test func `for Jira tracked and accepted time stay one worklog with the sum`() async throws {
    let desk = try TasksAppDesk()
    try desk.desk.entry(0, 45, on: issue412)
    let accepted = AcceptedProposal(
        day: prague.startOfDay(for: nine), projectID: desk.desk.webShop.id, issueKey: "ACM-412",
    )
    accepted.minutes = 75
    accepted.start = nine
    desk.context.insert(accepted)
    try desk.context.save()
    let jira = WorklogTracker()

    let steps = try await desk.sender(jira: jira).prepare(desk.review())
    try await desk.sender(jira: jira).send(steps) { sentTime }

    #expect(steps.map(\.isAgents) == [false])
    #expect(jira.calls("add") == ["add ACM-412 7200"])
    #expect(try desk.row("ACM-412").worklogState == .sent)
}

@MainActor
@Test func `a row of which one part failed says why, and the next send does only that part`() async throws {
    let desk = try TasksAppDesk()
    try desk.entry(0, 45)
    try desk.accept(75)
    let steps = try await desk.sender().prepare(desk.review())
    try await desk.sender().send([steps[0]]) { sentTime }
    desk.app.fail("logTime", with: IssueTrackerError.busy)
    try await desk.sender().send([steps[1]]) { sentTime }

    #expect(try desk.row("T-5").worklogState == .failed(.busy))
    let rest = try await desk.sendDay()

    #expect(rest.map(\.isAgents) == [true])
    #expect(try desk.row("T-5").worklogState == .sent)
}

@MainActor
@Test func `a row with any part in the tracker keeps its issue`() async throws {
    let desk = try TasksAppDesk()
    try desk.accept(75)
    try await desk.sendDay()

    #expect(throws: TimeReviewError.inTracker) {
        try desk.row("T-5").relink(to: TasksAppDesk.footer, in: desk.context, at: at(600))
    }
}

// MARK: - A task's number in a summary or a branch

@Test func `a task's number in a branch or a summary leads the time to that task`() throws {
    let desk = try TasksAppDesk()
    let keepsTime: (TrackerAccount) -> Bool = { $0.kind.capabilities.contains(.keepTime) }
    let isKey = { (summary: String?, branch: String?, project: Project) in
        TicketNumber.found(summary: summary, branch: branch)?.isTrackerKey(of: project, keepsTime: keepsTime)
    }

    #expect(isKey(nil, "feat/T-42-footer", desk.project) == true)
    #expect(isKey("Finish t-5 today", nil, desk.project) == true)
    // A ticket of another tracker is no task's number, and Jira's rule stays the scope.
    #expect(isKey(nil, "feat/ACM-412-footer", desk.project) == false)
    #expect(isKey(nil, "feat/T-42-footer", desk.desk.webShop) == false)
    #expect(isKey(nil, "feat/ACM-412-footer", desk.desk.webShop) == true)
}
