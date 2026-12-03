@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #109 in the engine: a block started on an issue, the entries that copy
// it, and a change of the issue in the middle of a block, as the owner's rule
// says. Web shop's block runs 60 minutes from nine unless a test says otherwise.

// MARK: - Starting on an issue

@Test func `a block started with an issue names it, and so does its first entry, each with its own link`() throws {
    let desk = try IssueDesk()

    try desk.startWebShop(on: issue412)

    let block = try desk.block()
    let entry = try #require(try entries(desk.context).first)
    #expect(block.issueLink?.issue == issue412)
    #expect(block.issueLink?.trackerAccount === desk.jira)
    #expect(entry.issueLink?.issue == issue412)
    #expect(entry.issueLink?.trackerAccount === desk.jira)
    #expect(entry.issueLink !== block.issueLink)
    #expect(try linkCount(desk.context) == 2)
}

@Test func `a key typed by hand for a project on a tracker is linked as that tracker's, without asking it`() throws {
    let desk = try IssueDesk()

    try desk.startWebShop(on: typed413)

    let link = try #require(try desk.block().issueLink)
    #expect(link.issue == DontBurnCore.Issue(trackerKind: .jira, key: "ACM-413", title: ""))
    #expect(link.trackerAccount === desk.jira)
}

@Test func `an issue of another tracker kind is refused at the start, and the running block goes on`() throws {
    let desk = try IssueDesk()
    try desk.engine.start(desk.desk.acme, minutes: 60, project: desk.mobileApp, issue: typed413, at: nine)
    let before = try entryLines(desk.context)

    #expect(throws: IssueLinkError.trackerKindMismatch) {
        try desk.engine.start(desk.desk.acme, minutes: 60, project: desk.webShop, issue: card31, at: at(10))
    }

    #expect(try entryLines(desk.context) == before)
    #expect(try desk.block().project === desk.mobileApp)
    #expect(try blocks(desk.context).count == 1)
}

@Test func `a start with an issue for a project whose time is not tracked throws the project's error first`() throws {
    let desk = try IssueDesk()

    #expect(throws: ProjectAssignmentError.notTimeTracked) {
        try desk.engine.start(desk.desk.personal, minutes: 30, project: desk.reading, issue: typed413, at: nine)
    }

    #expect(try blocks(desk.context).isEmpty)
    #expect(try linkCount(desk.context) == 0)
}

// MARK: - Entries that copy the issue

@Test func `resume, a break and its end, by hand or on time, each copy the block's issue into their own link`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)

    try desk.engine.pause(at: at(10))
    try desk.engine.resume(at: at(15))
    try desk.engine.startBreak(minutes: 5, at: at(20))
    try desk.engine.endBreak(at: at(24))
    try desk.engine.startBreak(minutes: 5, at: at(30))
    try desk.engine.settle(at: at(36))

    #expect(try entryLines(desk.context) == [
        "work 0–10 ACM-412", "work 15–20 ACM-412", "break 20–24 ACM-412", "work 24–30 ACM-412",
        "break 30–35 ACM-412", "work 35–… ACM-412",
    ])
    let links = try entries(desk.context).compactMap(\.issueLink)
    #expect(Set(links.map(ObjectIdentifier.init)).count == 6)
    #expect(try linkCount(desk.context) == 7)
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a block with no issue gives its entries none`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: nil)

    try desk.engine.startBreak(minutes: 5, at: at(10))
    try desk.engine.endBreak(at: at(14))

    #expect(try entryLines(desk.context) == ["work 0–10 -", "break 10–14 -", "work 14–… -"])
    #expect(try linkCount(desk.context) == 0)
}

@Test func `the parts of time away keep the issue of the entry they replace, not the block's later one`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    let away = try askedAway(desk.desk, since: 20, returnedAt: 40, by: .idle)
    // While the question waits, the issue changes, which ends the entry the time away is in.
    try desk.engine.changeIssue(to: issue415, at: at(41))

    try desk.engine.settle(away, as: .meeting, at: at(42))

    #expect(try entryLines(desk.context) == [
        "work 0–20 ACM-412", "meeting 20–40 ACM-412", "work 40–41 ACM-412", "work 41–… ACM-415",
    ])
    try expectHistoryKeepsRules(desk.context)
}

// MARK: - A change while working

@Test(arguments: [1.0, 30.0])
func `while working, a change after a minute or more ends the entry and starts one with the new issue then`(
    minutes: Double,
) throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)

    try desk.engine.changeIssue(to: issue415, at: at(minutes))

    let change = String(format: "%g", minutes)
    #expect(try entryLines(desk.context) == ["work 0–\(change) ACM-412", "work \(change)–… ACM-415"])
    #expect(try desk.block().issueLink?.issue == issue415)
    try expectHistoryKeepsRules(desk.context)
}

@Test(arguments: [0.0, 0.5, 59.0 / 60])
func `while working, a change within a minute of the entry's start relabels it in place`(minutes: Double) throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)

    try desk.engine.changeIssue(to: issue415, at: at(minutes))

    #expect(try entryLines(desk.context) == ["work 0–… ACM-415"])
    #expect(try entries(desk.context).first?.issueLink?.issue == issue415)
    #expect(try desk.block().issueLink?.issue == issue415)
    #expect(try linkCount(desk.context) == 2)
}

@Test func `the minute counts from the running entry's own start, not the block's`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    try desk.engine.pause(at: at(10))
    try desk.engine.resume(at: at(20))

    try desk.engine.changeIssue(to: issue415, at: at(20.5))
    try desk.engine.changeIssue(to: issue398, at: at(22))

    #expect(try entryLines(desk.context) == ["work 0–10 ACM-412", "work 20–22 ACM-415", "work 22–… ACM-398"])
}

@Test(arguments: [(5.0, ["work 0–5 ACM-412", "work 5–… -"]), (0.5, ["work 0–… -"])])
func `taking the issue off follows the same rule, and leaves no link behind`(
    minutes: Double, expected: [String],
) throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)

    try desk.engine.changeIssue(to: nil, at: at(minutes))

    #expect(try entryLines(desk.context) == expected)
    #expect(try desk.block().issueLink == nil)
    #expect(try linkCount(desk.context) == expected.count { !$0.hasSuffix(" -") })
}

@Test func `the same key changes nothing, even with another title`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    let renamed = DontBurnCore.Issue(trackerKind: .jira, key: "ACM-412", title: "Another title")

    try desk.engine.changeIssue(to: renamed, at: at(5))

    #expect(try entryLines(desk.context) == ["work 0–… ACM-412"])
    #expect(try desk.block().issueLink?.issue == issue412)
}

@Test func `an issue of another tracker kind is refused with nothing changed`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)

    #expect(throws: IssueLinkError.trackerKindMismatch) {
        try desk.engine.changeIssue(to: card31, at: at(5))
    }

    #expect(try entryLines(desk.context) == ["work 0–… ACM-412"])
    #expect(try desk.block().issueLink?.issue == issue412)
}

// MARK: - A change while paused or on a break

@Test func `while paused, only the block changes, and the next work entry takes the new issue`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    try desk.engine.pause(at: at(10))

    try desk.engine.changeIssue(to: issue415, at: at(12))

    #expect(try entryLines(desk.context) == ["work 0–10 ACM-412"])
    #expect(try desk.block().issueLink?.issue == issue415)
    try desk.engine.resume(at: at(15))
    #expect(try entryLines(desk.context) == ["work 0–10 ACM-412", "work 15–… ACM-415"])
}

@Test func `on a break only the block changes, the break keeps its issue, and the work after takes the new`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    try desk.engine.startBreak(minutes: 5, at: at(10))

    try desk.engine.changeIssue(to: nil, at: at(11))
    try desk.engine.changeIssue(to: issue415, at: at(12))

    #expect(try entryLines(desk.context) == ["work 0–10 ACM-412", "break 10–… ACM-412"])
    try desk.engine.endBreak(at: at(14))
    #expect(try entryLines(desk.context) == ["work 0–10 ACM-412", "break 10–14 ACM-412", "work 14–… ACM-415"])
}

@Test func `a break takes the issue the block has when it begins`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    try desk.engine.changeIssue(to: issue415, at: at(10))

    try desk.engine.startBreak(minutes: 5, at: at(20))

    #expect(try entryLines(desk.context) == ["work 0–10 ACM-412", "work 10–20 ACM-415", "break 20–… ACM-415"])
}

// MARK: - Refusals and the clock

@Test func `a change is refused when nothing runs, also after the block ended`() throws {
    let desk = try IssueDesk()

    #expect(throws: TimerEngineError.notAllowed(.idle)) {
        try desk.engine.changeIssue(to: issue412, at: nine)
    }
    try desk.startWebShop(on: nil)
    try desk.engine.end(at: at(10))
    #expect(throws: TimerEngineError.notAllowed(.idle)) {
        try desk.engine.changeIssue(to: issue412, at: at(11))
    }
    #expect(try entryLines(desk.context) == ["work 0–10 -"])
}

@Test func `with the clock moved back before the running entry's start, a change relabels it in order`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    try desk.engine.changeIssue(to: issue415, at: at(30))

    try desk.engine.changeIssue(to: issue398, at: at(10))

    #expect(try entryLines(desk.context) == ["work 0–30 ACM-412", "work 30–… ACM-398"])
    try expectHistoryKeepsRules(desk.context)
}

// MARK: - A project whose time is no longer tracked

@Test func `once its project is untracked, a block refuses a new issue and takes its stored one off`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    try desk.untrackWebShop()

    #expect(throws: IssueLinkError.notTimeTracked) {
        try desk.engine.changeIssue(to: issue415, at: at(5))
    }
    #expect(try entryLines(desk.context) == ["work 0–… ACM-412"])

    try desk.engine.changeIssue(to: nil, at: at(6))

    #expect(try entryLines(desk.context) == ["work 0–6 ACM-412", "work 6–… -"])
    #expect(try desk.block().issueLink == nil)
}
