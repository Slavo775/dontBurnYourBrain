@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #210's sample: Globex's Data platform uses own tasks alone, and Acme's
// Web shop uses them beside its Jira. Some of Data platform's history names
// its tasks, and no day changes its totals.

@Test func `the sample gives two projects own tasks, links six history entries to them and keeps every total`() throws {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: friday)
    try SampleData.seedHistory(into: context, now: friday, calendar: prague)
    let before = try entries(context).map { "\($0.start) \(String(describing: $0.end)) \($0.project?.name ?? "-")" }

    try SampleData.seedOwnTasks(into: context)

    let projects = try context.fetch(FetchDescriptor<Project>())
    let dataPlatform = try #require(projects.first { $0.name == "Data platform" })
    let webShop = try #require(projects.first { $0.name == "Web shop" })
    #expect(dataPlatform.usesOwnTasks && dataPlatform.trackerAccount == nil)
    #expect(webShop.usesOwnTasks && webShop.trackerAccount != nil)
    #expect(projects.filter(\.usesOwnTasks).count == 2)

    let open = try OwnTaskList(in: context, filter: .open, search: "", now: friday, calendar: prague)
    let done = try OwnTaskList(in: context, filter: .done, search: "", now: friday, calendar: prague)
    #expect(titles(open) == [
        "Update the footer links", "Retry the nightly import", "Tidy the import dashboards",
        "Write up the warehouse schema",
    ])
    #expect(done.rows.map { $0.task.reference } == ["GLX-97"])
    #expect(open.rows.first?.time.total == 0)

    let links = try ModelContext(context.container).fetch(FetchDescriptor<IssueLink>())
        .filter { $0.trackerKind == .ownTasks }
    #expect(links.count == 6)
    #expect(links.allSatisfy { $0.entry?.project?.name == "Data platform" })
    #expect(try entries(context).map { "\($0.start) \(String(describing: $0.end)) \($0.project?.name ?? "-")" }
        == before)
}
