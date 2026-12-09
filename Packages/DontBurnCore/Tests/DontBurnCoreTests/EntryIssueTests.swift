@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #109 in the entry editor: an entry's issue when it is added, changed,
// moved, split, or belongs to a project whose time is no longer tracked. It
// is an hour after nine unless a test says otherwise.

private let now = at(60)

private func editor(_ desk: IssueDesk) -> EntryEditor {
    EntryEditor(context: desk.context)
}

@Test func `an entry added with an issue keeps it as typed by hand, since it names no project`() throws {
    let desk = try IssueDesk()
    let draft = EntryDraft(start: at(0), end: at(30), workspace: desk.desk.acme, issue: issue412)

    let entry = try editor(desk).add(draft, at: now)

    #expect(entry.project == nil)
    #expect(entry.issueLink?.issue == DontBurnCore.Issue(
        trackerKind: nil, key: "ACM-412", title: issue412.title, webAddress: issue412.webAddress,
    ))
    #expect(entry.issueLink?.trackerAccount == nil)
    #expect(EntryDraft(entry, now: now).issue == entry.issueLink?.issue)
}

@Test func `an issue given to an entry of a project on a tracker is linked from that tracker`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: nil)
    var draft = EntryDraft(entry, now: now)
    draft.issue = typed413

    try editor(desk).update(entry, to: draft, at: now)

    #expect(entry.issueLink?.issue == DontBurnCore.Issue(trackerKind: .jira, key: "ACM-413", title: ""))
    #expect(entry.issueLink?.trackerAccount === desk.jira)
}

@Test func `a change that leaves the issue as it was keeps its link as it was`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: issue412)
    let link = try #require(entry.issueLink)
    var draft = EntryDraft(entry, now: now)
    draft.note = "Redirect fix"
    draft.end = at(40)

    try editor(desk).update(entry, to: draft, at: now)

    #expect(entry.issueLink === link)
    #expect(entry.issueLink?.issue == issue412)
    #expect(entry.issueLink?.trackerAccount === desk.jira)
    #expect(entry.end == at(40))
}

@Test func `an entry moved to another workspace loses its project and keeps its issue as typed by hand`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: issue412)
    var draft = EntryDraft(entry, now: now)
    draft.workspace = desk.desk.globex

    try editor(desk).update(entry, to: draft, at: now)

    #expect(entry.workspace === desk.desk.globex)
    #expect(entry.project == nil)
    #expect(entry.issueLink?.issue == DontBurnCore.Issue(
        trackerKind: nil, key: "ACM-412", title: issue412.title, webAddress: issue412.webAddress,
    ))
    #expect(entry.issueLink?.trackerAccount == nil)
}

@Test func `a draft keeps its entry's project in the same workspace, and none in another or for a new entry`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: issue412)
    var draft = EntryDraft(entry, now: now)

    #expect(!draft.movesWorkspace(of: entry))
    #expect(draft.project(savedOver: entry) === desk.webShop)
    draft.workspace = desk.desk.globex
    #expect(draft.movesWorkspace(of: entry))
    #expect(draft.project(savedOver: entry) == nil)
    let fresh = EntryDraft(start: at(0), end: at(30), workspace: desk.desk.acme)
    #expect(fresh.project(savedOver: nil) == nil)
}

@Test func `taking an entry's issue off deletes its link`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: issue412)
    var draft = EntryDraft(entry, now: now)
    draft.issue = nil

    try editor(desk).update(entry, to: draft, at: now)

    #expect(entry.issueLink == nil)
    #expect(try linkCount(desk.context) == 0)
}

@Test func `an entry of the running block takes a new note but no change of its issue`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    let running = try #require(try entries(desk.context).first)
    var draft = EntryDraft(running, now: at(10))
    draft.issue = issue415

    #expect(throws: EntryChangeError.runningBlock) {
        try editor(desk).update(running, to: draft, at: at(10))
    }
    draft.issue = nil
    #expect(throws: EntryChangeError.runningBlock) {
        try editor(desk).update(running, to: draft, at: at(10))
    }
    draft.issue = issue412
    draft.note = "Redirect fix"
    try editor(desk).update(running, to: draft, at: at(10))

    #expect(running.note == "Redirect fix")
    #expect(running.issueLink?.issue == issue412)
}

@Test func `a split gives both halves the issue as it was linked, each in a link of its own`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: issue412)

    let rest = try editor(desk).split(entry, at: at(10), now: now, calendar: prague)

    #expect(entry.issueLink?.issue == issue412)
    #expect(rest.issueLink?.issue == issue412)
    #expect(rest.issueLink?.trackerAccount === desk.jira)
    #expect(rest.issueLink !== entry.issueLink)
    #expect(try linkCount(desk.context) == 2)
}

@Test func `a split of an entry with no issue gives neither half one`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: nil)

    let rest = try editor(desk).split(entry, at: at(10), now: now, calendar: prague)

    #expect(entry.issueLink == nil)
    #expect(rest.issueLink == nil)
}

// MARK: - A project whose time is no longer tracked

@Test func `for an untracked project an entry refuses a new issue and keeps its own when other fields change`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: issue412)
    try desk.untrackWebShop()
    var draft = EntryDraft(entry, now: now)
    draft.issue = issue415

    #expect(throws: IssueLinkError.notTimeTracked) {
        try editor(desk).update(entry, to: draft, at: now)
    }
    #expect(entry.issueLink?.issue == issue412)
    #expect(entry.end == at(30))

    draft.issue = issue412
    draft.end = at(40)
    try editor(desk).update(entry, to: draft, at: now)
    #expect(entry.issueLink?.issue == issue412)
    #expect(entry.end == at(40))
}

@Test func `for an untracked project an entry's issue can be taken off`() throws {
    let desk = try IssueDesk()
    let entry = try desk.webShopEntry(0, 30, on: issue412)
    try desk.untrackWebShop()
    var draft = EntryDraft(entry, now: now)
    draft.issue = nil

    try editor(desk).update(entry, to: draft, at: now)

    #expect(entry.issueLink == nil)
    #expect(entry.project === desk.webShop)
}
