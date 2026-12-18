@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #212: Report mode's numbers, read on Friday 20 November 2026 in
// Prague, every expected number counted by hand in minutes.

// MARK: - A week, a month and a custom range

@Test func `a week adds up each task's tracked, AI and total time, by project with its total, most first`() throws {
    let november = try November()

    let report = try november.desk.report(reportWeek())

    // Retry: 90 + 75 + 30 tracked, 45 AI. Staging: 20. Footer: 60 on Monday.
    #expect(lines(report) == [
        "Globex · Data platform 215/45/260",
        "  Retry the nightly import 195/45/240",
        "  Set up the staging database 20/0/20",
        "Acme · Web shop 60/0/60",
        "  Fix the footer 60/0/60",
    ])
    #expect(minutes(report.total) == [275, 45, 320])
    #expect(report.rows.map(\.task.title) == [
        "Retry the nightly import", "Set up the staging database", "Fix the footer",
    ])
    #expect(report.period.kind == .week)
}

@Test func `a month adds up its days only, its first and its last`() throws {
    let november = try November()

    let report = try november.desk.report(reportMonth())

    // Retry: 45 on 2 November, then the week's 195 and 45 AI; 30 October is not November's.
    // Footer: 120 on 13 November and 60 on the 16th.
    #expect(lines(report) == [
        "Globex · Data platform 260/45/305",
        "  Retry the nightly import 240/45/285",
        "  Set up the staging database 20/0/20",
        "Acme · Web shop 180/0/180",
        "  Fix the footer 180/0/180",
    ])
    #expect(minutes(report.total) == [440, 45, 485])
    #expect(try minutes(november.desk.report(reportMonth(of: local(10, 15))).total) == [60, 0, 60])
}

@Test func `a custom range adds up its whole days, from the first through the last`() throws {
    let november = try November()
    let period = ReportPeriod(from: local(11, 13, 15, 30), through: local(11, 17, 8), calendar: prague)

    let report = try november.desk.report(period)

    // Footer: 120 + 60. Retry: Tuesday's 90 and its 45 AI. Wednesday on is out.
    #expect(lines(report) == [
        "Acme · Web shop 180/0/180",
        "  Fix the footer 180/0/180",
        "Globex · Data platform 90/45/135",
        "  Retry the nightly import 90/45/135",
    ])
    #expect(minutes(report.total) == [270, 45, 315])
    #expect(period.kind == .custom && period.range == nil)
    #expect(period.start == local(11, 13) && period.end == local(11, 18))
}

@Test func `a task with time by the timer, by hand, from a calendar and from AI names each source`() throws {
    let november = try November()

    let row = try #require(try november.desk.report(reportWeek()).rows.first { $0.task === november.retry })

    #expect(row.parts.map(\.source) == [.timer, .fromAI, .byHand, .calendar])
    #expect(row.parts.map(\.source.rawValue) == ["timer", "AI", "by hand", "calendar"])
    #expect(row.parts.map { Int($0.length / 60) } == [90, 45, 75, 30])
    #expect(row.parts.map(\.end) == [local(11, 17, 10, 30), nil, local(11, 18, 14, 15), local(11, 19, 10, 30)])
    #expect(minutes(row.time) == [195, 45, 240])
}

@Test func `the state filter keeps open, done or every task, and the totals follow`() throws {
    let november = try November()

    let open = try november.desk.report(reportWeek(), filter: .open)
    let done = try november.desk.report(reportWeek(), filter: .done)

    #expect(lines(open) == [
        "Globex · Data platform 195/45/240",
        "  Retry the nightly import 195/45/240",
        "Acme · Web shop 60/0/60",
        "  Fix the footer 60/0/60",
    ])
    #expect(lines(done) == ["Globex · Data platform 20/0/20", "  Set up the staging database 20/0/20"])
    #expect(done.workspaces.map(\.name) == ["Globex"])
}

// MARK: - The days

@Test(arguments: [(prague, 60, 16), (sundayFirst, 75, 15)])
func `the week starts on the calendar's first weekday`(calendar: Calendar, weekMinutes: Int, firstDay: Int) throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, local(11, 14, 9), local(11, 14, 9, 30))
    try desk.entry(on: footer, local(11, 15, 10), local(11, 15, 10, 15))
    try desk.entry(on: footer, local(11, 16, 10), local(11, 16, 11))

    let week = ReportPeriod.thisWeek(now: friday, calendar: calendar)
    let report = try desk.report(week, calendar: calendar)

    #expect(week.start == local(11, firstDay))
    #expect(week.end == local(11, firstDay + 7))
    #expect(minutes(report.total) == [weekMinutes, 0, weekMinutes])
}

@Test func `an entry across midnight counts each part on its own day`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, local(11, 17, 23, 30), local(11, 18, 0, 45))
    let tuesday = ReportPeriod(from: local(11, 17), through: local(11, 17), calendar: prague)
    let wednesday = ReportPeriod(from: local(11, 18), through: local(11, 18), calendar: prague)

    let row = try #require(try desk.report(reportWeek()).rows.first)

    #expect(row.parts.map(\.day) == [local(11, 17), local(11, 18)])
    #expect(row.parts.map(\.start) == [local(11, 17, 23, 30), local(11, 18)])
    #expect(row.parts.map(\.end) == [local(11, 18), local(11, 18, 0, 45)])
    #expect(row.parts.map { Int($0.length / 60) } == [30, 45])
    #expect(minutes(row.time) == [75, 0, 75])
    #expect(try minutes(desk.report(tuesday).total) == [30, 0, 30])
    #expect(try minutes(desk.report(wednesday).total) == [45, 0, 45])
}

@Test func `an entry that starts before the period counts from the period's first midnight`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    // Sunday 23:00 to Monday 01:00, with the week from Monday.
    try desk.entry(on: footer, local(11, 15, 23), local(11, 16, 1))

    let monday = try #require(try desk.report(reportWeek()).rows.first)
    let sunday = try #require(try desk.report(reportWeek(of: local(11, 15))).rows.first)

    #expect(monday.parts.map(\.start) == [local(11, 16)])
    #expect(minutes(monday.time) == [60, 0, 60])
    #expect(sunday.parts.map(\.end) == [local(11, 16)])
    #expect(minutes(sunday.time) == [60, 0, 60])
    #expect(try minutes(desk.report(reportWeek(calendar: sundayFirst), calendar: sundayFirst).total) == [120, 0, 120])
}

@Test func `a running entry counts up to now in whole minutes, and only its last part is running`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    // Thursday 23:00, still running at 16:41:30 on Friday.
    try desk.entry(on: footer, local(11, 19, 23), nil)

    let row = try #require(try desk.report(reportWeek()).rows.first)
    let lastWeek = try desk.report(reportWeek(of: local(11, 12)))

    #expect(row.parts.map(\.isRunning) == [false, true])
    #expect(row.parts.map(\.end) == [local(11, 20), friday])
    #expect(row.parts.map { Int($0.length / 60) } == [60, 16 * 60 + 41])
    #expect(minutes(row.time) == [60 + 16 * 60 + 41, 0, 60 + 16 * 60 + 41])
    #expect(lastWeek.rows.isEmpty)
}

@Test func `a running entry's part in a period that ended before now is whole, not running`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, local(11, 15, 23), nil)

    let row = try #require(try desk.report(reportWeek(of: local(11, 12))).rows.first)

    #expect(row.parts.map(\.isRunning) == [false])
    #expect(row.parts.map(\.end) == [local(11, 16)])
    #expect(minutes(row.time) == [60, 0, 60])
}

@Test func `a task's tracked time in the report equals History's for the same week`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", reference: "ACM-9", in: desk.webShop)
    try desk.entry(on: footer, local(11, 15, 23), local(11, 16, 1, 0, second: 59))
    try desk.entry(on: footer, local(11, 17, 23, 30), local(11, 18, 0, 45))
    try desk.entry(on: footer, local(11, 18, 9, 0, second: 30), local(11, 18, 10))
    try desk.entry(on: footer, local(11, 20, 15), nil)
    try desk.accept(40, on: footer, day: local(11, 19), from: local(11, 19, 9))
    let range = HistoryRange(.week, containing: friday, calendar: prague)

    let report = try desk.report(ReportPeriod(range))
    let history = try RangeTotals(range, in: desk.context, now: friday, calendar: prague)
    let line = try #require(history.totals.flatMap(\.projects).flatMap(\.issues).first)

    #expect(line.isOwnTask)
    #expect(report.total.tracked == line.time.tracked)
    #expect(report.total.fromAI == 40 * 60)
}

// MARK: - What the report leaves out, and what comes last

@Test func `an archived workspace's task time is listed after the active ones, and its workspace is offered`() throws {
    let november = try November()
    try november.desk.entry(on: november.footer, local(11, 18, 8), local(11, 18, 12))
    november.desk.acme.isArchived = true
    try november.desk.context.save()

    let report = try november.desk.report(reportWeek())

    // Web shop has the most time, 60 + 240, yet comes after Data platform.
    #expect(report.groups.map(\.project.name) == ["Data platform", "Web shop"])
    #expect(minutes(report.groups[1].time) == [300, 0, 300])
    #expect(report.workspaces.map(\.name) == ["Globex", "Acme"])
    #expect(try november.desk.report(reportWeek(), workspace: november.desk.acme.id).rows.map(\.task.title)
        == ["Fix the footer"])
}

@Test func `an archived project's task time comes after the active projects' too`() throws {
    let november = try November()
    try november.desk.entry(on: november.footer, local(11, 18, 8), local(11, 18, 12))
    november.desk.webShop.isArchived = true
    try november.desk.context.save()

    let report = try november.desk.report(reportWeek())

    #expect(report.groups.map(\.project.name) == ["Data platform", "Web shop"])
    #expect(try !OwnTaskList.projects(in: november.desk.context).contains { $0 === november.desk.webShop })
}

@Test func `a deleted task has no row, and its entries stay its project's time with no task`() throws {
    let november = try November()

    try november.desk.roster.delete(november.retry)
    let report = try november.desk.report(reportWeek())

    #expect(lines(report) == [
        "Acme · Web shop 60/0/60",
        "  Fix the footer 60/0/60",
        "Globex · Data platform 20/0/20",
        "  Set up the staging database 20/0/20",
    ])
    let platform = try entries(november.desk.context).filter { $0.project === november.desk.dataPlatform }
    #expect(platform.count == 6)
    #expect(platform.count { $0.issueLink == nil } == 5)
}

@Test func `a project that switched own tasks off has no rows, and comes back when it switches them on`() throws {
    let november = try November()

    november.desk.dataPlatform.usesOwnTasks = false
    let switchedOff = try november.desk.report(reportWeek())
    november.desk.dataPlatform.usesOwnTasks = true
    let switchedOn = try november.desk.report(reportWeek())

    #expect(lines(switchedOff) == ["Acme · Web shop 60/0/60", "  Fix the footer 60/0/60"])
    #expect(switchedOff.workspaces.map(\.name) == ["Acme"])
    #expect(minutes(switchedOn.total) == [275, 45, 320])
}

@Test func `a project whose time is not tracked takes no entry on its tasks, so nothing counts`() throws {
    let desk = try TaskDesk()
    desk.issues.reading.usesOwnTasks = true
    let notes = try desk.task("Read the notes", in: desk.issues.reading)
    let entry = try insert(
        desk.context, desk.issues.desk.personal, local(11, 18, 9), local(11, 18, 10), project: desk.issues.reading,
    )

    #expect(throws: IssueLinkError.notTimeTracked) { try entry.link(fitting: notes.issue) }
    #expect(try desk.report(reportWeek()).rows.isEmpty)
    #expect(try desk.report(reportWeek()).workspaces.isEmpty)
}

@Test func `a period with no task time has no rows, no total and offers no filter`() throws {
    let november = try November()

    let report = try november.desk.report(reportWeek(of: local(10, 21)))

    #expect(report.rows.isEmpty && report.groups.isEmpty)
    #expect(report.total == TaskTally())
    #expect(report.workspaces.isEmpty && report.projects.isEmpty)
    #expect(report.workspace == nil && report.project == nil)
}
