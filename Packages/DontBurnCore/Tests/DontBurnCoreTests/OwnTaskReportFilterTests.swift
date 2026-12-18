@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #212: Report mode's filters by state, workspace and project, its
// order, and what Return does, read on Friday 20 November 2026 in Prague.

@Test func `the filters offer only workspaces and projects with time in the period, in Settings' order`() throws {
    let november = try November()
    let mobile = try november.desk.task("Polish the icon", in: november.desk.issues.mobileApp)
    try november.desk.entry(on: mobile, local(11, 2, 14), local(11, 2, 15))

    let week = try november.desk.report(reportWeek())
    let month = try november.desk.report(reportMonth())
    let globex = try november.desk.report(reportWeek(), workspace: november.desk.globex.id)

    #expect(week.workspaces.map(\.name) == ["Acme", "Globex"])
    #expect(week.projects.map(\.name) == ["Web shop", "Data platform"])
    #expect(month.projects.map(\.name) == ["Web shop", "Mobile app", "Data platform"])
    #expect(globex.workspace === november.desk.globex)
    #expect(globex.projects.map(\.name) == ["Data platform"])
    #expect(lines(globex) == [
        "Globex · Data platform 215/45/260",
        "  Retry the nightly import 195/45/240",
        "  Set up the staging database 20/0/20",
    ])
    #expect(minutes(globex.total) == [215, 45, 260])
}

@Test func `a project filter shows that project alone, in any workspace or the one chosen`() throws {
    let november = try November()
    let shop = november.desk.webShop.id

    let report = try november.desk.report(reportWeek(), project: shop)
    let inAcme = try november.desk.report(reportWeek(), workspace: november.desk.acme.id, project: shop)

    #expect(report.project === november.desk.webShop && report.workspace == nil)
    #expect(lines(report) == ["Acme · Web shop 60/0/60", "  Fix the footer 60/0/60"])
    #expect(lines(inAcme) == lines(report))
    #expect(minutes(report.total) == [60, 0, 60])
}

@Test func `a workspace or project the filter does not offer falls back to all`() throws {
    let november = try November()
    let all = try lines(november.desk.report(reportWeek()))
    let mobile = try november.desk.task("Polish the icon", in: november.desk.issues.mobileApp)
    try november.desk.entry(on: mobile, local(11, 2, 14), local(11, 2, 15))

    let unknown = try november.desk.report(reportWeek(), workspace: UUID(), project: UUID())
    let noTime = try november.desk.report(reportWeek(), project: november.desk.issues.mobileApp.id)
    let otherWorkspace = try november.desk.report(
        reportWeek(), workspace: november.desk.globex.id, project: november.desk.webShop.id,
    )
    let doneInAcme = try november.desk.report(reportWeek(), filter: .done, workspace: november.desk.acme.id)

    #expect(unknown.workspace == nil && unknown.project == nil && lines(unknown) == all)
    #expect(noTime.project == nil && lines(noTime) == all)
    #expect(otherWorkspace.workspace === november.desk.globex && otherWorkspace.project == nil)
    #expect(otherWorkspace.rows.map(\.task.title) == ["Retry the nightly import", "Set up the staging database"])
    #expect(doneInAcme.workspace == nil)
    #expect(doneInAcme.rows.map(\.task.title) == ["Set up the staging database"])
}

@Test func `tasks of equal time are by title, and projects of equal time in Settings' order`() throws {
    let desk = try TaskDesk()
    let zebra = try desk.task("Zebra crossing", in: desk.dataPlatform)
    let apple = try desk.task("apple picking", in: desk.dataPlatform)
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: zebra, local(11, 16, 9), local(11, 16, 10))
    try desk.entry(on: apple, local(11, 17, 9), local(11, 17, 9, 30))
    try desk.accept(30, on: apple, day: local(11, 17), from: local(11, 17, 10))
    try desk.entry(on: footer, local(11, 18, 9), local(11, 18, 11))

    let report = try desk.report(reportWeek())

    // Both projects have 120 minutes, so Acme's Web shop comes first; both tasks 60, so by title.
    #expect(lines(report) == [
        "Acme · Web shop 120/0/120",
        "  Fix the footer 120/0/120",
        "Globex · Data platform 90/30/120",
        "  apple picking 30/30/60",
        "  Zebra crossing 60/0/60",
    ])
}

@Test func `a row opens its task on Return, Space or a click, and nothing else does anything`() throws {
    let november = try November()
    let report = try november.desk.report(reportWeek())

    guard case let .open(task) = report.action(.open, on: november.footer.id) else {
        Issue.record("Return did not open the row's task")
        return
    }
    #expect(task === november.footer)
    #expect(report.action(.remove, on: november.footer.id) == nil)
    #expect(report.action(.add, on: november.footer.id) == nil)
    #expect(report.action(.open, on: nil) == nil)
    #expect(report.action(.open, on: UUID()) == nil)
}
