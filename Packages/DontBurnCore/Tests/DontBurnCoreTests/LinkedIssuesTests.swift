@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #257: how far back an issue picker reads. They count the entries read,
// never the time it took.

/// A year of Web shop entries in a new desk, `perDay` of them a day, each on
/// the issue `named` gives for its number, counted from the latest.
///
/// Each relationship is set once, for all entries: SwiftData takes longer for
/// each entry that joins a long one alone, and a year of them took minutes.
@MainActor
private func yearDesk(perDay: Int = 6, named: (Int) -> DontBurnCore.Issue?) throws -> IssueDesk {
    let desk = try IssueDesk()
    var entries: [TimeEntry] = [], links: [IssueLink] = []
    for number in 0 ..< 365 * perDay {
        let start = -TimeInterval(number) * 24 * 60 / TimeInterval(perDay)
        let entry = TimeEntry(workspace: nil, start: at(start), end: at(start + 10))
        desk.context.insert(entry)
        entries.append(entry)
        if let issue = named(number) {
            let link = IssueLink(issue, from: nil)
            entry.issueLink = link
            links.append(link)
        }
    }
    desk.desk.acme.entries = entries
    desk.webShop.entries = entries
    desk.jira.issueLinks = links
    try desk.context.save()
    return desk
}

private func issue(_ number: Int, title: String = "Work") -> DontBurnCore.Issue {
    DontBurnCore.Issue(trackerKind: .jira, key: "ACM-\(number)", title: title)
}

@MainActor
@Test func `with many issues in use, the first few entries of a year name the ten latest`() throws {
    // A new issue every third entry, so the ten latest lie within the last thirty.
    let desk = try yearDesk { issue(1000 - $0 / 3) }
    var linked = LinkedIssues(of: desk.webShop)

    let recent = linked.recent(limit: 10, includingOwnTasks: true)

    #expect(recent.map(\.key) == (0 ..< 10).map { "ACM-\(1000 - $0)" })
    #expect(linked.entriesRead == 64)
    #expect(desk.webShop.recentIssues() == recent)
}

@MainActor
@Test func `with few issues in use, a list still reads no more than its window of a year`() throws {
    // Three issues in turn, and one that ended long ago.
    let desk = try yearDesk { $0 > 2000 ? issue(9) : issue($0 % 3) }
    var linked = LinkedIssues(of: desk.webShop)

    let recent = linked.recent(limit: 10, includingOwnTasks: true)

    #expect(recent.map(\.key) == ["ACM-0", "ACM-1", "ACM-2"])
    #expect(linked.entriesRead == 64 + 512)
}

@MainActor
@Test func `an issue past the first few entries is still found within the window`() throws {
    let desk = try yearDesk { $0 < 100 ? issue(1) : issue(2) }

    #expect(desk.webShop.recentIssues().map(\.key) == ["ACM-1", "ACM-2"])
}

@MainActor
@Test func `one issue's title is found with a few entries, however old the entry that has it`() throws {
    // Linked by its key alone for most of the year, as a meeting's issue is.
    let desk = try yearDesk { $0 < 2100 ? issue(7, title: "") : issue(7, title: "Weekly") }
    var linked = LinkedIssues(of: desk.webShop)

    let titled = linked.titled(key: "ACM-7")

    #expect(titled == issue(7, title: "Weekly"))
    #expect(linked.entriesRead <= LinkedIssues.titleRead)
    #expect(desk.webShop.recentIssues() == [issue(7, title: "Weekly")])
}

@MainActor
@Test func `entries with no issue are not read, and a project that is not tracked reads nothing`() throws {
    let desk = try yearDesk { $0 % 100 == 0 ? issue($0) : nil }
    var linked = LinkedIssues(of: desk.webShop)

    let recent = linked.recent(limit: 10, includingOwnTasks: true)

    #expect(recent.map(\.key) == (0 ..< 10).map { "ACM-\($0 * 100)" })
    #expect(linked.entriesRead == 22)

    try desk.untrackWebShop()
    var untracked = LinkedIssues(of: desk.webShop)
    let none = untracked.recent(limit: 10, includingOwnTasks: true)
    let noTitle = untracked.titled(key: "ACM-0")

    #expect(none.isEmpty)
    #expect(noTitle == nil)
    #expect(untracked.entriesRead == 0)
}

@MainActor
@Test func `an entry not saved yet is offered as a saved one is`() throws {
    let desk = try IssueDesk()
    try desk.webShopEntry(0, 10, on: issue412)
    let entry = try insert(desk.context, desk.desk.acme, at(20), at(30), project: desk.webShop)
    try entry.link(fitting: issue415)

    #expect(desk.webShop.recentIssues().map(\.key) == ["ACM-415", "ACM-412"])
    #expect(desk.webShop.titledIssue(key: "ACM-415") == issue415)
}

@MainActor
@Test(arguments: [false, true])
func `the entries come from the store, not from those the project holds in memory`(isOneTitle: Bool) throws {
    // A read the store refuses falls back to the entries in memory, and only this test would tell.
    let desk = try IssueDesk()
    try desk.webShopEntry(0, 10, on: issue412)
    #expect(desk.webShop.entries?.count == 1)

    // Saved through another context, so this one's project does not hold it.
    let other = ModelContext(desk.desk.container)
    let webShop = try #require(try other.fetch(FetchDescriptor<Project>()).first { $0.id == desk.webShop.id })
    let entry = try insert(other, webShop.workspace, at(20), at(30), project: webShop)
    try entry.link(fitting: issue415)
    try other.save()
    #expect(desk.webShop.entries?.count == 1)

    if isOneTitle {
        #expect(desk.webShop.titledIssue(key: "ACM-415") == issue415)
    } else {
        #expect(desk.webShop.recentIssues().map(\.key) == ["ACM-415", "ACM-412"])
    }
}
