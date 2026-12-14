@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// MARK: - The rule

@Test(arguments: IssueOwnerKind.allCases)
func `an issue from the project's own tracker account is linked`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)

    try owner.link(setup.acm412, from: setup.acmeJira)

    let link = try #require(owner.issueLink)
    #expect(link.issue == setup.acm412)
    #expect(link.trackerAccount === setup.acmeJira)
    #expect(link.trackerKind == .jira)
}

@Test(arguments: IssueOwnerKind.allCases)
func `an issue from another tracker account is refused on a project with an account`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)

    #expect(throws: IssueLinkError.notFromProjectTracker) { try owner.link(setup.glx88, from: setup.globexJira) }
    #expect(owner.issueLink == nil)
}

@Test(arguments: IssueOwnerKind.allCases)
func `an issue typed by hand is refused on a project with an account`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)

    #expect(throws: IssueLinkError.notFromProjectTracker) { try owner.link(setup.typed, from: nil) }
    // Even one that looks like it came from the project's tracker.
    #expect(throws: IssueLinkError.notFromProjectTracker) { try owner.link(setup.acm412, from: nil) }
    #expect(owner.issueLink == nil)
}

@Test(arguments: IssueOwnerKind.allCases)
func `an issue typed by hand is linked with no project or on a project without an account`(
    kind: IssueOwnerKind,
) throws {
    let setup = IssueLinkSetup()
    let loose = try setup.owner(kind, on: nil)
    let onMobile = try setup.owner(kind, on: setup.mobileApp)

    try loose.link(setup.typed, from: nil)
    try onMobile.link(setup.typedToo, from: nil)

    #expect(loose.issueLink?.issue == setup.typed)
    #expect(onMobile.issueLink?.issue == setup.typedToo)
    #expect(loose.issueLink?.trackerAccount == nil)
    #expect(onMobile.issueLink?.trackerKind == nil)
}

@Test(arguments: IssueOwnerKind.allCases)
func `an account's issue is refused with no project or on a project without an account`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let loose = try setup.owner(kind, on: nil)
    let onMobile = try setup.owner(kind, on: setup.mobileApp)

    #expect(throws: IssueLinkError.noProjectTracker) { try loose.link(setup.acm412, from: setup.acmeJira) }
    #expect(throws: IssueLinkError.noProjectTracker) { try onMobile.link(setup.acm412, from: setup.acmeJira) }
    #expect(loose.issueLink == nil)
    #expect(onMobile.issueLink == nil)
}

@Test(arguments: IssueOwnerKind.allCases)
func `the project's tracker scope is never checked`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)

    // GLX-88 is outside the scope ACM, but comes from the project's own account.
    try owner.link(setup.glx88, from: setup.acmeJira)
    #expect(owner.issueLink?.key == "GLX-88")

    setup.webShop.trackerScope = nil
    try owner.link(setup.acm415, from: setup.acmeJira)
    #expect(owner.issueLink?.key == "ACM-415")
}

@Test func `the rule compares accounts by identity, not by address or name`() {
    let setup = IssueLinkSetup()
    let twin = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")

    #expect(throws: IssueLinkError.notFromProjectTracker) {
        try IssueLink.checkLinkable(setup.acm412, from: twin, for: setup.webShop)
    }
    #expect(throws: Never.self) { try IssueLink.checkLinkable(setup.acm412, from: setup.acmeJira, for: setup.webShop) }
}

// MARK: - The tracker kind

/// A Trello issue, which no Jira account may give.
private let trelloCard = DontBurnCore.Issue(
    trackerKind: .trello, key: "a1B2c3D4", title: "Launch banner copy",
    webAddress: URL(string: "https://trello.example/c/a1B2c3D4"),
)

@Test(arguments: IssueOwnerKind.allCases)
func `an issue typed by hand is refused with the project's own account, and the old link stays`(
    kind: IssueOwnerKind,
) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)
    try owner.link(setup.acm412, from: setup.acmeJira)
    let earlier = try #require(owner.issueLink)

    #expect(throws: IssueLinkError.trackerKindMismatch) { try owner.link(setup.typed, from: setup.acmeJira) }

    #expect(owner.issueLink === earlier)
    #expect(earlier.issue == setup.acm412)
    #expect(earlier.trackerAccount === setup.acmeJira)
}

@Test(arguments: IssueOwnerKind.allCases)
func `a Trello issue is refused with the project's Jira account, and the old link stays`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)
    try owner.link(setup.acm412, from: setup.acmeJira)
    let earlier = try #require(owner.issueLink)

    #expect(throws: IssueLinkError.trackerKindMismatch) { try owner.link(trelloCard, from: setup.acmeJira) }

    #expect(owner.issueLink === earlier)
    #expect(earlier.issue == setup.acm412)
}

@Test(arguments: IssueOwnerKind.allCases)
func `a tracker's issue with no account is refused with no project or none on the project, and the old link stays`(
    kind: IssueOwnerKind,
) throws {
    let setup = IssueLinkSetup()
    let loose = try setup.owner(kind, on: nil)
    let onMobile = try setup.owner(kind, on: setup.mobileApp)
    try loose.link(setup.typed, from: nil)
    try onMobile.link(setup.typedToo, from: nil)
    let earlier = try [#require(loose.issueLink), #require(onMobile.issueLink)]

    #expect(throws: IssueLinkError.trackerKindMismatch) { try loose.link(setup.acm412, from: nil) }
    #expect(throws: IssueLinkError.trackerKindMismatch) { try onMobile.link(setup.acm412, from: nil) }
    #expect(throws: IssueLinkError.trackerKindMismatch) { try onMobile.link(trelloCard, from: nil) }

    #expect(loose.issueLink === earlier[0])
    #expect(onMobile.issueLink === earlier[1])
    #expect(earlier.map(\.issue) == [setup.typed, setup.typedToo])
}

@Test(arguments: IssueOwnerKind.allCases)
func `a fitting kind is still linked: typed by hand with no account, Jira with the project's Jira account`(
    kind: IssueOwnerKind,
) throws {
    let setup = IssueLinkSetup()
    let loose = try setup.owner(kind, on: nil)
    let onMobile = try setup.owner(kind, on: setup.mobileApp)
    let onWebShop = try setup.owner(kind, on: setup.webShop)

    try loose.link(setup.typed, from: nil)
    try onMobile.link(setup.typedToo, from: nil)
    try onWebShop.link(setup.acm415, from: setup.acmeJira)

    #expect(loose.issueLink?.issue == setup.typed)
    #expect(onMobile.issueLink?.issue == setup.typedToo)
    #expect(onWebShop.issueLink?.issue == setup.acm415)
    #expect(onWebShop.issueLink?.trackerKind == .jira)
}

@Test(arguments: IssueOwnerKind.allCases)
func `a Trello issue is linked with the project's own Trello account`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let board = TrackerAccount(kind: .trello, baseAddress: "https://trello.example", displayName: "Acme Trello")
    setup.mobileApp.trackerAccount = board
    let owner = try setup.owner(kind, on: setup.mobileApp)

    #expect(throws: IssueLinkError.trackerKindMismatch) { try owner.link(setup.acm412, from: board) }
    try owner.link(trelloCard, from: board)

    #expect(owner.issueLink?.trackerKind == .trello)
    #expect(owner.issueLink?.trackerAccount === board)
}

@Test func `the account is checked before the tracker kind`() {
    let setup = IssueLinkSetup()

    // Another account and the wrong kind: the account answers.
    #expect(throws: IssueLinkError.notFromProjectTracker) {
        try IssueLink.checkLinkable(trelloCard, from: setup.globexJira, for: setup.webShop)
    }
    // No account where the project has one, with a kind that needs one.
    #expect(throws: IssueLinkError.notFromProjectTracker) {
        try IssueLink.checkLinkable(setup.acm412, from: nil, for: setup.webShop)
    }
    // An account where the project has none, with no kind.
    #expect(throws: IssueLinkError.noProjectTracker) {
        try IssueLink.checkLinkable(setup.typed, from: setup.acmeJira, for: setup.mobileApp)
    }
    #expect(throws: IssueLinkError.noProjectTracker) {
        try IssueLink.checkLinkable(trelloCard, from: setup.acmeJira, for: nil)
    }
}

// MARK: - Changing a link

@Test(arguments: IssueOwnerKind.allCases)
func `a refused issue leaves the earlier link as it was`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)
    try owner.link(setup.acm412, from: setup.acmeJira)
    let earlier = try #require(owner.issueLink)
    let earlierID = earlier.id

    #expect(throws: IssueLinkError.notFromProjectTracker) { try owner.link(setup.glx88, from: setup.globexJira) }
    #expect(throws: IssueLinkError.notFromProjectTracker) { try owner.link(setup.typed, from: nil) }

    #expect(owner.issueLink === earlier)
    #expect(earlier.id == earlierID)
    #expect(earlier.issue == setup.acm412)
    #expect(earlier.trackerAccount === setup.acmeJira)
}

@Test(arguments: IssueOwnerKind.allCases)
func `linking another issue keeps the same link and takes the new issue's fields`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)
    try owner.link(setup.acm412, from: setup.acmeJira)
    let link = try #require(owner.issueLink)
    let id = link.id

    try owner.link(setup.acm415, from: setup.acmeJira)

    #expect(owner.issueLink === link)
    #expect(link.id == id)
    #expect(link.key == "ACM-415")
    #expect(link.title == setup.acm415.title)
    #expect(link.webAddress == "https://acme.example/browse/ACM-415")
}

@Test(arguments: IssueOwnerKind.allCases)
func `an issue typed by hand replaces another in the same link and drops its address`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.mobileApp)
    let first = DontBurnCore.Issue(
        trackerKind: nil, key: "ACM-1", title: "First", webAddress: URL(string: "https://acme.example/ACM-1"),
    )
    try owner.link(first, from: nil)
    let link = try #require(owner.issueLink)

    try owner.link(setup.typed, from: nil)

    #expect(owner.issueLink === link)
    #expect(link.issue == setup.typed)
    #expect(link.webAddress == nil)
}

@Test(arguments: IssueOwnerKind.allCases)
func `linking nil clears the link even on a project with an account, and with none it does nothing`(
    kind: IssueOwnerKind,
) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)
    let empty = try setup.owner(kind, on: nil)
    try owner.link(setup.acm412, from: setup.acmeJira)

    try owner.link(nil, from: nil)
    try empty.link(nil, from: setup.acmeJira)

    #expect(owner.issueLink == nil)
    #expect(empty.issueLink == nil)
}

@Test(arguments: IssueOwnerKind.allCases)
func `a later change of project keeps the link it was given`(kind: IssueOwnerKind) throws {
    let setup = IssueLinkSetup()
    let owner = try setup.owner(kind, on: setup.webShop)
    try owner.link(setup.acm412, from: setup.acmeJira)

    try owner.assign(setup.mobileApp)
    setup.webShop.trackerAccount = nil

    #expect(owner.issueLink?.key == "ACM-412")
    #expect(owner.issueLink?.trackerAccount === setup.acmeJira)
}

@Test func `a link reads back the issue it was given, and an unknown stored kind reads as typed by hand`() throws {
    let setup = IssueLinkSetup()
    let block = try setup.owner(.block, on: setup.webShop)
    try block.link(setup.acm412, from: setup.acmeJira)
    let link = try #require(block.issueLink)

    #expect(link.issue == setup.acm412)
    link.trackerKindRaw = "asana"
    #expect(link.trackerKind == nil)
    #expect(link.issue.trackerKind == nil)
    #expect(link.issue.key == "ACM-412")
    #expect(link.issue.title == setup.acm412.title)
    link.trackerKindRaw = nil
    #expect(link.trackerKind == nil)
    #expect(link.issue.trackerKind == nil)
}

// MARK: - Without a tracker

@Test func `a new project, block and entry start with no tracker account, scope or issue`() {
    let acme = Workspace(name: "Acme", color: .teal)
    let project = Project(name: "Mobile app", workspace: acme)
    let block = TimeBlock(workspace: acme, plannedStart: nine, plannedMinutes: 60)
    let entry = TimeEntry(workspace: acme, start: nine, end: nil)

    #expect(project.trackerAccount == nil)
    #expect(project.trackerScope == nil)
    #expect(block.issueLink == nil)
    #expect(entry.issueLink == nil)
}

@Test func `the timer runs blocks with or without a tracker and never asks for an issue`() throws {
    let desk = try Desk()
    let mobileApp = Project(name: "Mobile app", workspace: desk.acme)
    let webShop = Project(name: "Web shop", workspace: desk.acme)
    let account = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    webShop.trackerAccount = account
    desk.context.insert(mobileApp)
    desk.context.insert(webShop)
    desk.context.insert(account)

    try desk.engine.start(desk.acme, project: mobileApp, at: nine)
    try desk.engine.switchTo(desk.acme, project: webShop, at: at(30))
    try desk.engine.end(at: at(60))

    #expect(try blocks(desk.context).map { $0.project?.name } == ["Mobile app", "Web shop"])
    #expect(try blocks(desk.context).map(\.state) == [.done, .done])
    #expect(try entries(desk.context).map(\.end) == [at(30), at(60)])
    #expect(try blocks(desk.context).allSatisfy { $0.issueLink == nil })
    #expect(try entries(desk.context).allSatisfy { $0.issueLink == nil })
    #expect(try desk.context.fetchCount(FetchDescriptor<IssueLink>()) == 0)
}
