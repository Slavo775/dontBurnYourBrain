@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #212: a task's time on the Tasks page and in its detail, with AI
// time, read on Friday 20 November 2026 in Prague.

/// Data platform's "Retry the nightly import" with, newest first:
/// Thu 19 Nov 10:00–10:30 calendar (30), Wed 18 Nov 13:00–14:15 by hand (75),
/// Tue 17 Nov AI from 11:00 (45), Tue 17 Nov 09:00–10:30 timer (90),
/// Mon 2 Nov 09:00–09:45 by hand (45) and Fri 30 Oct 10:00–11:00 timer (60).
private struct Retry {
    let desk: TaskDesk
    let task: OwnTask
    let accepted: AcceptedProposal
    let tuesday: TimeEntry
    let wednesday: TimeEntry

    init() throws {
        desk = try TaskDesk()
        task = try desk.task("Retry the nightly import", reference: "GLX-101", in: desk.dataPlatform)
        try desk.entry(on: task, local(10, 30, 10), local(10, 30, 11))
        try desk.entry(on: task, local(11, 2, 9), local(11, 2, 9, 45), source: .manual)
        tuesday = try desk.entry(on: task, local(11, 17, 9), local(11, 17, 10, 30))
        accepted = try desk.accept(45, on: task, day: local(11, 17), from: local(11, 17, 11))
        wednesday = try desk.entry(on: task, local(11, 18, 13), local(11, 18, 14, 15), source: .manual)
        try desk.entry(on: task, local(11, 19, 10), local(11, 19, 10, 30), source: .calendar)
    }

    func intervals(now: Date = friday, calendar: Calendar = prague) throws -> OwnTaskIntervals {
        try OwnTaskIntervals(task, in: desk.context, now: now, calendar: calendar)
    }
}

// MARK: - The Tasks list and the confirmation of a deletion

@Test func `the list's this week and total include AI time, and the deletion's hours are measured only`() throws {
    let retry = try Retry()

    let row = try #require(try retry.desk.list(now: friday).rows.first)
    let measured = try OwnTaskTime.of(retry.task, in: retry.desk.context, now: friday, calendar: prague)

    // This week 90 + 45 AI + 75 + 30; in all 60 + 45 more.
    #expect(row.time.thisWeek == 240 * 60)
    #expect(row.time.total == 345 * 60)
    #expect(measured.thisWeek == 195 * 60)
    #expect(measured.total == 300 * 60)
    #expect(row.time.lastWorked == local(11, 19, 10, 30))
}

@Test func `AI time is the last time worked when its start and minutes end later than every entry`() throws {
    let retry = try Retry()
    try retry.desk.accept(30, on: retry.task, day: friday, from: local(11, 20, 12))

    let row = try #require(try retry.desk.list(now: friday).rows.first)

    #expect(row.time.lastWorked == local(11, 20, 12, 30))
    #expect(row.time.thisWeek == 270 * 60)
}

@Test func `two AI records of one day, project and task count once, as accepting reads them`() throws {
    let retry = try Retry()
    // Only two devices make a second record before sync merges them.
    try retry.desk.accept(45, on: retry.task, day: local(11, 17), from: local(11, 17, 11))

    let row = try #require(try retry.desk.list(now: friday).rows.first)
    let week = try retry.desk.report(reportWeek())

    #expect(row.time.thisWeek == 240 * 60)
    #expect(minutes(week.total) == [195, 45, 240])
    #expect(try retry.intervals().rows.count {
        if case .accepted = $0 {
            true
        } else {
            false
        }
    } == 1)
}

@Test func `the Tasks page offers Report mode only while a listed project has a task`() throws {
    let desk = try TaskDesk()
    #expect(try !desk.list().offersReport)
    #expect(try desk.list().empty == .noTasks)

    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.roster.mark(footer, as: .done)
    #expect(try desk.list(.open).offersReport)
    #expect(try desk.list(.open, search: "nothing like it").offersReport)

    desk.webShop.isArchived = true
    #expect(try !desk.list().offersReport)
}

@Test func `with no project on own tasks the window offers no Tasks page`() throws {
    let desk = try TaskDesk()
    #expect(try OwnTaskList.isOffered(in: desk.context))

    for project in [desk.webShop, desk.issues.mobileApp, desk.dataPlatform] {
        project.usesOwnTasks = false
    }

    #expect(try !OwnTaskList.isOffered(in: desk.context))
    #expect(try desk.report(reportWeek()).rows.isEmpty)
}

// MARK: - The detail's time

@Test func `the detail shows the time in all, this week and today, each Tracked, AI and Total`() throws {
    let retry = try Retry()
    try retry.desk.entry(on: retry.task, local(11, 20, 8), local(11, 20, 9))
    try retry.desk.accept(15, on: retry.task, day: friday, from: local(11, 20, 9))

    let summary = try retry.intervals().summary

    #expect(minutes(summary.total) == [360, 60, 420])
    #expect(minutes(summary.thisWeek) == [255, 60, 315])
    #expect(minutes(summary.today) == [60, 15, 75])
}

@Test func `the detail's days and weeks are newest first, each with its own numbers`() throws {
    let retry = try Retry()

    let summary = try retry.intervals().summary

    #expect(summary.days.map(\.start) == [
        local(11, 19), local(11, 18), local(11, 17), local(11, 2), local(10, 30),
    ])
    #expect(summary.days.map { minutes($0.time) } == [
        [30, 0, 30], [75, 0, 75], [90, 45, 135], [45, 0, 45], [60, 0, 60],
    ])
    #expect(summary.weeks.map(\.start) == [local(11, 16), local(11, 2), local(10, 26)])
    #expect(summary.weeks.map { minutes($0.time) } == [[195, 45, 240], [45, 0, 45], [60, 0, 60]])
    #expect(minutes(summary.today) == [0, 0, 0])
}

@Test func `the detail's weeks start on the calendar's first weekday`() throws {
    let retry = try Retry()
    // Sunday 15 November belongs to the week of the 15th with Sunday first, to the week of the 9th with Monday.
    try retry.desk.entry(on: retry.task, local(11, 15, 10), local(11, 15, 10, 20))

    let monday = try retry.intervals().summary
    let sunday = try retry.intervals(calendar: sundayFirst).summary

    #expect(monday.weeks.map(\.start) == [local(11, 16), local(11, 9), local(11, 2), local(10, 26)])
    #expect(sunday.weeks.map(\.start) == [local(11, 15), local(11, 1), local(10, 25)])
    #expect(minutes(monday.thisWeek) == [195, 45, 240])
    #expect(minutes(sunday.thisWeek) == [215, 45, 260])
    #expect(minutes(sunday.weeks[0].time) == [215, 45, 260])
}

@Test func `an entry across midnight shows on both days in the detail`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, local(11, 17, 23, 30), local(11, 18, 0, 45))

    let summary = try desk.intervals(of: footer, now: friday).summary

    #expect(summary.days.map(\.start) == [local(11, 18), local(11, 17)])
    #expect(summary.days.map { minutes($0.time) } == [[45, 0, 45], [30, 0, 30]])
    #expect(minutes(summary.total) == [75, 0, 75])
}

// MARK: - The detail's intervals

@Test func `the intervals list entries and AI time together, newest first`() throws {
    let retry = try Retry()

    let rows = try retry.intervals().rows

    #expect(rows.map(\.start) == [
        local(11, 19, 10), local(11, 18, 13), local(11, 17, 11), local(11, 17, 9), local(11, 2, 9),
        local(10, 30, 10),
    ])
    guard case let .accepted(accepted) = rows[2] else {
        Issue.record("the AI time is not the third row")
        return
    }
    #expect(accepted === retry.accepted)
    #expect(rows[2].id == retry.accepted.persistentModelID)
    #expect(rows.count {
        if case .entry = $0 {
            true
        } else {
            false
        }
    } == 5)
}

@Test func `AI rows are read only: Return and Delete do nothing on them`() throws {
    let retry = try Retry()
    let intervals = try retry.intervals()
    let id = retry.accepted.persistentModelID

    #expect(intervals.action(.open, on: id) == nil)
    #expect(intervals.action(.remove, on: id) == nil)
    guard case .edit = intervals.action(.open, on: retry.tuesday.persistentModelID) else {
        Issue.record("Return did not open an entry next to the AI row")
        return
    }
}

@Test func `after an entry beside an AI row is deleted, the next row is chosen, the AI row too`() throws {
    let retry = try Retry()
    let intervals = try retry.intervals()

    // Newest first: Thu, Wed, AI on Tue, Tue, 2 Nov, 30 Oct.
    #expect(intervals.chosen(afterRemoving: retry.wednesday.persistentModelID) == retry.accepted.persistentModelID)
    #expect(intervals.chosen(afterRemoving: retry.tuesday.persistentModelID) != retry.accepted.persistentModelID)
    #expect(intervals.chosen(afterRemoving: retry.accepted.persistentModelID) == retry.tuesday.persistentModelID)
}

@Test func `an own task's line in History is marked own and counts its measured time only`() throws {
    let retry = try Retry()
    let jira = try retry.desk.issues.webShopEntry(0, 30, on: issue412)
    let range = HistoryRange(.week, containing: friday, calendar: prague)

    let week = try RangeTotals(range, in: retry.desk.context, now: friday, calendar: prague)
    let january = try RangeTotals(
        HistoryRange(.week, containing: jira.start, calendar: prague), in: retry.desk.context, now: friday,
        calendar: prague,
    )
    let own = try #require(week.totals.flatMap(\.projects).flatMap(\.issues).first)
    let tracker = try #require(january.totals.flatMap(\.projects).flatMap(\.issues).first)

    #expect(own.isOwnTask)
    #expect(own.words == IssueWords(key: "GLX-101", title: "Retry the nightly import"))
    #expect(own.time.tracked == 195 * 60)
    #expect(!tracker.isOwnTask)
    #expect(tracker.key == "ACM-412")
}
