@testable import DontBurnCore
import Foundation
import Testing

// Card #213: agent time without an issue is kept under a summary of the
// work: the sentence the agent reported with `dontburn-hook topic`, else what
// its git branch says, else none. Only for a project that keeps that time.
// An issue goes before both, and Proposed skips such stretches.

/// The branch the hook tool read in the Acme session's folder.
private var checkoutBranch: [String: Any] {
    ["dontburn_branch": "feat/ACM-412-checkout-redirect"]
}

/// A replay whose Web shop keeps agent time without an issue.
private func keepingReplay() -> AgentReplay {
    var replay = AgentReplay()
    replay.keepingTimeWithoutIssue = [replayWebShop]
    return replay
}

// MARK: - Which work

@Test func `with an issue the stretch is on the issue alone, whatever topic and branch the session has`() throws {
    var replay = keepingReplay()
    try replay.send(0, "SessionStart", checkoutBranch.merging(["source": "startup"]) { $1 })
    try replay.report(5, "ACM-412")
    try replay.topic(6, "Fix the checkout redirect loop")
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.topic(100, "Another made-up sentence")
    try replay.send(150, "PostToolUse", checkoutBranch)
    try replay.send(200, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == ["acme ACM-412 10–200"])
    let stretch = try #require(replay.log.stretches.first)
    #expect(stretch.summary == nil)
    #expect(stretch.branch == nil)
    let session = try #require(replay.store.sessions.first)
    #expect(session.topic == "Another made-up sentence")
    #expect(session.branch == "feat/ACM-412-checkout-redirect")
}

@Test func `without an issue the reported topic is the summary, and the branch is not kept`() throws {
    var replay = keepingReplay()
    try replay.send(0, "SessionStart", checkoutBranch.merging(["source": "startup"]) { $1 })
    try replay.topic(5, "Fix the checkout redirect loop")
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(100, "PostToolUse", checkoutBranch)
    try replay.send(200, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == [#"acme "Fix the checkout redirect loop" 10–200"#])
    #expect(replay.log.stretches.first?.branch == nil)
    #expect(replay.log.stretches.first?.issueTitle == nil)
}

@Test func `without an issue or a topic the branch gives the summary, and the branch is kept`() throws {
    var replay = keepingReplay()
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(100, "PostToolUse", checkoutBranch)
    try replay.send(200, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == [#"acme "checkout redirect" 10–200"#])
    #expect(replay.log.stretches.first?.branch == "feat/ACM-412-checkout-redirect")
}

@Test(arguments: [nil, "main", "master", "develop", "trunk"])
func `without an issue, a topic or a branch of its own, the stretch has no summary`(branch: String?) throws {
    let fields: [String: Any] = branch.map { ["dontburn_branch": $0] } ?? [:]
    var replay = keepingReplay()
    try replay.send(10, "UserPromptSubmit", fields)
    try replay.send(100, "PostToolUse", fields)
    try replay.send(200, "Stop", fields.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == ["acme - 10–200"])
    #expect(replay.log.stretches.first?.summary == nil)
    #expect(replay.log.stretches.first?.branch == nil)
}

// MARK: - A change mid-session

@Test func `another topic ends the stretch at the report and starts the next, the same one carries it on`() throws {
    var replay = keepingReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.topic(5, "Fix the checkout redirect loop")
    try replay.send(10, "UserPromptSubmit")
    try replay.topic(60, "Fix the checkout redirect loop")
    try replay.send(80, "PostToolUse")
    try replay.topic(100, "Write the order history tests")
    try replay.send(200, "Stop", HookLine.tasks())

    #expect(replay.lines == [
        #"acme "Fix the checkout redirect loop" 10–100"#, #"acme "Write the order history tests" 100–200"#,
    ])
}

@Test func `another branch ends the stretch at its first event and starts the next`() throws {
    let historyBranch: [String: Any] = ["dontburn_branch": "fix/GLX-88_order_history"]
    var replay = keepingReplay()
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(50, "PostToolUse", checkoutBranch)
    try replay.send(100, "PostToolUse", historyBranch)
    try replay.send(150, "PostToolUse", historyBranch)
    try replay.send(200, "Stop", historyBranch.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == [#"acme "checkout redirect" 10–100"#, #"acme "order history" 100–200"#])
    #expect(replay.log.stretches.map(\.branch) == ["feat/ACM-412-checkout-redirect", "fix/GLX-88_order_history"])
}

@Test func `setting an issue ends the stretch without one, and clearing it starts one again`() throws {
    var replay = keepingReplay()
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.report(50, "ACM-412")
    try replay.send(100, "PostToolUse", checkoutBranch)
    try replay.clearIssue(150)
    try replay.send(180, "PostToolUse", checkoutBranch)
    try replay.send(200, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == [
        #"acme "checkout redirect" 10–50"#, "acme ACM-412 50–150", #"acme "checkout redirect" 150–200"#,
    ])
}

@Test(arguments: ["clear", "resume"])
func `a clear or a resume cuts the stretch at its end, and the session goes on with no topic`(source: String) throws {
    var replay = keepingReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.topic(5, "Fix the checkout redirect loop")
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(100, "PostToolUse", checkoutBranch)
    try replay.send(150, "SessionEnd", ["reason": source])
    try replay.send(150, "SessionStart", ["source": source], session: HookLine.acmeAfterClear)
    #expect(replay.lines == [#"acme "Fix the checkout redirect loop" 10–150 cut"#])
    #expect(try #require(replay.store.sessions.first).topic == nil)

    try replay.send(200, "UserPromptSubmit", checkoutBranch, session: HookLine.acmeAfterClear)
    try replay.send(300, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 }, session: HookLine.acmeAfterClear)

    #expect(replay.lines == [
        #"acme "Fix the checkout redirect loop" 10–150 cut"#, #"cleared "checkout redirect" 200–300"#,
    ])
}

@Test func `two sessions on one branch without an issue keep a stretch each`() throws {
    let secondTab = HookLine.secondAcmeTab.merging(checkoutBranch) { $1 }
    var replay = keepingReplay()
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(30, "UserPromptSubmit", secondTab, session: HookLine.personal)
    try replay.send(100, "PostToolUse", checkoutBranch)
    try replay.send(200, "Stop", secondTab.merging(HookLine.tasks()) { $1 }, session: HookLine.personal)
    try replay.send(300, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == [#"acme "checkout redirect" 10–300"#, #"second "checkout redirect" 30–200"#])
}

// MARK: - When it ends

@Test(arguments: [
    ("Stop", [:]), ("PermissionRequest", [:]), ("Notification", ["notification_type": "permission_prompt"]),
    ("SessionEnd", ["reason": "prompt_input_exit"]),
] as [(String, [String: any Sendable])])
func `a stretch without an issue ends at a Stop, a permission prompt or the session's end`(
    name: String, fields: [String: any Sendable],
) throws {
    var replay = keepingReplay()
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(100, "PostToolUse", checkoutBranch)
    try replay.send(200, name, checkoutBranch.merging(fields) { $1 })

    #expect(replay.lines == [#"acme "checkout redirect" 10–200"#])
}

@Test func `an idle prompt, or half an hour with no event, cuts a stretch without an issue at its last event`() throws {
    var idle = keepingReplay()
    try idle.send(10, "UserPromptSubmit", checkoutBranch)
    try idle.send(100, "PostToolUse", checkoutBranch)
    try idle.send(200, "Notification", checkoutBranch.merging(["notification_type": "idle_prompt"]) { $1 })
    var silent = keepingReplay()
    try silent.send(10, "UserPromptSubmit", checkoutBranch)
    try silent.send(100, "PostToolUse", checkoutBranch)
    try silent.send(100 + AgentTimeLog.silenceLimit, "PostToolUse", checkoutBranch)

    #expect(idle.lines == [#"acme "checkout redirect" 10–100 cut"#])
    #expect(silent.lines == [#"acme "checkout redirect" 10–100 cut"#, #"acme "checkout redirect" 1900–1900 open"#])
}

// MARK: - Which projects

@Test func `a project that keeps no time without an issue records none, and its issue time as before`() throws {
    var replay = AgentReplay()
    try replay.topic(5, "Fix the checkout redirect loop")
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(100, "PostToolUse", checkoutBranch)
    #expect(replay.log.stretches.isEmpty)

    try replay.report(150, "ACM-412")
    try replay.send(200, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 })

    #expect(replay.lines == ["acme ACM-412 150–200"])
}

@Test func `no session passed in, as while proposals are off, records nothing without an issue`() throws {
    var log = AgentTimeLog()
    var store = SessionStore()
    let prompt = try store.receive(HookLine.data("UserPromptSubmit", checkoutBranch), at: HookLine.time(10))

    let changed = log.record(
        prompt, sessions: [], at: HookLine.time(10),
        project: { _ in replayWebShop }, keepsTimeWithoutIssue: { _ in true },
    )

    #expect(!changed)
    #expect(log.stretches.isEmpty)
}

/// A project's setup: tracked or not, with own tasks or not, and with a
/// tracker account that keeps time, one that does not, or none.
struct KeepingSetup: Sendable, CustomTestStringConvertible {
    let tracked: Bool
    let ownTasks: Bool
    let tracker: Bool?

    var testDescription: String {
        let tracker = tracker.map { $0 ? "a tracker that keeps time" : "a tracker that does not" } ?? "no tracker"
        return "\(tracked ? "tracked" : "not tracked"), \(ownTasks ? "own tasks" : "no own tasks"), \(tracker)"
    }

    /// The project, whose tracker keeps time when it is Jira.
    func project() -> Project {
        let project = Project(name: "Web shop", workspace: nil, isTimeTracked: tracked)
        project.usesOwnTasks = ownTasks
        project.trackerAccount = tracker.map { keeps in
            TrackerAccount(kind: keeps ? .jira : .trello, baseAddress: "https://acme.example", displayName: "Acme")
        }
        return project
    }
}

@Test(arguments: [
    KeepingSetup(tracked: true, ownTasks: true, tracker: nil),
    KeepingSetup(tracked: true, ownTasks: false, tracker: true),
    KeepingSetup(tracked: true, ownTasks: true, tracker: false),
])
func `time without an issue is kept for a tracked project with own tasks or a tracker that keeps time`(
    setup: KeepingSetup,
) {
    #expect(setup.project().keepsAgentTimeWithoutIssue { $0.kind == .jira })
}

@Test(arguments: [
    KeepingSetup(tracked: true, ownTasks: false, tracker: false),
    KeepingSetup(tracked: true, ownTasks: false, tracker: nil),
    KeepingSetup(tracked: false, ownTasks: true, tracker: true),
    KeepingSetup(tracked: false, ownTasks: true, tracker: nil),
    KeepingSetup(tracked: false, ownTasks: false, tracker: true),
])
func `time without an issue is not kept for an untracked project, or one with neither`(setup: KeepingSetup) {
    #expect(!setup.project().keepsAgentTimeWithoutIssue { $0.kind == .jira })
}

// MARK: - Proposed and the file

@Test
func `stretches without an issue are proposed, on the Jira key their branch names or under their summary, and offered`(
) throws {
    let desk = try ReviewDesk()
    let summary = WorkStretch(
        sessionID: "session-a", projectID: desk.webShop.id, issueKey: nil, issueTitle: nil,
        summary: "checkout redirect", branch: "feat/ACM-412-checkout-redirect", start: at(0), end: at(45),
    )
    let none = WorkStretch(
        sessionID: "session-b", projectID: desk.webShop.id, issueKey: nil, issueTitle: nil, start: at(0), end: at(45),
    )
    let issue = workStretch(desk.webShop.id, "ACM-412", at(50), at(80))

    let all = try proposalLines(desk.proposed(agentLog([summary, none, issue])))
    let alone = try proposalLines(desk.proposed(agentLog([summary, none])))

    // The two without an issue are still open, long silent at ten hours, so they read as cut.
    #expect(all == ["15 Web shop ACM-412 75+15=90 cut", "15 Web shop summary: 45+15=60 cut"])
    #expect(alone == ["15 Web shop ACM-412 45+15=60 cut", "15 Web shop summary: 45+15=60 cut"])
    #expect(try desk.isOffered(agentLog([summary, none])))
    #expect(try desk.isOffered(agentLog([summary, issue])))
}

/// `AgentTime.json` as the app wrote it before card #213: a cut stretch,
/// an open one with a title, and a closed proposal.
private let fileBeforeSummaries = """
{"stretches":[\
{"sessionID":"session-a","projectID":"6F1A1C1E-0000-4000-8000-000000000001","issueKey":"ACM-412",\
"start":790000000,"end":790002700,"isCut":true,"isOpen":false},\
{"sessionID":"session-b","projectID":"6F1A1C1E-0000-4000-8000-000000000001","issueKey":"ACM-415",\
"issueTitle":"Order history shows the wrong currency","start":790003000.25,"end":790004200.75,\
"isCut":false,"isOpen":true}],\
"closed":[{"day":789955200,"projectID":"6F1A1C1E-0000-4000-8000-000000000001","issueKey":"ACM-398"}]}
"""

@Test func `a file from before summaries loads as it was, and saves no summary or branch`() throws {
    try withTemporaryFolder { folder in
        try Data(fileBeforeSummaries.utf8).write(to: folder.url.appending(path: AgentTimeLog.fileName))

        let loaded = AgentTimeLog.load(in: folder.url)

        #expect(loaded.stretches.map(\.issueKey) == ["ACM-412", "ACM-415"])
        #expect(loaded.stretches.map(\.issueTitle) == [nil, "Order history shows the wrong currency"])
        #expect(loaded.stretches.map(\.isCut) == [true, false])
        #expect(loaded.stretches.map(\.isOpen) == [false, true])
        #expect(loaded.stretches.last?.end == Date(timeIntervalSinceReferenceDate: 790_004_200.75))
        #expect(loaded.stretches.allSatisfy { $0.summary == nil && $0.branch == nil })
        #expect(loaded.closed.map(\.issueKey) == ["ACM-398"])

        try loaded.save(in: folder.url)
        let saved = try String(contentsOf: folder.url.appending(path: AgentTimeLog.fileName), encoding: .utf8)
        #expect(!saved.contains("summary"))
        #expect(!saved.contains("branch"))
        #expect(AgentTimeLog.load(in: folder.url) == loaded)
    }
}

@Test func `a stretch without an issue reads back with its summary and branch`() throws {
    var replay = keepingReplay()
    try replay.send(10, "UserPromptSubmit", checkoutBranch)
    try replay.send(200, "Stop", checkoutBranch.merging(HookLine.tasks()) { $1 })

    try withTemporaryFolder { folder in
        try replay.log.save(in: folder.url)

        #expect(AgentTimeLog.load(in: folder.url) == replay.log)
        #expect(AgentTimeLog.load(in: folder.url).stretches.first?.branch == "feat/ACM-412-checkout-redirect")
    }
}
