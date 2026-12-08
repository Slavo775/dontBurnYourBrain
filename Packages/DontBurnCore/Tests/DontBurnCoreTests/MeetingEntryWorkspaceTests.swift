@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #129: whose a meeting entry is. Inside a block it keeps the block's
// workspace, project and issue when its calendar belongs to the block's
// workspace or to none, and takes the calendar's workspace, with no project
// and no issue, when it belongs to another. The same rule holds for taking a
// meeting and for answering Meeting about time away that names it. Acme runs
// Web shop on ACM-412 for two hours from nine.

/// How a meeting becomes meeting entries.
enum TakingPath: CaseIterable, Sendable {
    /// "Meeting" in the panel's question, or "Add as meeting" in Today.
    case take
    /// "Meeting" in the question about time away that names it.
    case timeAway
}

/// The workspace of the meeting's calendar, seen from Acme's block.
enum CalendarSide: CaseIterable, Sendable {
    case blocks
    case another
    case none
}

/// Acme's Web shop on ACM-412, running for two hours from nine with no rhythm.
private func webShopRunning() throws -> IssueDesk {
    let issues = try IssueDesk()
    try issues.engine.start(
        issues.desk.acme, minutes: 120, project: issues.webShop, issue: issue412, rhythm: .none, at: nine,
    )
    return issues
}

/// Makes `meeting`, which ran from 20 to 40 minutes after nine, meeting entries
/// on `path`, its calendar in `workspace`. He was away for exactly its hours.
private func makeEntries(
    of meeting: CalendarEvent, in workspace: Workspace?, on path: TakingPath, _ issues: IssueDesk,
) throws {
    switch path {
    case .take:
        try issues.engine.take(meeting, in: workspace?.id, at: at(50))
    case .timeAway:
        let away = try askedAway(issues.desk, since: 20, returnedAt: 40, by: .idle)
        #expect(try issues.engine.meeting(during: away, in: dayOfNine([meeting])) == meeting)
        try issues.engine.settle(away, as: .meeting, meeting: meeting, in: workspace?.id, at: at(41))
    }
}

// MARK: - Inside a block

@Test(arguments: TakingPath.allCases, CalendarSide.allCases)
func `a meeting entry in a block follows its calendar's workspace, on either path`(
    path: TakingPath, side: CalendarSide,
) throws {
    let issues = try webShopRunning()
    let (acme, globex) = (issues.desk.acme, issues.desk.globex)
    let workspace: Workspace? = switch side {
    case .blocks: acme
    case .another: globex
    case .none: nil
    }
    let review = meetingEvent(20, 40, in: side == .another ? globexProjects : acmeTeam)

    try makeEntries(of: review, in: workspace, on: path, issues)

    #expect(try pieces(issues.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
    try expectMade(from: review, count: 1, in: issues.context)
    let made = try #require(try entries(carrying: review, in: issues.context).first)
    #expect(made.block?.workspace == acme)
    if side == .another {
        #expect(made.workspace == globex)
        #expect(made.project == nil)
        #expect(made.issueLink == nil)
    } else {
        #expect(made.workspace == acme)
        #expect(made.project == issues.webShop)
        #expect(made.issueLink?.key == issue412.key)
    }
    for entry in try entries(issues.context) where entry.kind == .work {
        #expect(entry.workspace == acme)
        #expect(entry.project == issues.webShop)
        #expect(entry.issueLink?.key == issue412.key)
    }
    #expect(try issues.engine.isTaken(review))
    #expect(try !issues.engine.offers(review, at: at(50)))
    #expect(try issues.engine.settle(at: at(50)).plannedEnd == at(120))
    try expectIntervalsKeepRules(issues.context)
}

// MARK: - Empty time

@Test func `empty time goes to the workspace given, with no project and no issue`() throws {
    let issues = try IssueDesk()
    try issues.engine.start(issues.desk.acme, project: issues.webShop, issue: issue412, rhythm: .none, at: at(20))
    let review = meetingEvent(10, 40, in: globexProjects)

    try issues.engine.take(review, in: issues.desk.globex.id, at: at(50))

    let empty = try #require(try entries(issues.context).first)
    #expect(empty.start == at(10))
    #expect(empty.end == at(20))
    #expect(empty.block == nil)
    #expect(empty.workspace == issues.desk.globex)
    #expect(empty.project == nil)
    #expect(empty.issueLink == nil)
}

@Test func `with no workspace given, empty time goes to the workspace of the first block that worked in the meeting`(
) throws {
    let desk = try Desk()
    try desk.engine.start(desk.globex, minutes: 10, rhythm: .none, at: at(15))
    try desk.engine.start(desk.acme, rhythm: .none, at: at(30))
    let review = meetingEvent(10, 40)

    try desk.engine.take(review, in: nil, at: at(50))

    let made = try entries(carrying: review, in: desk.context)
    #expect(made.map(\.start) == [at(10), at(15), at(25), at(30)])
    #expect(made.map(\.workspace) == [desk.globex, desk.globex, desk.globex, desk.acme])
    #expect(made.map { $0.block != nil } == [false, true, false, true])
    try expectHistoryKeepsRules(desk.context)
}

// MARK: - The question about time away

@Test func `the answer Meeting about time away with no meeting named stays the timer's, as before`() throws {
    let issues = try webShopRunning()
    let away = try askedAway(issues.desk, since: 20, returnedAt: 40, by: .idle)

    try issues.engine.settle(away, as: .meeting, at: at(41))

    #expect(try pieces(issues.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
    let made = try #require(try entries(issues.context).first { $0.kind == .meeting })
    #expect(made.source == .timer)
    #expect(made.note == "")
    #expect(made.calendarEventKey == nil)
    #expect(made.workspace == issues.desk.acme)
    #expect(made.project == issues.webShop)
    #expect(made.issueLink?.key == issue412.key)
}

@Test(arguments: [AwayAnswer.work, .break, .discard])
func `an answer other than Meeting leaves the meeting it names untaken, and the entries as with none named`(
    answer: AwayAnswer,
) throws {
    let named = try acmeBlock()
    let plain = try acmeBlock()
    let review = meetingEvent(20, 40)

    try named.engine.settle(
        askedAway(named, since: 20, returnedAt: 40, by: .idle), as: answer, meeting: review, in: named.acme.id,
        at: at(41),
    )
    try plain.engine.settle(askedAway(plain, since: 20, returnedAt: 40, by: .idle), as: answer, at: at(41))

    #expect(try pieces(named.context) == pieces(plain.context))
    #expect(try !named.engine.isTaken(review))
    #expect(try entries(named.context).allSatisfy { $0.calendarEventKey == nil && $0.source == .timer })
}

@Test func `the question about time away names the first meeting that overlaps it and is not taken`() throws {
    let desk = try acmeBlock()
    let standUp = meetingEvent(0, 20, title: "Stand-up")
    let review = meetingEvent(15, 25)
    let planning = meetingEvent(30, 50, title: "Planning", in: globexProjects)
    let later = meetingEvent(40, 60, title: "Later")
    let day = dayOfNine([later, planning, review, standUp])
    let span = away(20, 40)

    #expect(try desk.engine.meeting(during: span, in: day) == review)

    try desk.engine.take(review, in: desk.acme.id, at: at(41))

    #expect(try desk.engine.meeting(during: span, in: day) == planning)
}

@Test func `the question about time away names no meeting without a calendar, or with none that counts`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(20, 40)
    let span = away(20, 40)

    #expect(try desk.engine.meeting(during: span, in: nil) == nil)
    #expect(try desk.engine.meeting(during: span, in: dayOfNine([review], choices: CalendarChoices([]))) == nil)
    let declined = CalendarEvent(
        id: "Declined", calendarID: acmeTeam, title: "Declined", start: at(20), end: at(40), answer: .declined,
    )
    #expect(try desk.engine.meeting(during: span, in: dayOfNine([declined])) == nil)
}

@Test func `a meeting named and answered Meeting is taken, so neither the panel nor Today offers it again`() throws {
    let desk = try acmeBlock()
    let review = meetingEvent(10, 30)
    let away = try askedAway(desk, since: 20, returnedAt: 40, by: .idle)

    try desk.engine.settle(away, as: .meeting, meeting: review, in: desk.acme.id, at: at(41))

    #expect(try pieces(desk.context) == [work(0, 20), meeting(20, 40), work(40, nil)])
    try expectMade(from: review, count: 1, in: desk.context)
    #expect(try !desk.engine.offers(review, at: at(45)))
    let question = MeetingQuestion(askedAfter: nine)
    #expect(try question.meeting(in: dayOfNine([review]), with: desk.engine, at: at(45)) == nil)
}
