@testable import DontBurnCore
import Foundation
import Testing

// A session's issue as the tracker answers about it, the addresses the app
// may open, and the titles it shows. Keys are the sample ones, titles invented.

/// The issue `key` as the agent reported it, with `title` and `address`.
private func reported(_ key: String, title: String? = "Agent's title", address: String? = nil) -> SessionIssue {
    SessionIssue(key: key, title: title, address: address.flatMap { URL(string: $0) }, origin: .agent)
}

/// A store with the Acme session of process 30002, whose agent reported `key` with `title`.
private func storeReporting(_ key: String, title: String = "Agent's title") throws -> SessionStore {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.store.apply(
        HookEvent(issue: IssueReport(key: key, title: title), sessionID: HookLine.acme, processID: 30002),
        at: HookLine.time(1),
    )
    return replay.store
}

private extension SessionStore {
    var acmeIssues: SessionIssues? {
        sessions.first { $0.id == HookLine.acme }?.issues
    }
}

// MARK: - Addresses the app may open

@Test(arguments: [
    ("https://acme.example/browse/ACM-412", true), ("HTTPS://acme.example/browse/ACM-412", true),
    ("http://acme.example/browse/ACM-412", false), ("http://127.0.0.1:8123/c/AcmeWb44", false),
    ("https://dev\(atSign)acme.example/browse/ACM-412", false),
    ("https://dev:secret\(atSign)acme.example/", false),
    ("https:///browse/ACM-412", false), ("file:///code/acme-web", false), ("javascript:alert(1)", false),
])
func `only an https address with a host and no user name is opened in the browser`(text: String, opens: Bool) throws {
    let address = try #require(URL(string: text))
    let issue = DontBurnCore.Issue(trackerKind: .jira, key: "ACM-412", title: "Checkout", webAddress: address)
    let sessionIssue = SessionIssue(key: "ACM-412", address: address, origin: .agent)

    #expect((issue.browserAddress != nil) == opens)
    #expect((sessionIssue.browserAddress != nil) == opens)
    #expect(sessionIssue.browserAddress == issue.browserAddress)
}

@Test func `an issue without an address has none to open, and a session's issue lists as a plain one`() {
    let issue = reported("ACM-413", title: nil)

    #expect(issue.browserAddress == nil)
    #expect(issue.issue == DontBurnCore.Issue(trackerKind: nil, key: "ACM-413", title: ""))
    #expect(reported("GLX-88", address: "https://globex.example/browse/GLX-88").issue.webAddress?.host() ==
        "globex.example")
}

// MARK: - Titles a tracker gives

@Test(arguments: [
    String(repeating: "a", count: 256), "Line\nbreak", "Tab\tinside", "Bell\u{7}", "Right to left \u{202E}override",
    "Isolate \u{2066}text\u{2069}", "Soft\u{AD}hyphen", "Tag \u{E0041}letter", "Line\u{2028}separator",
    "Zero\u{200B}width",
])
func `a tracker's title that is too long, breaks its line or holds an invisible character shows as none`(
    title: String,
) {
    #expect(IssueReport.shownTitle(title) == nil)
}

@Test func `a tracker's title is trimmed, may be 255 characters long, and keeps joiners and accents`() {
    let longest = String(repeating: "a", count: 255)

    #expect(IssueReport.shownTitle("  Checkout redirect loops \n") == "Checkout redirect loops")
    #expect(IssueReport.shownTitle(longest) == longest)
    #expect(IssueReport.shownTitle("Café \u{200D} crème") == "Café \u{200D} crème")
    #expect(IssueReport.shownTitle("   ") == nil)
    #expect(IssueReport.shownTitle("") == nil)
}

// MARK: - The tracker's answer

@Test func `a lookup that is cancelled, or a tracker that cannot tell about the key, gives no answer`() async {
    let cancelled = FailingTracker(error: CancellationError())
    let unsure = UnsureTracker()

    #expect(await reported("ACM-412").lookedUp(in: cancelled) == nil)
    #expect(await reported("ACM-412").lookedUp(in: unsure) == nil)
    #expect(unsure.calls.isEmpty)
}

@Test func `a found answer with a refused or missing title keeps the session's own, and its address`(
) async throws {
    var store = try storeReporting("ACM-450")
    let asked = try #require(store.acmeIssues?.current)
    let tracker = SampleIssueTracker(issues: [
        DontBurnCore.Issue(trackerKind: .jira, key: "ACM-450", title: "Moves \u{202E}the text"),
    ])

    let answer = try #require(await asked.lookedUp(in: tracker))
    #expect(answer.title == nil)
    #expect(answer.address == nil)
    store.takeLookUp(answer, for: HookLine.acme)

    let current = try #require(store.acmeIssues?.current)
    #expect(current.title == "Agent's title")
    #expect(!current.isNotFound)
}

@Test func `a found answer gives the tracker's title and address, and takes the not found mark away`() async throws {
    var store = try storeReporting("ACM-412")
    let asked = try #require(store.acmeIssues?.current)
    try store.takeLookUp(#require(await asked.lookedUp(in: FakeAnswer.nothing)), for: HookLine.acme)
    #expect(store.acmeIssues?.current?.isNotFound == true)

    try store.takeLookUp(#require(await asked.lookedUp(in: SampleIssueTracker())), for: HookLine.acme)

    let current = try #require(store.acmeIssues?.current)
    #expect(!current.isNotFound)
    #expect(current.title == SampleData.issues[0].title)
    #expect(current.address == SampleData.issues[0].webAddress)
    #expect(current.origin == .agent)
}

@Test func `a not found answer only marks the issue, and never takes back a newer title`() async throws {
    var store = try storeReporting("ACM-999", title: "Older title")
    let asked = try #require(store.acmeIssues?.current)
    let answer = try #require(await asked.lookedUp(in: SampleIssueTracker()))
    #expect(answer.isNotFound)
    // The agent reports the same key again, with a newer title, before the answer comes.
    try store.apply(
        HookEvent(
            issue: IssueReport(key: "ACM-999", title: "Newer title", address: "https://acme.example/browse/ACM-999"),
            sessionID: HookLine.acme, processID: 30002,
        ),
        at: HookLine.time(2),
    )

    store.takeLookUp(answer, for: HookLine.acme)

    let current = try #require(store.acmeIssues?.current)
    #expect(current.isNotFound)
    #expect(current.title == "Newer title")
    #expect(current.address == URL(string: "https://acme.example/browse/ACM-999"))
}

/// Trackers with one fixed answer to every lookup.
private enum FakeAnswer {
    /// Knows no issue at all.
    static let nothing = SampleIssueTracker(capabilities: [.lookUp], issues: [])
}

// MARK: - What each adapter may ask about

@Test func `a Jira tracker can tell about a key or an issue's address on its own site, and nothing else`() throws {
    let jira = try acmeJira(FakeJira())

    let known = [
        "ACM-412", "acm-412", " ACM-412\n", "https://acme.example/browse/ACM-412",
        "https://acme.example/jira/software/projects/ACM/boards/1?selectedIssue=ACM-412",
    ]
    let unknown = [
        "#31", "AcmeWb44", "ACM-0", "https://globex.example/browse/GLX-88", "Checkout", "../..", "ACM-1/../x",
        "%2e%2e", "https://acme.example/browse/ACM-1/../../myself",
    ]

    #expect(known.filter { !jira.canLookUp($0) } == [])
    #expect(unknown.filter(jira.canLookUp) == [])
}

@Test func `a Trello tracker can tell about a short link or a card address, and a number only with a board`() throws {
    let withBoard = try TrelloStandInTransport().tracker(board: acmeWebBoard)
    let withoutBoard = try TrelloStandInTransport().tracker()

    for reference in ["AcmeWb44", "https://trello.com/c/AcmeWb44/44-checkout"] {
        #expect(withBoard.canLookUp(reference) && withoutBoard.canLookUp(reference), "\(reference)")
    }
    #expect(withBoard.canLookUp("#44"))
    #expect(!withoutBoard.canLookUp("#44"))
    for reference in ["ACM-412", "../..", "%2e%2e", "Checkout redirect", "https://example.com/c/AcmeWb44"] {
        #expect(!withBoard.canLookUp(reference), "\(reference)")
    }
}

/// Keys an agent may report or the owner may type, which would reach another
/// path if a tracker put them into a request's path as they are.
private let pathTricks = [
    "../..", "ACM-1/../x", "ACM-1/../../myself", "%2e%2e", "%2E%2E/myself", "ACM-1%2F..%2Fx", "./ACM-1", "ACM-1/.",
    "https://acme.example/browse/ACM-1/../../rest/api/3/myself", "https://acme.example/browse/..%2F..%2Fmyself",
    "https://trello.com/c/AcmeWb44/../../members/me", "https://trello.com/c/..%2F..%2Fmembers%2Fme", "#1/../../me",
]

@Test(arguments: pathTricks)
func `a Jira tracker never sends a path a reference made up`(reference: String) async throws {
    let fake = FakeJira([Acme.issuePath("ACM-1"): [.ok(Acme.issue("ACM-1", "Sample"))]])
    let jira = try acmeJira(fake)

    _ = try? await jira.issue(for: reference)
    _ = try? await jira.search(reference)
    _ = await SessionIssue(key: reference, origin: .agent).lookedUp(in: jira)

    #expect(Set(fake.paths).isSubset(of: [Acme.searchPath, Acme.issuePath("ACM-1")]), "\(fake.paths)")
}

@Test(arguments: pathTricks)
func `a Trello tracker never sends a path a reference made up`(reference: String) async throws {
    let standIn = TrelloStandInTransport()
    let trello = try standIn.tracker(board: acmeWebBoard)

    _ = try? await trello.issue(for: reference)
    _ = try? await trello.search(reference)
    _ = await SessionIssue(key: reference, origin: .agent).lookedUp(in: trello)

    #expect(Set(standIn.paths).isSubset(of: [
        "/1/search", "/1/cards/AcmeWb44", "/1/boards/\(acmeWebBoard)/cards",
    ]), "\(standIn.paths)")
}

// MARK: - The owner's choice in the store

@Test func `taking the issue off keeps it first among the earlier ones, and asks nothing of other sessions`() throws {
    var store = try storeReporting("ACM-412")
    store.choose(DontBurnCore.Issue(trackerKind: nil, key: "ACM-415", title: "Typed by hand"), for: HookLine.acme)

    store.clearIssue(of: HookLine.acme)
    let cleared = store
    store.clearIssue(of: HookLine.acme)
    store.clearIssue(of: HookLine.globex)

    #expect(store == cleared)
    #expect(store.acmeIssues?.current == nil)
    #expect(store.acmeIssues?.earlier.map(\.key) == ["ACM-415", "ACM-412"])
    #expect(store.acmeIssues?.earlier.first?.origin == .owner)
}

@Test func `taking off the issue of a session that never had one changes nothing`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    let before = replay.store

    replay.store.clearIssue(of: HookLine.acme)

    #expect(replay.store == before)
    #expect(replay.store.acmeIssues == nil)
}

@Test func `an issue chosen with an empty title has none`() {
    var issues = SessionIssues()
    issues.choose(DontBurnCore.Issue(trackerKind: nil, key: "ACM-500", title: ""))

    #expect(issues.current == SessionIssue(key: "ACM-500", title: nil, origin: .owner))
}

// MARK: - Rows and the sample sessions

@Test func `a session's row carries its current issue and the earlier ones, newest first`() throws {
    var desk = SessionDesk()
    try desk.add(HookLine.acme, .working, at: 0)
    try desk.add(HookLine.globex, .working, at: 0, in: "/code/globex-data")
    for key in ["ACM-398", "ACM-415", "ACM-412"] {
        try desk.replay.store.apply(
            HookEvent(issue: IssueReport(key: key), sessionID: HookLine.acme, processID: 30002), at: HookLine.time(1),
        )
    }

    let rows = desk.list(at: 2).rows

    let acme = try #require(rows.first { $0.id == HookLine.acme })
    #expect(acme.issue?.key == "ACM-412")
    #expect(acme.earlierIssues.map(\.key) == ["ACM-415", "ACM-398"])
    let globex = try #require(rows.first { $0.id == HookLine.globex })
    #expect(globex.issue == nil)
    #expect(globex.earlierIssues.isEmpty)
}

@Test func `the sample sessions carry the issues the screens show, before any tracker was asked`() throws {
    let store = try SessionScenario.list.store(root: URL(filePath: "/code"), now: HookLine.start)
    let issues = store.sessions.map(\.issues)

    #expect(issues.map { $0?.current?.key } == [nil, "ACM-412", "ACM-413", nil, "GLX-88", "#31"])
    #expect(issues.map { $0?.current?.origin } == [nil, .agent, .owner, nil, .agent, .agent])
    #expect(issues.map { $0?.earlier.map(\.key) ?? [] } == [[], ["ACM-436"], ["ACM-412", "ACM-398"], [], [], []])
    #expect(issues.compactMap { $0?.current }.allSatisfy { !$0.isNotFound })
    #expect(issues[2]?.current?.browserAddress == nil)
    #expect(issues[4]?.current?.browserAddress?.host() == "globex.example")
}

@Test(arguments: [("failing", SampleTrackerState.failing), ("loading", .loading)])
func `the sample trackers' state is named by its exact value`(raw: String, state: SampleTrackerState) {
    #expect(SampleTrackerState(rawValue: raw) == state)
}

@Test(arguments: ["", "Failing", "LOADING", "fail", "failing ", "slow"])
func `any other sample trackers' state leaves them answering`(raw: String) {
    #expect(SampleTrackerState(rawValue: raw) == nil)
}

@Test func `the sample Jira finds the issues of others by search and lookup, never as the user's`() async throws {
    let jira = SampleData.tracker(for: .jira)

    #expect(try await jira.myIssues().map(\.key) == ["ACM-412", "ACM-415", "ACM-398"])
    #expect(try await jira.search("payment").map(\.key) == ["ACM-412", "ACM-436", "ACM-441", "ACM-447"])
    #expect(try await jira.issue(for: "acm-447")?.key == "ACM-447")
}
