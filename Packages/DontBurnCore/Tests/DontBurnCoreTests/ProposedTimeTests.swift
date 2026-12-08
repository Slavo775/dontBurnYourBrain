@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #147: what Proposed offers. Agent time summed over every session, his
// own time on top, the total rounded by the workspace's step, a block's time
// beside it and never subtracted, and only for projects whose tracker keeps
// time. The desk is card #110's: Web shop on Acme's Jira, Mobile app and Data
// platform with no tracker, Reading not tracked, Side project on Trello.

extension ReviewDesk {
    /// The proposals of `log` read at `now`, nine's day plus ten hours unless
    /// said, with `own` minutes of his own, in Prague.
    func proposed(_ log: AgentTimeLog, own: Int = 15, now: Date = at(600)) throws -> ProposedTime {
        try ProposedTime(
            log: log, ownMinutes: own, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime,
        )
    }

    /// Whether the window offers the proposals of `log` at `now`, nine's day plus ten hours unless said, in Prague.
    func isOffered(_ log: AgentTimeLog, now: Date = at(600)) throws -> Bool {
        try ProposedTime.isOffered(log: log, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
    }
}

/// Each proposal as `day project key agent+own=total`, in minutes, with the
/// day of the month in Prague, ` block n` when a block tracked time on it,
/// and ` cut` when a stretch was cut.
func proposalLines(_ proposed: ProposedTime) -> [String] {
    proposed.proposals.map { proposal in
        let minutes = { (time: TimeInterval) in Int(time / 60) }
        let numbers = "\(minutes(proposal.agentTime))+\(minutes(proposal.ownTime))=\(minutes(proposal.total))"
        let block = proposal.blockTime > 0 ? " block \(minutes(proposal.blockTime))" : ""
        let day = prague.component(.day, from: proposal.day)
        return "\(day) \(proposal.project.name) \(proposal.issueKey) \(numbers)\(block)\(proposal.isCut ? " cut" : "")"
    }
}

// MARK: - The numbers

@Test func `agent time adds every session's stretches, his time goes on top, and the total rounds by step`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(0), at(45), session: "session-a"),
        workStretch(desk.webShop.id, "ACM-412", at(10), at(30), session: "session-b"),
    ])

    let proposal = try #require(try desk.proposed(log).proposals.first)

    #expect(try proposalLines(desk.proposed(log)) == ["15 Web shop ACM-412 65+15=75"])
    #expect(proposal.start == at(0))
    #expect(proposal.day == prague.startOfDay(for: nine))
    #expect(proposal.workspaceName == "Acme")
}

@Test func `a block's time on the issue shows beside the proposal and is never subtracted`() throws {
    let desk = try ReviewDesk()
    try desk.entry(60, 110, on: issue412)
    try desk.entry(110, 240, on: issue415)
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(0), at(65)),
        workStretch(desk.webShop.id, "ACM-415", at(300), at(320)),
    ])

    #expect(try proposalLines(desk.proposed(log)) == [
        "15 Web shop ACM-412 65+15=75 block 50", "15 Web shop ACM-415 20+15=30 block 130",
    ])
    // The block's own row in the time review stays as it was.
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 50/0 → 45", "Web shop ACM-415 130/0 → 135"])
}

@Test(arguments: [(30, 90), (5, 80), (1, 80), (0, 80), (60, 60)])
func `the total rounds by the workspace's own step`(step: Int, total: Int) throws {
    let desk = try ReviewDesk()
    desk.acme.roundingStepMinutes = step
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", at(0), at(65))])

    #expect(try desk.proposed(log).proposals.map(\.total) == [wholeMinutes(total)])
}

@Test func `only whole minutes of agent time count`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", at(0), at(20).addingTimeInterval(59))])

    #expect(try proposalLines(desk.proposed(log)) == ["15 Web shop ACM-412 20+15=30"])
}

@Test(arguments: [
    (0, "15 Web shop ACM-412 20+0=15"), (40, "15 Web shop ACM-412 20+40=60"),
    (120, "15 Web shop ACM-412 20+120=135"),
])
func `his own time is the one value he set, for every issue`(own: Int, line: String) throws {
    let desk = try ReviewDesk()
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", at(0), at(20))])

    #expect(try proposalLines(desk.proposed(log, own: own)) == [line])
}

@Test func `a total that rounds to 0:00 is not proposed`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", at(0), at(7))])

    #expect(try desk.proposed(log, own: 0).days.isEmpty)
    #expect(try proposalLines(desk.proposed(log, own: 1)) == ["15 Web shop ACM-412 7+1=15"])
}

@Test func `a stretch with no length still offers his own time`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", at(30), at(30), isCut: true)])

    #expect(try proposalLines(desk.proposed(log)) == ["15 Web shop ACM-412 0+15=15 cut"])
}

@Test func `the total is at most 24 hours, however many sessions worked that day`() throws {
    let desk = try ReviewDesk()
    let day = prague.startOfDay(for: nine)
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", day, day.addingTimeInterval(20 * 3600), session: "session-a"),
        workStretch(desk.webShop.id, "ACM-412", day, day.addingTimeInterval(20 * 3600), session: "session-b"),
    ])

    let proposal = try #require(try desk.proposed(log, now: day.addingTimeInterval(23 * 3600)).proposals.first)
    #expect(proposal.agentTime == wholeMinutes(2400))
    #expect(proposal.total == TimeReview.maximumTime)
}

// MARK: - Days

@Test func `a stretch across midnight counts on both days, each with his own time`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", local(1, 14, 23, 30), local(1, 15, 0, 45))])

    let proposed = try desk.proposed(log)

    #expect(proposalLines(proposed) == ["15 Web shop ACM-412 45+15=60", "14 Web shop ACM-412 30+15=45"])
    #expect(proposed.proposals.map(\.start) == [local(1, 15), local(1, 14, 23, 30)])
}

@Test func `the proposals cover today and the thirteen days before, newest first`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-415", local(1, 1, 10), local(1, 1, 11)),
        workStretch(desk.webShop.id, "ACM-412", local(1, 2, 10), local(1, 2, 11)),
        workStretch(desk.webShop.id, "ACM-398", local(1, 15, 10), local(1, 15, 11)),
    ])

    let proposed = try desk.proposed(log, now: local(1, 15, 20))

    #expect(proposalLines(proposed) == ["15 Web shop ACM-398 60+15=75", "2 Web shop ACM-412 60+15=75"])
    #expect(proposed.days.map(\.day) == [local(1, 15), local(1, 2)])
}

@Test func `a day lists workspaces and projects in their order, then keys as Finder sorts them`() throws {
    let desk = try ReviewDesk()
    desk.dataPlatform.trackerAccount = desk.issues.jira
    let log = agentLog([
        workStretch(desk.dataPlatform.id, "GLX-88", at(0), at(30)),
        workStretch(desk.webShop.id, "ACM-10", at(0), at(30)),
        workStretch(desk.webShop.id, "ACM-9", at(0), at(30)),
    ])

    let proposed = try desk.proposed(log)

    #expect(proposed.days.first?.projects.map(\.project.name) == ["Web shop", "Data platform"])
    #expect(proposed.proposals.map(\.issueKey) == ["ACM-9", "ACM-10", "GLX-88"])
}

@Test func `the issue's title is the one of the latest stretch that had one`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(0), at(10), title: "Old title"),
        workStretch(desk.webShop.id, "ACM-412", at(60), at(70), title: "New title"),
        workStretch(desk.webShop.id, "ACM-412", at(80), at(90)),
    ])

    #expect(try desk.proposed(log).proposals.map(\.issueTitle) == ["New title"])
}

// MARK: - Cut

@Test func `a proposal reads as cut when one of its stretches was cut, or went half an hour with no event`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(0), at(20), isCut: true),
        workStretch(desk.webShop.id, "ACM-412", at(30), at(40)),
        workStretch(desk.webShop.id, "ACM-415", at(0), at(20), isOpen: true),
        workStretch(desk.webShop.id, "ACM-398", at(0), at(21), isOpen: true),
    ])

    // Read 30 minutes after ACM-415's last event, and 29 after ACM-398's.
    #expect(try proposalLines(desk.proposed(log, now: at(50))) == [
        "15 Web shop ACM-398 21+15=30", "15 Web shop ACM-412 30+15=45 cut", "15 Web shop ACM-415 20+15=30 cut",
    ])
}

// MARK: - What is not proposed

@Test func `only a tracked project whose tracker keeps time is proposed`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(0), at(30)),
        workStretch(desk.issues.mobileApp.id, "ACM-413", at(0), at(30)),
        workStretch(desk.issues.reading.id, "READ-1", at(0), at(30)),
        workStretch(desk.sideProject.id, "#31", at(0), at(30)),
        workStretch(desk.dataPlatform.id, "GLX-88", at(0), at(30)),
        workStretch(UUID(), "ACM-415", at(0), at(30)),
    ])

    #expect(try proposalLines(desk.proposed(log)) == ["15 Web shop ACM-412 30+15=45"])
}

@Test func `a project that stopped being tracked is no longer proposed`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", at(0), at(30))])
    try desk.issues.untrackWebShop()

    #expect(try desk.proposed(log).days.isEmpty)
}

@Test func `a proposal he accepted or dismissed does not come back, the same issue on another day does`() throws {
    let desk = try ReviewDesk()
    let today = prague.startOfDay(for: nine)
    let closed = ProposalID(day: today, projectID: desk.webShop.id, issueKey: "ACM-412")
    let log = agentLog([
        workStretch(desk.webShop.id, "ACM-412", at(0), at(30)),
        workStretch(desk.webShop.id, "ACM-412", at(-1440), at(-1410)),
    ], closed: [closed])

    #expect(try proposalLines(desk.proposed(log)) == ["14 Web shop ACM-412 30+15=45"])
}

// MARK: - When Proposed shows

@Test func `the window proposes only with agent time from the hook and a tracker that keeps time`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([workStretch(desk.webShop.id, "ACM-412", at(0), at(30))])

    #expect(try desk.isOffered(log))
    // Without the hook no stretch comes.
    #expect(try !desk.isOffered(AgentTimeLog()))
    #expect(try !ProposedTime.isOffered(log: log, in: desk.context, now: at(600), calendar: prague) { _ in false })
}

@Test func `agent time that only grew old is not offered, time still inside the fourteen days is`() throws {
    let desk = try ReviewDesk()
    // At this time the oldest day proposed is 2 January.
    let now = local(1, 15, 20)
    let offered = { (start: Date, end: Date) in
        try desk.isOffered(agentLog([workStretch(desk.webShop.id, "ACM-412", start, end)]), now: now)
    }

    #expect(try !offered(local(12, 31, 10, year: 2025), local(1, 1, 18)))
    // Ending at the oldest day's midnight leaves no time inside.
    #expect(try !offered(local(1, 1, 23), local(1, 2)))
    #expect(try offered(local(1, 1, 23), local(1, 2, 0, 1)))
    // A stretch with no length on the oldest day still offers his own time.
    #expect(try offered(local(1, 2), local(1, 2)))
}

@Test func `agent time only in projects whose tracker keeps no time is not offered`() throws {
    let desk = try ReviewDesk()
    let log = agentLog([
        workStretch(desk.issues.mobileApp.id, "ACM-413", at(0), at(30)),
        workStretch(desk.sideProject.id, "#31", at(0), at(30)),
        workStretch(desk.issues.reading.id, "READ-1", at(0), at(30)),
        workStretch(desk.dataPlatform.id, "GLX-88", at(0), at(30)),
        workStretch(UUID(), "ACM-415", at(0), at(30)),
    ])

    #expect(try desk.proposed(log).days.isEmpty)
    #expect(try !desk.isOffered(log))
    // Web shop's tracker keeps time, so the time review is offered all the same.
    #expect(try TimeReview.isOffered(in: desk.context, keepsTime: sampleKeepsTime))
}

@Test(arguments: [(nil, 15), (0, 0), (5, 5), (120, 120), (121, 15), (-5, 15), (Int.max, 15)] as [(Int?, Int)])
func `his own time read back is 15 minutes unless it lies within 0 to 120`(remembered: Int?, minutes: Int) {
    #expect(ProposedTime.ownMinutes(remembered: remembered) == minutes)
    #expect(ProposedTime.defaultOwnMinutes == 15)
}

extension ProposedTime.Proposal {
    /// The name of the proposal's workspace.
    var workspaceName: String? {
        project.workspace?.name
    }
}
