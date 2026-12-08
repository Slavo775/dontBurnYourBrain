@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #147, the owner's decisions 4 and 5: accepting makes a row in that
// day's time review with "proposed" as its tracked time, and invents no
// entry. The proposed part can be cleared there, moves with the row's issue,
// and the confirmation sheet still lists the row before anything is sent.

extension ReviewDesk {
    /// The proposal of `key` in `log`, with `own` minutes of his own.
    func proposal(_ key: String, in log: AgentTimeLog, own: Int = 15) throws -> ProposedTime.Proposal {
        try #require(try proposed(log, own: own).proposals.first { $0.issueKey == key })
    }

    /// Accepts the proposal of each of `keys` in `log`, as Accept does.
    func accept(_ keys: String..., in log: AgentTimeLog) throws {
        for key in keys {
            try proposal(key, in: log).accept(in: context)
        }
    }

    /// The accepted records, each as `key minutes`, sorted.
    func acceptedLines() throws -> [String] {
        try context.fetch(FetchDescriptor<AcceptedProposal>()).map { "\($0.issueKey) \($0.minutes)" }.sorted()
    }
}

/// Agent time on ACM-412 that proposes 1:15, and on ACM-436 that proposes 0:30, after nine.
private func sampleAgentLog(_ desk: ReviewDesk) -> AgentTimeLog {
    agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(100), at(165)),
        workStretch(desk.webShop.id, "ACM-436", at(200), at(218), isCut: true),
    ])
}

// MARK: - Accepting

@Test func `accepting puts the total on the issue's row as proposed time, beside the tracked time`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    let stored = try entryLines(desk.context)
    let history = try DayLog(day: nine, in: desk.context, now: at(600), calendar: prague).total

    try desk.accept("ACM-412", in: sampleAgentLog(desk))

    let row = try desk.row("ACM-412")
    #expect(row.time.tracked == wholeMinutes(50))
    #expect(row.proposed == wholeMinutes(75))
    #expect(row.rounded == wholeMinutes(120))
    #expect(row.toTracker == wholeMinutes(120))
    #expect(row.difference == -wholeMinutes(5))
    #expect(row.start == at(0))
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 50/0 → 120"])
    #expect(try desk.review().tracked == wholeMinutes(50))
    #expect(try desk.review().toSend == wholeMinutes(120))
    // No entry is invented, so History and Today show only timer time.
    #expect(try entryLines(desk.context) == stored)
    #expect(try DayLog(day: nine, in: desk.context, now: at(600), calendar: prague).total == history)
    #expect(try desk.acceptedLines() == ["ACM-412 75"])
}

@Test func `a row with only accepted time names the issue in the project's tracker and starts with the agent`() throws {
    let desk = try ReviewDesk()

    try desk.accept("ACM-436", in: sampleAgentLog(desk))

    let row = try desk.row("ACM-436")
    #expect(row.time.tracked == 0)
    #expect(row.proposed == wholeMinutes(30))
    #expect(row.rounded == wholeMinutes(30))
    #expect(row.issue?.trackerKind == .jira)
    #expect(row.issue?.title == "")
    #expect(row.start == at(200))
    #expect(row.pendingAction == .add)
    #expect("\(row.worklogState)" == "toSend")
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-436 0/0 → 30"])
}

@Test func `accepting starts the row fresh: his number and his left-out choice go, his comment stays`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.row("ACM-412").keep(wholeMinutes(20), in: desk.context)
    try desk.row("ACM-412").keep(comment: "Checkout", in: desk.context)
    try desk.row("ACM-412").keep(isLeftOut: true, in: desk.context)

    try desk.accept("ACM-412", in: sampleAgentLog(desk))

    let row = try desk.row("ACM-412")
    #expect(row.ownTime == nil)
    #expect(!row.isLeftOut)
    #expect(row.comment == "Checkout")
    #expect(row.toTracker == wholeMinutes(120))
}

@Test func `accepting again adds to what was accepted`() throws {
    let desk = try ReviewDesk()
    let log = sampleAgentLog(desk)
    try desk.accept("ACM-412", in: log)

    try desk.proposal("ACM-412", in: log, own: 60).accept(in: desk.context)

    #expect(try desk.acceptedLines() == ["ACM-412 195"])
}

@Test func `accepting adds to the time a relink moved onto the issue, from the earlier start`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(100), at(165)),
        workStretch(desk.webShop.id, "ACM-415", at(60), at(75)),
    ])
    try desk.accept("ACM-412", in: log)
    try desk.row("ACM-412").relink(to: issue415, in: desk.context, at: at(600))
    #expect(try desk.acceptedLines() == ["ACM-415 75"])

    try desk.accept("ACM-415", in: log)

    #expect(try desk.acceptedLines() == ["ACM-415 105"])
    #expect(try desk.context.fetch(FetchDescriptor<AcceptedProposal>()).map(\.start) == [at(60)])
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-415 50/0 → 150"])
}

@Test func `accepted time adds up to at most a day`() throws {
    let desk = try ReviewDesk()
    let log = sampleAgentLog(desk)
    let earlier = AcceptedProposal(day: prague.startOfDay(for: nine), projectID: desk.webShop.id, issueKey: "ACM-412")
    earlier.minutes = 1400
    earlier.start = at(-500)
    desk.context.insert(earlier)
    try desk.context.save()

    try desk.accept("ACM-412", in: log)

    #expect(try desk.acceptedLines() == ["ACM-412 1440"])
    #expect(try desk.context.fetch(FetchDescriptor<AcceptedProposal>()).map(\.start) == [at(-500)])
}

@Test func `accepted time shows only while its project's rows show`() throws {
    let desk = try ReviewDesk()
    try desk.accept("ACM-412", in: sampleAgentLog(desk))

    try desk.issues.untrackWebShop()

    #expect(try desk.review().rows.isEmpty)
    #expect(try desk.acceptedLines() == ["ACM-412 75"])
}

// MARK: - Clearing

@Test func `clearing takes only the accepted part off, and a row with nothing else goes`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.accept("ACM-412", "ACM-436", in: sampleAgentLog(desk))

    try desk.row("ACM-412").clearProposed(in: desk.context)
    try desk.row("ACM-436").clearProposed(in: desk.context)

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 50/0 → 45"])
    #expect(try desk.row("ACM-412").proposed == nil)
    #expect(try desk.acceptedLines().isEmpty)

    // With nothing accepted, clearing changes nothing.
    try desk.row("ACM-412").clearProposed(in: desk.context)
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 50/0 → 45"])
}

// MARK: - Changing the row's issue

@Test func `changing the row's issue moves the accepted time with it`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.accept("ACM-412", in: sampleAgentLog(desk))

    try desk.row("ACM-412").relink(to: issue415, in: desk.context, at: at(600))

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-415 50/0 → 120"])
    #expect(try desk.row("ACM-415").proposed == wholeMinutes(75))
    #expect(try desk.acceptedLines() == ["ACM-415 75"])
}

@Test func `onto an issue with accepted time of its own, the two add up from the earlier start`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(100), at(165)),
        workStretch(desk.webShop.id, "ACM-415", at(60), at(75)),
    ])
    try desk.accept("ACM-412", "ACM-415", in: log)

    try desk.row("ACM-412").relink(to: issue415, in: desk.context, at: at(600))

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-415 50/0 → 150"])
    #expect(try desk.acceptedLines() == ["ACM-415 105"])
    #expect(try desk.context.fetch(FetchDescriptor<AcceptedProposal>()).map(\.start) == [at(60)])
}

@Test func `taking the issue off leaves the accepted time on the issue it was accepted for`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.accept("ACM-412", in: sampleAgentLog(desk))

    try desk.row("ACM-412").relink(to: nil, in: desk.context, at: at(600))

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 0/0 → 75", "Web shop - 50/0 → 45"])
}

// MARK: - The confirmation sheet

@MainActor
@Test func `the sheet lists an accepted row with its proposed time, and nothing goes out before Send`() async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.accept("ACM-412", "ACM-436", in: sampleAgentLog(desk))
    let tracker = WorklogTracker()

    let steps = try await desk.sender(tracker).prepare(desk.review())

    #expect(steps.map { "\($0.action) \($0.issueKey) \($0.seconds / 60)" } == ["add ACM-412 120", "add ACM-436 30"])
    #expect(steps.map(\.start) == [at(0), at(200)])
    #expect(steps.map(\.trackedSeconds) == [50 * 60, 0])
    #expect(tracker.calls("add", "update", "remove").isEmpty)
}

@MainActor
@Test func `sent with its proposed time and then cleared, a row goes back to its tracked time as a change`(
) async throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.accept("ACM-412", in: sampleAgentLog(desk))
    let tracker = WorklogTracker()

    try await desk.sendDay(through: tracker)
    #expect(tracker.calls("add") == ["add ACM-412 7200"])
    #expect(try desk.push("ACM-412").trackedSeconds == 50 * 60)
    #expect(try "\(desk.row("ACM-412").worklogState)" == "sent")

    try desk.row("ACM-412").clearProposed(in: desk.context)

    #expect(try desk.row("ACM-412").toTracker == wholeMinutes(45))
    #expect(try desk.row("ACM-412").pendingAction == .update)
}

@MainActor
@Test func `cleared on a sent row with only proposed time, the row keeps 0:00 and the sheet lists a removal`(
) async throws {
    let desk = try ReviewDesk()
    try desk.accept("ACM-436", in: sampleAgentLog(desk))
    let tracker = WorklogTracker()
    try await desk.sendDay(through: tracker)
    #expect(tracker.calls("add") == ["add ACM-436 1800"])

    try desk.row("ACM-436").clearProposed(in: desk.context)

    let row = try desk.row("ACM-436")
    #expect(row.proposed == nil)
    #expect(row.ownTime == 0)
    #expect(row.toTracker == 0)
    #expect(row.pendingAction == .remove)
    let steps = try await desk.sender(tracker).prepare(desk.review())
    #expect(steps.map { "\($0.action) \($0.issueKey) \($0.seconds / 60)" } == ["remove ACM-436 30"])
    #expect(tracker.calls("remove").isEmpty)
}

@Test func `cleared on a row whose worklog may have gone out, with only proposed time, the row keeps 0:00`() throws {
    let desk = try ReviewDesk()
    try desk.accept("ACM-436", in: sampleAgentLog(desk))
    try desk.sentPush("ACM-436", id: nil, minutes: 30, start: at(200), isUnknown: true)
    #expect(try desk.row("ACM-436").pendingAction == .add)

    try desk.row("ACM-436").clearProposed(in: desk.context)

    #expect(try desk.row("ACM-436").ownTime == 0)
    #expect(try desk.row("ACM-436").pendingAction == .remove)
}

@Test func `cleared on a row never sent, with only proposed time, the row goes and keeps no number`() throws {
    let desk = try ReviewDesk()
    try desk.accept("ACM-436", in: sampleAgentLog(desk))

    try desk.row("ACM-436").clearProposed(in: desk.context)

    #expect(try desk.review().rows.isEmpty)
    #expect(try desk.changeCount() == 0)
}
