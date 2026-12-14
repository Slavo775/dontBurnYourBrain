@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #109: which issue a block or an entry may name, the issues its pickers
// offer, the one the custom block opens on, and what the panel offers.

// MARK: - What a project takes

@Test func `a key alone for a project on Jira becomes a Jira issue of its account, with title and address`() throws {
    let desk = try IssueDesk()
    let address = URL(string: "https://acme.example/browse/ACM-500")
    let typed = DontBurnCore.Issue(trackerKind: nil, key: "ACM-500", title: "Typed", webAddress: address)

    let linked = try #require(typed.linkable(for: desk.webShop))

    #expect(linked.issue == DontBurnCore.Issue(
        trackerKind: .jira, key: "ACM-500", title: "Typed", webAddress: typed.webAddress,
    ))
    #expect(linked.account === desk.jira)
    #expect(issue412.linkable(for: desk.webShop)?.issue == issue412)
}

@Test(arguments: [false, true])
func `with no project, or a project without a tracker, an issue stays as typed by hand`(hasProject: Bool) throws {
    let desk = try IssueDesk()
    let project = hasProject ? desk.mobileApp : nil

    let linked = try #require(issue412.linkable(for: project))

    #expect(linked.issue == DontBurnCore.Issue(
        trackerKind: nil, key: "ACM-412", title: issue412.title, webAddress: issue412.webAddress,
    ))
    #expect(linked.account == nil)
}

@Test func `an issue of another tracker kind cannot be linked to a project on Jira`() throws {
    let desk = try IssueDesk()

    #expect(card31.linkable(for: desk.webShop) == nil)
}

@Test func `an issue is offered for no project or a tracked one, and never linked to an untracked one`() throws {
    let desk = try IssueDesk()

    #expect(DontBurnCore.Issue.isOffered(for: nil))
    #expect(DontBurnCore.Issue.isOffered(for: desk.webShop))
    #expect(DontBurnCore.Issue.isOffered(for: desk.mobileApp))
    #expect(!DontBurnCore.Issue.isOffered(for: desk.reading))
    #expect(typed413.linkable(for: desk.reading) == nil)
}

// MARK: - The recent issues of a project

@Test func `a project's recent issues come newest first, each key once, up to the limit`() throws {
    let desk = try IssueDesk()
    try desk.webShopEntry(0, 10, on: issue412)
    try desk.webShopEntry(10, 20, on: issue415)
    try desk.webShopEntry(20, 30, on: nil)
    try desk.webShopEntry(30, 40, on: issue412)
    try desk.webShopEntry(40, 50, on: issue398)

    #expect(desk.webShop.recentIssues().map(\.key) == ["ACM-398", "ACM-412", "ACM-415"])
    #expect(desk.webShop.recentIssues(limit: 2).map(\.key) == ["ACM-398", "ACM-412"])
}

@Test func `a recent key whose latest entry has no title is named as its latest entry with a title names it`() throws {
    let desk = try IssueDesk()
    let renamed = DontBurnCore.Issue(
        trackerKind: .jira, key: issue412.key, title: "Checkout loops", webAddress: issue412.webAddress,
    )
    try desk.webShopEntry(0, 10, on: issue412)
    try desk.webShopEntry(10, 20, on: renamed)
    try desk.webShopEntry(20, 30, on: issue415)
    // Linked by its key alone, as a meeting's calendar issue is.
    try desk.webShopEntry(30, 40, on: DontBurnCore.Issue(trackerKind: nil, key: issue412.key, title: ""))

    #expect(desk.webShop.recentIssues().map(\.key) == ["ACM-412", "ACM-415"])
    #expect(desk.webShop.recentIssues().map(\.title) == ["Checkout loops", issue415.title])
    #expect(desk.webShop.recentIssues().first?.webAddress == issue412.webAddress)
    #expect(desk.webShop.recentIssues(limit: 1).map(\.title) == ["Checkout loops"])
    #expect(desk.webShop.titledIssue(key: issue412.key) == renamed)
}

@Test func `a key no entry of the project names with a title stays a key alone`() throws {
    let desk = try IssueDesk()
    try desk.webShopEntry(0, 10, on: typed413)

    #expect(desk.webShop.recentIssues().map(\.key) == [typed413.key])
    #expect(desk.webShop.recentIssues().map(\.title) == [""])
    #expect(desk.webShop.titledIssue(key: typed413.key) == nil)
    #expect(desk.webShop.titledIssue(key: "ACM-999") == nil)
}

@Test func `a project whose time is no longer tracked offers no recent issues`() throws {
    let desk = try IssueDesk()
    try desk.webShopEntry(0, 10, on: issue412)

    try desk.untrackWebShop()

    #expect(desk.webShop.recentIssues().isEmpty)
}

// MARK: - The sessions' issues

/// A Web shop session of these tests: its identifier, its group, and the key its owner chose, or none.
private struct WebShopSession: Sendable, CustomTestStringConvertible {
    let id: String
    let group: SessionGroup
    let key: String?

    init(_ id: String, _ group: SessionGroup, _ key: String?) {
        self.id = id
        self.group = group
        self.key = key
    }

    var testDescription: String {
        "\(id) \(group) \(key ?? "-")"
    }
}

/// A session desk with `sessions` in Web shop's folder, added in order.
private func webShopSessions(_ sessions: [WebShopSession]) throws -> SessionDesk {
    var desk = SessionDesk()
    for (index, session) in sessions.enumerated() {
        try desk.add(session.id, session.group, at: Double(index))
        if let key = session.key {
            desk.replay.store.choose(DontBurnCore.Issue(trackerKind: nil, key: key, title: ""), for: session.id)
        }
    }
    return desk
}

@Test func `a project's session issues are those of its sessions that wait or work, each key once, in order`() throws {
    var desk = try webShopSessions([
        WebShopSession("waits", .needsYou, "ACM-412"), WebShopSession("works", .working, "ACM-415"),
        WebShopSession("idle", .idle, "ACM-398"), WebShopSession("again", .working, "ACM-412"),
        WebShopSession("none", .working, nil),
    ])
    try desk.add("mobile", .working, at: 9, in: "/code/acme-mobile")
    desk.replay.store.choose(typed413, for: "mobile")
    let webShop = try #require(desk.projects["/code/acme-web"])

    let issues = webShop.sessionIssues(of: desk.replay.store.sessions, at: HookLine.time(10)) {
        desk.projects[$0.folder]
    }

    #expect(issues.map(\.key) == ["ACM-412", "ACM-415"])
}

@Test(arguments: [
    ([WebShopSession("waits", .needsYou, "ACM-412"), WebShopSession("idle", .idle, "ACM-398")], "ACM-412"),
    ([WebShopSession("works", .working, "ACM-415")], "ACM-415"),
    ([WebShopSession("waits", .needsYou, "ACM-412"), WebShopSession("works", .working, "ACM-415")], nil),
    ([WebShopSession("waits", .needsYou, "ACM-412"), WebShopSession("works", .working, nil)], nil),
    ([WebShopSession("works", .working, nil)], nil),
    ([WebShopSession("idle", .idle, "ACM-398")], nil),
] as [([WebShopSession], String?)])
private func `the custom block opens on the issue of the project's one session that waits or works, else none`(
    sessions: [WebShopSession], key: String?,
) throws {
    let desk = try webShopSessions(sessions)
    let webShop = try #require(desk.projects["/code/acme-web"])

    let opening = webShop.openingIssue(among: desk.replay.store.sessions, at: HookLine.time(10)) {
        desk.projects[$0.folder]
    }

    #expect(opening?.key == key)
}

@Test func `a project whose time is not tracked opens on no issue, even with one session that works`() throws {
    var desk = SessionDesk()
    try desk.add("notes", .working, at: 0, in: "/code/reading-notes")
    desk.replay.store.choose(typed413, for: "notes")
    let reading = try #require(desk.projects["/code/reading-notes"])

    let opening = reading.openingIssue(among: desk.replay.store.sessions, at: HookLine.time(1)) {
        desk.projects[$0.folder]
    }

    #expect(opening == nil)
}

// MARK: - A session issue the tracker does not know

/// Marks the current issue of the session `id`, `ACM-999`, as one the sample tracker does not know, as a lookup does.
private func markNotFound(_ id: String, in desk: inout SessionDesk) async throws {
    let current = try #require(desk.replay.store.sessions.first { $0.id == id }?.issues?.current)
    let answer = try #require(await current.lookedUp(in: SampleIssueTracker()))
    try #require(answer.isNotFound)
    desk.replay.store.takeLookUp(answer, for: id)
}

@Test func `a session issue the tracker does not know is left out of the session issues, the rest stay`(
) async throws {
    var desk = try webShopSessions([
        WebShopSession("waits", .needsYou, "ACM-999"), WebShopSession("works", .working, "ACM-415"),
        WebShopSession("again", .working, "ACM-412"),
    ])
    let webShop = try #require(desk.projects["/code/acme-web"])
    func keys() -> [String] {
        webShop.sessionIssues(of: desk.replay.store.sessions, at: HookLine.time(10)) {
            desk.projects[$0.folder]
        }.map(\.key)
    }
    #expect(keys() == ["ACM-999", "ACM-415", "ACM-412"])

    try await markNotFound("waits", in: &desk)

    #expect(keys() == ["ACM-415", "ACM-412"])
}

@Test(arguments: [
    [WebShopSession("unknown", .working, "ACM-999")],
    [WebShopSession("unknown", .needsYou, "ACM-999"), WebShopSession("works", .working, "ACM-415")],
])
private func `the custom block opens on no issue when a session's issue is not known, and that session still counts`(
    sessions: [WebShopSession],
) async throws {
    var desk = try webShopSessions(sessions)
    let webShop = try #require(desk.projects["/code/acme-web"])
    try await markNotFound("unknown", in: &desk)

    let opening = webShop.openingIssue(among: desk.replay.store.sessions, at: HookLine.time(10)) {
        desk.projects[$0.folder]
    }

    #expect(opening == nil)
}

@Test func `the custom block opens on its one session's issue until the tracker says it knows no such key`(
) async throws {
    var desk = try webShopSessions([WebShopSession("unknown", .working, "ACM-999")])
    let webShop = try #require(desk.projects["/code/acme-web"])
    func opening() -> String? {
        webShop.openingIssue(among: desk.replay.store.sessions, at: HookLine.time(10)) {
            desk.projects[$0.folder]
        }?.key
    }
    #expect(opening() == "ACM-999")

    try await markNotFound("unknown", in: &desk)

    #expect(opening() == nil)
}

// MARK: - The earlier issues of a block's picker

@Test func `a block's earlier issues are the sessions' first, then the recent ones, a key once in the sessions' place`(
) async throws {
    let issues = try IssueDesk()
    try issues.webShopEntry(0, 10, on: issue412)
    try issues.webShopEntry(10, 20, on: issue398)
    var desk = try webShopSessions([
        WebShopSession("works", .working, "ACM-415"), WebShopSession("waits", .needsYou, "ACM-412"),
        WebShopSession("unknown", .working, "ACM-999"),
    ])
    try await markNotFound("unknown", in: &desk)

    let earlier = issues.webShop.earlierIssues(of: desk.replay.store.sessions, at: HookLine.time(10)) {
        $0.folder == "/code/acme-web" ? issues.webShop : nil
    }

    #expect(earlier == [
        DontBurnCore.Issue(trackerKind: nil, key: "ACM-415", title: ""),
        DontBurnCore.Issue(trackerKind: nil, key: "ACM-412", title: ""),
        issue398,
    ])
}

@Test func `a project whose time is not tracked has no earlier issues, even with sessions and entries`() throws {
    let issues = try IssueDesk()
    try issues.webShopEntry(0, 10, on: issue412)
    let desk = try webShopSessions([WebShopSession("works", .working, "ACM-415")])
    func earlier() -> [String] {
        issues.webShop.earlierIssues(of: desk.replay.store.sessions, at: HookLine.time(10)) {
            $0.folder == "/code/acme-web" ? issues.webShop : nil
        }.map(\.key)
    }
    #expect(earlier() == ["ACM-415", "ACM-412"])

    try issues.untrackWebShop()

    #expect(earlier().isEmpty)
}

// MARK: - Whether a form shows the issue

@Test func `a form shows the issue for no project or a tracked one, and for an untracked one only with one`() throws {
    let desk = try IssueDesk()

    for project in [nil, desk.webShop, desk.mobileApp] {
        #expect(DontBurnCore.Issue.isShown(nil, for: project))
        #expect(DontBurnCore.Issue.isShown(issue412, for: project))
    }
    #expect(DontBurnCore.Issue.isShown(issue412, for: desk.reading))
    #expect(!DontBurnCore.Issue.isShown(nil, for: desk.reading))
}

// MARK: - A picker that offers no issue

@MainActor
@Test func `a picker that offers no issue lists only the current issue's lines and ignores typed text`() {
    let tracker = IssuePicker.Tracker(name: "Acme Jira", kind: .jira, adapter: .success(SampleIssueTracker()))
    let picker = IssuePicker(
        title: "Web shop", current: issue412, earlier: [issue415], tracker: tracker, clock: SkippingClock(),
        offersIssues: false,
    )
    let current = ["#current", "open ACM-412", "take ACM-412 off"]

    #expect(picker.lines == current)
    #expect(picker.earlier.isEmpty)
    #expect(picker.tracker == nil)
    picker.text = "ACM-500"
    #expect(picker.lines == current)
    picker.text = "https://acme.example/browse/ACM-501"
    #expect(picker.lines == current)
}

@MainActor
@Test func `a picker that offers no issue and has none says there are no issues`() {
    let picker = IssuePicker(
        title: "Reading", current: nil, earlier: [issue415], tracker: nil, clock: SkippingClock(), offersIssues: false,
    )
    picker.text = "ACM-500"

    #expect(picker.lines == ["no issues"])
}

// MARK: - The panel

@Test func `the panel shows the block's issue, and offers one unless the project's time is not tracked`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: issue412)
    func panel() throws -> CompactPanel {
        let status = try desk.engine.settle(at: at(1))
        return try #require(CompactPanel(status: status, block: desk.engine.runningBlock(), tracked: 0))
    }

    #expect(try panel().issue == issue412)
    #expect(try panel().offersIssue)
    #expect(try panel().showsIssue)
    try desk.untrackWebShop()
    #expect(try panel().issue == issue412)
    #expect(try !panel().offersIssue)
    #expect(try panel().showsIssue)
    try desk.engine.changeIssue(to: nil, at: at(2))
    #expect(try panel().issue == nil)
    #expect(try !panel().offersIssue)
    #expect(try !panel().showsIssue)
}

@Test func `the panel shows the issue line of a tracked block with no issue, to add one`() throws {
    let desk = try IssueDesk()
    try desk.startWebShop(on: nil)

    let status = try desk.engine.settle(at: at(1))
    let panel = try #require(CompactPanel(status: status, block: desk.engine.runningBlock(), tracked: 0))

    #expect(panel.issue == nil)
    #expect(panel.offersIssue)
    #expect(panel.showsIssue)
}

@Test func `the panel offers an issue for a block with no project, and shows none until one is chosen`() throws {
    let desk = try IssueDesk()
    try desk.engine.start(desk.desk.globex, minutes: 30, at: nine)

    let status = try desk.engine.settle(at: at(1))
    let panel = try #require(CompactPanel(status: status, block: desk.engine.runningBlock(), tracked: 0))

    #expect(panel.issue == nil)
    #expect(panel.offersIssue)
    #expect(panel.showsIssue)
}

@Test func `a break with no block shows no issue and offers none`() throws {
    let resting = try #require(IdleBreak(start: nine, end: at(5)))

    let panel = CompactPanel(idleBreak: resting, at: at(1), tracked: 0)

    #expect(panel.issue == nil)
    #expect(!panel.offersIssue)
    #expect(!panel.showsIssue)
}
