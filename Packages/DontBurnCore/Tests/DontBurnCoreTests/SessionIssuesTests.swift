@testable import DontBurnCore
import Foundation
import Testing

// The rules of one session's issues, and the tracker's answer about them.
// Keys are the sample ones and titles are invented.

/// The agent's report of `key`, with an invented title and an address on Acme's tracker.
func agentReport(_ key: String, title: String? = nil) throws -> IssueReport {
    try IssueReport(
        key: key, title: title ?? "Invented title for \(key)", address: "https://acme.example/browse/\(key)",
    )
}

/// The issue `key` as the owner chose it by hand.
private func ownersIssue(_ key: String, title: String = "Typed by hand") -> DontBurnCore.Issue {
    DontBurnCore.Issue(trackerKind: nil, key: key, title: title)
}

/// A tracker that can look issues up and answers every lookup with `answer`.
private struct AnsweringTracker: IssueTracking {
    let answer: Result<DontBurnCore.Issue?, IssueTrackerError>
    let capabilities: Set<TrackerCapability> = [.lookUp]

    func checkSignIn() async throws {}

    func scopes() async throws -> [TrackerScope] {
        []
    }

    func myIssues() async throws -> [DontBurnCore.Issue] {
        []
    }

    func search(_: String) async throws -> [DontBurnCore.Issue] {
        []
    }

    func issue(for _: String) async throws -> DontBurnCore.Issue? {
        try answer.get()
    }
}

// MARK: - Reports

@Test func `with no report a session has no issue, current or earlier`() {
    let issues = SessionIssues()

    #expect(issues.current == nil)
    #expect(issues.earlier.isEmpty)
    #expect(issues.isEmpty)
    #expect(!issues.currentReplacedOwnersChoice)
}

@Test func `a report becomes the current issue, set by the agent, with the text it gave`() throws {
    var issues = SessionIssues()
    try issues.take(agentReport("ACM-412"))

    let current = try #require(issues.current)
    #expect(current.key == "ACM-412")
    #expect(current.title == "Invented title for ACM-412")
    #expect(current.address == URL(string: "https://acme.example/browse/ACM-412"))
    #expect(current.origin == .agent)
    #expect(!current.isNotFound)
    #expect(issues.earlier.isEmpty)
    #expect(!issues.isEmpty)
}

@Test func `a new report makes the new issue current and moves the old one to the front of the earlier list`() throws {
    var issues = SessionIssues()
    for key in ["ACM-412", "ACM-415", "ACM-398"] {
        try issues.take(agentReport(key))
    }

    #expect(issues.current?.key == "ACM-398")
    #expect(issues.earlier.map(\.key) == ["ACM-415", "ACM-412"])
}

@Test func `an issue reported again leaves the earlier list, so no key is there twice`() throws {
    var issues = SessionIssues()
    for key in ["ACM-412", "ACM-415", "ACM-398", "ACM-412"] {
        try issues.take(agentReport(key))
    }

    #expect(issues.current?.key == "ACM-412")
    #expect(issues.earlier.map(\.key) == ["ACM-398", "ACM-415"])
}

@Test func `keys are compared exactly, so a key in another case is another issue`() throws {
    var issues = SessionIssues()
    try issues.take(agentReport("ACM-412"))
    try issues.take(agentReport("acm-412"))

    #expect(issues.current?.key == "acm-412")
    #expect(issues.earlier.map(\.key) == ["ACM-412"])
}

@Test func `the agent's report of its own current key takes the new text and leaves the earlier list`() throws {
    var issues = SessionIssues()
    try issues.take(agentReport("ACM-415"))
    try issues.take(agentReport("ACM-412"))
    try issues.take(IssueReport(key: "ACM-412", title: "A newer invented title"))

    #expect(issues.current == SessionIssue(key: "ACM-412", title: "A newer invented title", origin: .agent))
    #expect(issues.earlier.map(\.key) == ["ACM-415"])
}

@Test func `the earlier list keeps the ten newest issues`() throws {
    var issues = SessionIssues()
    for number in 1 ... 13 {
        try issues.take(agentReport("ACM-\(number)"))
    }

    #expect(SessionIssues.earlierLimit == 10)
    #expect(issues.current?.key == "ACM-13")
    #expect(issues.earlier.map(\.key) == (3 ... 12).reversed().map { "ACM-\($0)" })
}

// MARK: - The owner's choice

@Test func `the owner's choice becomes current, set by the owner, and the agent's issue goes earlier`() throws {
    var issues = SessionIssues()
    try issues.take(agentReport("ACM-412"))
    issues.choose(SampleData.issues[1])

    #expect(issues.current == SessionIssue(
        key: "ACM-415", title: SampleData.issues[1].title, address: SampleData.issues[1].webAddress, origin: .owner,
    ))
    #expect(issues.earlier.map(\.key) == ["ACM-412"])
    #expect(!issues.currentReplacedOwnersChoice)
}

@Test func `a report of the issue the owner chose changes nothing`() throws {
    var issues = SessionIssues()
    try issues.take(agentReport("ACM-415"))
    issues.choose(ownersIssue("ACM-412"))
    let chosen = issues

    try issues.take(agentReport("ACM-412", title: "The agent's invented title"))

    #expect(issues == chosen)
    #expect(issues.current?.origin == .owner)
    #expect(issues.current?.title == "Typed by hand")
}

@Test func `a report of another issue replaces the owner's choice and says so, until the next change`() throws {
    var issues = SessionIssues()
    issues.choose(ownersIssue("ACM-412"))
    try issues.take(agentReport("ACM-415"))

    #expect(issues.current?.key == "ACM-415")
    #expect(issues.current?.origin == .agent)
    #expect(issues.earlier.map(\.key) == ["ACM-412"])
    #expect(issues.earlier.first?.origin == .owner)
    #expect(issues.currentReplacedOwnersChoice)

    try issues.take(agentReport("ACM-398"))
    #expect(!issues.currentReplacedOwnersChoice)
}

@Test func `a report that replaces the agent's own issue does not say it replaced the owner's`() throws {
    var issues = SessionIssues()
    try issues.take(agentReport("ACM-412"))
    try issues.take(agentReport("ACM-415"))

    #expect(!issues.currentReplacedOwnersChoice)
}

// MARK: - Clearing

@Test func `clear leaves no current issue and moves it to the front of the earlier list`() throws {
    var issues = SessionIssues()
    try issues.take(agentReport("ACM-412"))
    try issues.take(agentReport("ACM-415"))
    issues.clear()

    #expect(issues.current == nil)
    #expect(issues.earlier.map(\.key) == ["ACM-415", "ACM-412"])
    #expect(!issues.isEmpty)
}

@Test func `clear without a current issue changes nothing, and clear ends the mark of a replaced choice`() throws {
    var empty = SessionIssues()
    empty.clear()
    #expect(empty == SessionIssues())

    var replaced = SessionIssues()
    replaced.choose(ownersIssue("ACM-412"))
    try replaced.take(agentReport("ACM-415"))
    replaced.clear()
    #expect(!replaced.currentReplacedOwnersChoice)
}

// MARK: - The tracker's answer

@Test func `a key the tracker finds takes the tracker's title and address`() async {
    let reported = SessionIssue(
        key: "ACM-412", title: "Invented title", address: URL(string: "https://acme.example/made-up"), origin: .agent,
    )
    let answer = await reported.lookedUp(in: SampleIssueTracker())

    #expect(answer == SessionIssue(
        key: "ACM-412", title: SampleData.issues[0].title, address: SampleData.issues[0].webAddress, origin: .agent,
    ))
}

@Test func `a key the tracker does not know keeps the agent's text and is marked not found`() async throws {
    let reported = SessionIssue(key: "ACM-999", title: "Invented title", origin: .agent)
    let answer = try #require(await reported.lookedUp(in: SampleIssueTracker()))

    #expect(answer.isNotFound)
    #expect(answer.key == "ACM-999")
    #expect(answer.title == "Invented title")
    #expect(answer.origin == .agent)
}

@Test func `a tracker that finds the key later takes the not found mark away`() async throws {
    let reported = SessionIssue(key: "ACM-412", title: "Invented title", origin: .agent)
    let notFound = try #require(await reported.lookedUp(in: AnsweringTracker(answer: .success(nil))))
    #expect(notFound.isNotFound)

    let found = try #require(await notFound.lookedUp(in: SampleIssueTracker()))
    #expect(!found.isNotFound)
}

@Test func `a tracker that fails or cannot look issues up changes nothing and marks nothing`() async throws {
    var store = try storeWithAcmeSession()
    try store.apply(acmeReport("ACM-999"), at: HookLine.time(1))
    let reported = try #require(store.sessions.first?.issues?.current)
    let before = store
    let trackers: [any IssueTracking] = [
        AnsweringTracker(answer: .failure(.unsupported(.lookUp))),
        SampleIssueTracker(capabilities: [.listMyIssues, .search, .linkTime, .keepTime]),
        SampleIssueTracker(capabilities: []),
    ]
    for tracker in trackers {
        let answer = await reported.lookedUp(in: tracker)
        #expect(answer == nil)
        // As the column does: only a real answer is handed to the store.
        if let answer {
            store.takeLookUp(answer, for: HookLine.acme)
        }
    }

    #expect(store == before)
}

@Test func `the store takes the answer for the current issue and keeps who set it`() async throws {
    var store = try storeWithAcmeSession()
    store.choose(ownersIssue("ACM-412"), for: HookLine.acme)
    let current = try #require(store.sessions.first?.issues?.current)

    let answer = try #require(await current.lookedUp(in: SampleIssueTracker()))
    store.takeLookUp(answer, for: HookLine.acme)

    let looked = try #require(store.sessions.first?.issues?.current)
    #expect(looked.title == SampleData.issues[0].title)
    #expect(looked.address == SampleData.issues[0].webAddress)
    #expect(looked.origin == .owner)
}

@Test func `an answer that comes after the issue changed, or for no session, changes nothing`() async throws {
    var store = try storeWithAcmeSession()
    try store.apply(acmeReport("ACM-999"), at: HookLine.time(1))
    let asked = try #require(store.sessions.first?.issues?.current)
    let answer = try #require(await asked.lookedUp(in: SampleIssueTracker()))
    try store.apply(acmeReport("ACM-415"), at: HookLine.time(2))
    let before = store

    store.takeLookUp(answer, for: HookLine.acme)
    store.takeLookUp(answer, for: HookLine.globex)

    #expect(store == before)
    #expect(store.sessions.first?.issues?.earlier.first?.isNotFound == false)
}

@Test func `an answer for a session with no issue, or the owner's choice for no session, changes nothing`() throws {
    var store = try storeWithAcmeSession()
    let before = store

    store.takeLookUp(SessionIssue(key: "ACM-412", origin: .agent), for: HookLine.acme)
    store.choose(ownersIssue("ACM-412"), for: HookLine.globex)

    #expect(store == before)
}

/// A store with the Acme session of process 30002, started at +0.
private func storeWithAcmeSession() throws -> SessionStore {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    return replay.store
}

/// The tool's report of `key` for the Acme session of process 30002.
private func acmeReport(_ key: String) throws -> HookEvent {
    try HookEvent(issue: agentReport(key), sessionID: HookLine.acme, processID: 30002)
}
