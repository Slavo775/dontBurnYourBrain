@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #210: a task's life on the Tasks page, and deleting it. Deleting takes
// the task's link off every entry and block, so its time stays its project's
// with no task, and a running block runs on. A link to a task reads by the
// task's reference, else its title, and never by its identifier.

/// The project totals of `desk`'s day of nine, read two hours after it, by `workspace/project`.
private func projectTotals(_ desk: TaskDesk) throws -> [String: TimeInterval] {
    let day = try DayLog(day: nine, in: desk.context, now: at(120), calendar: prague)
    var sums: [String: TimeInterval] = [:]
    for total in RangeTotals.tally([day]).totals {
        for project in total.projects {
            sums["\(total.workspace.name)/\(project.project.name)"] = project.time.tracked
        }
    }
    return sums
}

// MARK: - A task's life

@Test func `a task made, edited, finished, reopened and deleted shows on the page as it is at each step`() throws {
    let desk = try TaskDesk()

    let footer = try desk.task("Fix the footer", in: desk.webShop)
    #expect(try titles(desk.list(.open)) == ["Fix the footer"])

    try desk.roster.edit(footer, title: "Fix the header", reference: "ACM-901", note: "Both pages")
    let edited = try #require(try desk.list(.open).rows.first)
    #expect(edited.task.issue.words(in: edited.task.project) == IssueWords(key: "ACM-901", title: "Fix the header"))

    try desk.roster.mark(footer, as: .done)
    #expect(try desk.list(.open).rows.isEmpty)
    #expect(try titles(desk.list(.done)) == ["Fix the header"])

    try desk.roster.mark(footer, as: .open)
    #expect(try titles(desk.list(.open)) == ["Fix the header"])

    try desk.roster.delete(footer)
    #expect(try desk.list(.all).rows.isEmpty)
    #expect(try desk.context.fetchCount(FetchDescriptor<OwnTask>()) == 0)
}

// MARK: - Deleting a task with time

@Test func `deleting a task takes its link off every entry, and each keeps its times, project and totals`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let first = try desk.entry(on: footer, at(-120), at(-90), source: .manual)
    let second = try desk.entry(on: footer, at(-60), at(-30), kind: .meeting)
    second.note = "Footer review"
    try desk.context.save()
    let before = try projectTotals(desk)

    try desk.roster.delete(footer)

    for entry in [first, second] {
        #expect(entry.issueLink == nil)
        #expect(entry.workspace === desk.issues.desk.acme)
        #expect(entry.project === desk.webShop)
    }
    #expect(first.start == at(-120) && first.end == at(-90) && first.source == .manual)
    #expect(second.kind == .meeting && second.note == "Footer review")
    #expect(try entries(desk.context).count == 2)
    #expect(try projectTotals(desk) == before)
    #expect(before["Acme/Web shop"] == TimeInterval(60 * 60))
    #expect(try ownTaskLinks(desk.issues.desk.container).isEmpty)
}

@Test func `deleting a task takes its link off a finished block, and off a link that belongs to nothing`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let block = TimeBlock(workspace: desk.issues.desk.acme, plannedStart: at(-120), plannedMinutes: 60, state: .done)
    desk.context.insert(block)
    try block.assign(desk.webShop)
    try block.link(fitting: footer.issue)
    desk.context.insert(IssueLink(footer.issue, from: nil))
    try desk.context.save()
    #expect(try ownTaskLinks(desk.issues.desk.container).count == 2)

    try desk.roster.delete(footer)

    #expect(block.issueLink == nil)
    #expect(block.project === desk.webShop)
    #expect(try ownTaskLinks(desk.issues.desk.container).isEmpty)
}

@Test func `a running block on a deleted task runs on with no task, and its later entries name none`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let engine = desk.issues.engine
    try engine.start(desk.issues.desk.acme, minutes: 120, project: desk.webShop, issue: footer.issue, at: at(0))
    #expect(try entries(desk.context).first?.issueLink?.issue == footer.issue)

    try desk.roster.delete(footer)
    try engine.pause(at: at(20))
    try engine.resume(at: at(30))

    let block = try #require(try engine.runningBlock())
    #expect(block.state == .running)
    #expect(block.issueLink == nil)
    #expect(block.project === desk.webShop)
    #expect(try entryLines(desk.context) == ["work 0–20 -", "work 30–… -"])
    #expect(try ownTaskLinks(desk.issues.desk.container).isEmpty)
}

@Test func `deleting a task leaves another task's links and a key typed by hand that equals its identifier`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.issues.mobileApp)
    let header = try desk.task("Fix the header", in: desk.issues.mobileApp)
    let other = try desk.entry(on: header, at(-60), at(-30))
    let typed = try insert(desk.context, desk.issues.desk.acme, at(-30), at(0), project: desk.issues.mobileApp)
    let typedIssue = DontBurnCore.Issue(trackerKind: nil, key: footer.id.uuidString, title: "Typed")
    try typed.link(fitting: typedIssue)
    try desk.context.save()

    try desk.roster.delete(footer)

    #expect(other.issueLink?.issue == header.issue)
    #expect(typed.issueLink?.issue == typedIssue)
}

@Test func `the hours named on delete count only time that counts as tracked, and none without time`() throws {
    let desk = try TaskDesk()
    desk.issues.desk.acme.breaksCount = false
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let header = try desk.task("Fix the header", in: desk.webShop)
    try desk.entry(on: footer, at(-75), at(-10))
    try desk.entry(on: footer, at(-10), at(0), kind: .break)

    #expect(try OwnTaskTime.of(footer, in: desk.context, now: nine, calendar: prague).total == 65 * 60)
    #expect(try OwnTaskTime.of(header, in: desk.context, now: nine, calendar: prague).total == 0)
}

// MARK: - How a task reads

@Test func `a task reads by its current reference and title, or by its title alone without a reference`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", reference: "ACM-901", in: desk.webShop)
    let header = try desk.task("Fix the header", in: desk.webShop)
    let entry = try desk.entry(on: footer, at(-60), at(-30))
    try desk.roster.edit(footer, title: "Fix the footer links", reference: "ACM-902", note: "")
    let link = try #require(entry.issueLink)

    #expect(link.title == "Fix the footer")
    #expect(link.issue.words(in: desk.webShop) == IssueWords(key: "ACM-902", title: "Fix the footer links"))
    #expect(header.issue.words(in: desk.webShop) == IssueWords(key: nil, title: "Fix the header"))
}

@Test func `a link to a task that is gone, or of another project, or with no project, reads by its saved title alone`(
) throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", reference: "ACM-901", in: desk.webShop)
    let saved = IssueWords(key: nil, title: "Fix the footer")
    let issue = footer.issue

    #expect(issue.words(in: desk.issues.mobileApp) == saved)
    #expect(issue.words(in: nil) == saved)

    // As on a device that has the link but not the task any more.
    desk.context.delete(footer)
    try desk.context.save()
    #expect(issue.words(in: desk.webShop) == saved)
    #expect(issue.words(in: desk.webShop).key != issue.key)
}

@Test func `every other issue reads by its key and title as they are, a typed one too`() throws {
    let desk = try TaskDesk()
    let typed = DontBurnCore.Issue(trackerKind: nil, key: UUID().uuidString, title: "")

    #expect(issue412.words(in: desk.webShop) == IssueWords(key: "ACM-412", title: issue412.title))
    #expect(typed.words(in: desk.webShop) == IssueWords(key: typed.key, title: ""))
}

@Test func `history reads a task by its reference or title, never its identifier, and sorts rows by what they show`(
) throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let header = try desk.task("Fix the header", reference: "WS-2", in: desk.webShop)
    try desk.entry(on: header, at(-90), at(-60))
    try desk.entry(on: footer, at(-60), at(-30))
    try desk.issues.webShopEntry(-30, 0, on: issue412)
    try desk.roster.edit(header, title: "Fix the page header", reference: "WS-2", note: "")

    let day = try DayLog(day: nine, in: desk.context, now: at(120), calendar: prague)
    let webShop = try #require(RangeTotals.tally([day]).totals.first?.projects.first)

    #expect(webShop.issues.map(\.words) == [
        IssueWords(key: "ACM-412", title: issue412.title),
        IssueWords(key: nil, title: "Fix the footer"),
        IssueWords(key: "WS-2", title: "Fix the page header"),
    ])
    #expect(webShop.issues.map(\.title) == [issue412.title, "Fix the footer", "Fix the page header"])
    #expect(webShop.issues.map(\.key) == ["ACM-412", footer.id.uuidString, header.id.uuidString])
    let halfHour: TimeInterval = 30 * 60
    #expect(webShop.issues.map(\.time.tracked) == [halfHour, halfHour, halfHour])
}
