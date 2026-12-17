@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #210: the Tasks page's list. It shows while a project uses own tasks,
// groups the tasks by workspace, then project, filters and searches them,
// says why it is empty, and says what each key does and which row is chosen.

// MARK: - When the page is offered

@Test func `the page is offered only while a live project in a live workspace uses own tasks, tracked or not`() throws {
    let desk = try IssueDesk()
    #expect(try !OwnTaskList.isOffered(in: desk.context))

    desk.webShop.usesOwnTasks = true
    #expect(try OwnTaskList.isOffered(in: desk.context))

    desk.webShop.isArchived = true
    #expect(try !OwnTaskList.isOffered(in: desk.context))

    desk.webShop.isArchived = false
    desk.desk.acme.isArchived = true
    #expect(try !OwnTaskList.isOffered(in: desk.context))
    #expect(try OwnTaskList.projects(in: desk.context).isEmpty)

    desk.reading.usesOwnTasks = true
    #expect(try OwnTaskList.isOffered(in: desk.context))
    #expect(try OwnTaskList.projects(in: desk.context).map(\.name) == ["Reading"])
}

@Test func `the shown projects come in the order of their workspaces, then their own order`() throws {
    let desk = try TaskDesk()
    desk.issues.reading.usesOwnTasks = true
    desk.issues.mobileApp.sortOrder = -1

    let names = try OwnTaskList.projects(in: desk.context).map(\.name)

    #expect(names == ["Mobile app", "Web shop", "Data platform", "Reading"])
}

// MARK: - The groups, the filter and the search

@Test func `tasks group by workspace, then project, by title in Finder's order, leaving out a project with no row`(
) throws {
    let desk = try TaskDesk()
    try desk.task("Nightly import", in: desk.dataPlatform)
    try desk.task("release checklist", in: desk.webShop)
    try desk.task("Item 10", in: desk.webShop)
    try desk.task("Item 9", in: desk.webShop)

    let list = try desk.list()

    #expect(list.workspaces.map(\.workspace.name) == ["Acme", "Globex"])
    #expect(list.workspaces.map { $0.projects.map(\.project.name) } == [["Web shop"], ["Data platform"]])
    #expect(titles(list) == ["Item 9", "Item 10", "release checklist", "Nightly import"])
    #expect(list.projects.map(\.name) == ["Web shop", "Mobile app", "Data platform"])
}

@Test(arguments: [
    (OwnTaskList.Filter.open, ["Fix the footer"]),
    (.done, ["Release checklist"]),
    (.all, ["Fix the footer", "Release checklist"]),
])
func `the filter shows open tasks, done tasks or all of them`(filter: OwnTaskList.Filter, shown: [String]) throws {
    let desk = try TaskDesk()
    try desk.task("Fix the footer", in: desk.webShop)
    try desk.roster.mark(desk.task("Release checklist", in: desk.webShop), as: .done)

    #expect(try titles(desk.list(filter)) == shown)
}

@Test(arguments: [
    ("footer", ["Fix the footer"]),
    ("  FIX  ", ["Fix the footer", "Fix the header"]),
    ("acm-9", ["Fix the header"]),
    ("ACME.EXAMPLE/TICKETS", ["Release checklist"]),
    ("", ["Fix the footer", "Fix the header", "Release checklist"]),
    ("   ", ["Fix the footer", "Fix the header", "Release checklist"]),
    ("checkout", []),
])
func `search matches the title or the reference in any case, and blank text shows every task`(
    search: String, shown: [String],
) throws {
    let desk = try TaskDesk()
    try desk.task("Fix the footer", in: desk.webShop)
    try desk.task("Fix the header", reference: "ACM-901", in: desk.webShop)
    try desk.task("Release checklist", reference: "https://acme.example/tickets/7", in: desk.webShop)

    #expect(try titles(desk.list(search: search)) == shown)
}

@Test func `a task whose project stopped using own tasks, or was archived, or whose workspace was, is not listed`(
) throws {
    let desk = try TaskDesk()
    try desk.task("Fix the footer", in: desk.webShop)
    try desk.task("App store screenshots", in: desk.issues.mobileApp)
    try desk.task("Nightly import", in: desk.dataPlatform)

    desk.webShop.usesOwnTasks = false
    desk.issues.mobileApp.isArchived = true
    desk.issues.desk.globex.isArchived = true

    let list = try desk.list()
    #expect(list.rows.isEmpty)
    #expect(list.projects.isEmpty)
    #expect(try desk.context.fetchCount(FetchDescriptor<OwnTask>()) == 3)
}

// MARK: - The empty states

@Test func `with no task at all, or no shown project, the list says there are no tasks`() throws {
    let desk = try TaskDesk()
    #expect(try desk.list().empty == .noTasks)
    #expect(try desk.list(.done, search: "zzz").empty == .noTasks)

    try desk.task("Fix the footer", in: desk.webShop)
    desk.webShop.usesOwnTasks = false
    #expect(try desk.list().empty == .noTasks)

    desk.issues.mobileApp.usesOwnTasks = false
    desk.dataPlatform.usesOwnTasks = false
    #expect(try desk.list().empty == .noTasks)
}

@Test func `when the filter or the search hides every task, the list says none matches, and with rows it says nothing`(
) throws {
    let desk = try TaskDesk()
    try desk.roster.mark(desk.task("Release checklist", in: desk.webShop), as: .done)

    #expect(try desk.list(.open).empty == .noMatch)
    #expect(try desk.list(.all, search: "checkout").empty == .noMatch)
    #expect(try desk.list(.done).empty == nil)
}

// MARK: - The keys and the chosen row

@Test func `the Return key opens the chosen row and Delete asks to delete it, and neither acts without a listed row`(
) throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let list = try desk.list()

    guard case let .open(opened) = list.action(.open, on: footer.id) else {
        Issue.record("Return did not open the row")
        return
    }
    guard case let .delete(deleting) = list.action(.remove, on: footer.id) else {
        Issue.record("Delete did not ask to delete the row")
        return
    }
    #expect(opened === footer)
    #expect(deleting === footer)
    for intent in [OwnTaskList.Intent.open, .remove] {
        #expect(list.action(intent, on: nil) == nil)
        #expect(list.action(intent, on: UUID()) == nil)
    }
}

@Test func `a new task starts in the chosen row's project, else in the first shown project, and not without one`(
) throws {
    let desk = try TaskDesk()
    let nightly = try desk.task("Nightly import", in: desk.dataPlatform)

    guard case let .create(chosen) = try desk.list().action(.add, on: nightly.id),
          case let .create(first) = try desk.list().action(.add, on: nil)
    else {
        Issue.record("New task made nothing")
        return
    }
    #expect(chosen === desk.dataPlatform)
    #expect(first === desk.webShop)

    for project in [desk.webShop, desk.issues.mobileApp, desk.dataPlatform] {
        project.usesOwnTasks = false
    }
    #expect(try desk.list().action(.add, on: nightly.id) == nil)
}

@Test func `after a delete the next row is chosen, else the one before, and none after the last one`() throws {
    let desk = try TaskDesk()
    let first = try desk.task("A task", in: desk.webShop)
    let middle = try desk.task("B task", in: desk.webShop)
    let last = try desk.task("C task", in: desk.dataPlatform)
    let list = try desk.list()

    #expect(list.chosen(afterRemoving: first.id) == middle.id)
    #expect(list.chosen(afterRemoving: middle.id) == last.id)
    #expect(list.chosen(afterRemoving: last.id) == middle.id)
    #expect(list.chosen(afterRemoving: nil) == nil)
    #expect(list.chosen(afterRemoving: UUID()) == nil)

    try desk.roster.delete(middle)
    try desk.roster.delete(last)
    #expect(try desk.list().chosen(afterRemoving: first.id) == nil)
}

@Test func `a marked row stays chosen while the filter still shows it, and its neighbour is chosen otherwise`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let header = try desk.task("Fix the header", in: desk.webShop)

    #expect(try desk.list(.open).chosen(afterMarking: footer.id, as: .done) == header.id)
    #expect(try desk.list(.all).chosen(afterMarking: footer.id, as: .done) == footer.id)
    #expect(try desk.list(.open).chosen(afterMarking: footer.id, as: .open) == footer.id)
    #expect(try desk.list(.done).chosen(afterMarking: footer.id, as: .open) == nil)
}

@Test func `a new task is chosen, and the filter and the search change only as far as it takes to show it`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", reference: "ACM-901", in: desk.webShop)

    #expect(OwnTaskList.chosen(afterCreating: footer) == footer.id)
    let hidden = OwnTaskList.showing(footer, filter: .done, search: "checkout")
    let byReference = OwnTaskList.showing(footer, filter: .all, search: "acm-9")
    let byTitle = OwnTaskList.showing(footer, filter: .open, search: "FOOTER")
    #expect(hidden.filter == .open && hidden.search.isEmpty)
    #expect(byReference.filter == .all && byReference.search == "acm-9")
    #expect(byTitle.filter == .open && byTitle.search == "FOOTER")
}
