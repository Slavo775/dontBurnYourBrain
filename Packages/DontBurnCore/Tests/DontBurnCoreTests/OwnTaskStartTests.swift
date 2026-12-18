@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #211: a block started on an own task, through the command bar's start
// and the task detail's Start block, a running block changed to another
// task, what `dontburn-hook status` says of it, and which tasks the picker's
// earlier issues keep.

// MARK: - A block on a task

@Test func `the bar's start on a task names its project and the task, with no account beside Web shop's Jira`() throws {
    let desk = try TaskStartDesk()
    let named = try #require(BarIssue.task(desk.footer).named)
    #expect(named.project === desk.webShop)
    #expect(named.issue == desk.footer.issue)

    try desk.engine.start(desk.desk.acme, project: named.project, issue: named.issue, at: at(0))

    let block = try #require(try desk.engine.runningBlock())
    #expect(block.project === desk.webShop)
    #expect(block.plannedMinutes == 60)
    let entry = try #require(try entries(desk.context).last)
    for link in [block.issueLink, entry.issueLink] {
        #expect(link?.issue == desk.footer.issue)
        #expect(link?.trackerKind == .ownTasks)
        #expect(link?.trackerAccount == nil)
    }
}

@Test func `a typed key names its project and a key typed by hand, and a refused key names nothing`() throws {
    let desk = try TaskStartDesk()
    let named = try #require(BarIssue.key("ACM-412", project: desk.webShop).named)
    #expect(named.project === desk.webShop)
    #expect(named.issue == DontBurnCore.Issue(trackerKind: nil, key: "ACM-412", title: ""))
    #expect(BarIssue.refused(.noJiraProject).named == nil)
}

@Test func `the detail's Start block is offered only for an open task of a tracked project with own tasks`() throws {
    let desk = try TaskStartDesk()
    #expect(desk.retry.startWorkspace === desk.desk.globex)
    #expect(desk.footer.startWorkspace === desk.desk.acme)
    #expect(desk.staging.startWorkspace == nil)

    desk.dataPlatform.isTimeTracked = false
    #expect(desk.retry.startWorkspace == nil)
    desk.dataPlatform.isTimeTracked = true

    desk.dataPlatform.usesOwnTasks = false
    #expect(desk.retry.startWorkspace == nil)
    desk.dataPlatform.usesOwnTasks = true

    desk.dataPlatform.isArchived = true
    #expect(desk.retry.startWorkspace == nil)
    desk.dataPlatform.isArchived = false

    desk.desk.globex.isArchived = true
    #expect(desk.retry.startWorkspace == nil)
    desk.desk.globex.isArchived = false

    #expect(desk.retry.startWorkspace === desk.desk.globex)
    try desk.tasks.roster.mark(desk.staging, as: .open)
    #expect(desk.staging.startWorkspace === desk.desk.globex)
}

@Test func `the detail's start is the default length on the task's project and the task, and switches`() throws {
    let desk = try TaskStartDesk()
    try desk.engine.start(desk.desk.acme, minutes: 120, at: at(0))
    let workspace = try #require(desk.retry.startWorkspace)

    try desk.engine.start(
        workspace, minutes: workspace.defaultBlockMinutes, project: desk.retry.project, issue: desk.retry.issue,
        at: at(10),
    )

    let all = try blocks(desk.context)
    #expect(all.count == 2)
    #expect(all.first?.state != .running)
    let running = try #require(try desk.engine.runningBlock())
    #expect(running === all.last)
    #expect(running.workspace === desk.desk.globex)
    #expect(running.plannedMinutes == 45)
    #expect(running.project === desk.dataPlatform)
    #expect(running.issueLink?.issue == desk.retry.issue)
    #expect(running.issueLink?.trackerKind == .ownTasks)
    #expect(try entries(desk.context).map(\.end) == [at(10), nil])
    try expectHistoryKeepsRules(desk.context)
}

@Test func `a block changed to another task ends its entry at now, and one under a minute is relabelled`() throws {
    let desk = try TaskStartDesk()
    try desk.engine.start(desk.desk.globex, project: desk.dataPlatform, issue: desk.retry.issue, at: at(0))

    try desk.engine.changeIssue(to: desk.dashboards.issue, at: at(0.5))
    var all = try entries(desk.context)
    #expect(all.map(\.issueLink?.key) == [desk.dashboards.id.uuidString])

    try desk.engine.changeIssue(to: desk.schema.issue, at: at(10))
    all = try entries(desk.context)
    #expect(all.map(\.issueLink?.key) == [desk.dashboards.id.uuidString, desk.schema.id.uuidString])
    #expect(all.map(\.start) == [at(0), at(10)])
    #expect(all.map(\.end) == [at(10), nil])
    #expect(try desk.engine.runningBlock()?.issueLink?.key == desk.schema.id.uuidString)
    try expectHistoryKeepsRules(desk.context)
}

// MARK: - dontburn-hook status

@Test func `status names a block's own task by its reference, or by nothing, never by its identifier`() throws {
    let desk = try TaskStartDesk()
    func status(at minutes: Double) throws -> String {
        let panel = try #require(try CompactPanel(
            status: desk.engine.settle(at: at(minutes)), block: desk.engine.runningBlock(), tracked: 0,
        ))
        return OutsideCommand.statusText(of: panel)
    }
    try desk.engine.start(desk.desk.globex, project: desk.dataPlatform, issue: desk.retry.issue, at: at(0))
    #expect(try status(at: 5) == "Globex block on GLX-101, 40 min left.")

    try desk.engine.changeIssue(to: desk.dashboards.issue, at: at(5))
    let text = try status(at: 10)
    #expect(text == "Globex block, 35 min left.")
    #expect(!text.contains(desk.dashboards.id.uuidString))

    // A task deleted on another device, whose link stays here, names nothing either.
    desk.context.delete(desk.dashboards)
    try desk.context.save()
    #expect(try status(at: 15) == "Globex block, 30 min left.")
}

// MARK: - Earlier issues

@Test func `earlier issues keep a project's open tasks and drop one done, deleted, or whose project has own tasks off`(
) throws {
    let desk = try TaskStartDesk()
    try desk.tasks.entry(on: desk.retry, at(0), at(10))
    try desk.tasks.entry(on: desk.staging, at(10), at(20))
    try desk.tasks.entry(on: desk.schema, at(20), at(30))
    try desk.tasks.entry(on: desk.dashboards, at(30), at(40))
    func earlier() -> [String] {
        desk.dataPlatform.earlierIssues(of: [], at: at(60)) { _ in nil }.map(\.key)
    }
    let (retry, schema) = (desk.retry.id.uuidString, desk.schema.id.uuidString)
    let dashboards = desk.dashboards.id.uuidString

    // Set up the staging database is done.
    #expect(earlier() == [dashboards, schema, retry])

    // Deleted on another device: its links stay here until that syncs.
    desk.context.delete(desk.schema)
    try desk.context.save()
    #expect(earlier() == [dashboards, retry])

    try desk.tasks.roster.delete(desk.dashboards)
    #expect(earlier() == [retry])

    try desk.switchOwnTasksOff()
    #expect(earlier().isEmpty)
}

@Test func `beside Jira the earlier issues keep the Jira issues and drop a done task`() throws {
    let desk = try TaskStartDesk()
    try desk.tasks.issues.webShopEntry(0, 10, on: issue412)
    try desk.tasks.entry(on: desk.footer, at(10), at(20))
    func earlier() -> [String] {
        desk.webShop.earlierIssues(of: [], at: at(60)) { _ in nil }.map(\.key)
    }
    #expect(earlier() == [desk.footer.id.uuidString, "ACM-412"])

    try desk.tasks.roster.mark(desk.footer, as: .done)
    #expect(earlier() == ["ACM-412"])
}

@Test func `a project's open tasks are by title, and none while it does not use own tasks`() throws {
    let desk = try TaskStartDesk()
    #expect(desk.dataPlatform.openTasks.map(\.title) == [
        "Retry the nightly import", "Tidy the import dashboards", "Write up the warehouse schema",
    ])
    #expect(desk.webShop.openTasks.map(\.title) == ["Update the footer links"])
    #expect(desk.tasks.issues.reading.openTasks.isEmpty)

    try desk.switchOwnTasksOff()
    #expect(desk.dataPlatform.openTasks.isEmpty)
    #expect(desk.webShop.openTasks.isEmpty)
}
