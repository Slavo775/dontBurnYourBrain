@testable import DontBurnCore
import Foundation
import Testing

// What the hook tool's issue reports, a `/clear`, a `/compact` and a
// `/resume` do to the sessions in the store, in the event orders that
// "Card #106" in `docs/spikes/claude-hook.md` recorded.

extension HookLine {
    /// The id a `/clear` gives the Acme session.
    static let acmeAfterClear = "00000000-0000-4000-8000-000000000003"
    /// A third session, in a third tab.
    static let personal = "00000000-0000-4000-8000-000000000004"

    /// The Globex tab: another `claude` process, on another tty.
    static var globexTab: [String: Any] {
        ["claude_pid": 30102, "tty": "ttys005", "cwd": "/code/globex-data"]
    }
}

extension SessionReplay {
    /// The agent of `session`, in `claude` process `processID`, runs
    /// `dontburn-hook issue` with `arguments`, and the app receives what the
    /// tool sends at `seconds`.
    mutating func runIssue(
        _ seconds: TimeInterval,
        _ arguments: [String],
        session: String = HookLine.acme,
        processID: Int32 = 30002,
    ) throws {
        let environment = ["CLAUDE_PID": "\(processID)", "CLAUDE_CODE_SESSION_ID": session]
        let command = try IssueCommand(arguments: arguments, environment: environment)
        try store.receive(JSONEncoder().encode(command.report), at: HookLine.time(seconds))
    }

    /// The agent reports `key`, with an invented title and its address on Acme's tracker.
    mutating func report(
        _ seconds: TimeInterval,
        _ key: String,
        session: String = HookLine.acme,
        processID: Int32 = 30002,
    ) throws {
        let address = "https://acme.example/browse/\(key)"
        let arguments = ["--key", key, "--title", "Invented title for \(key)", "--url", address]
        try runIssue(seconds, arguments, session: session, processID: processID)
    }

    /// What a `/clear` or a `/resume` typed in a running `claude` sends:
    /// `SessionEnd` with `reason` under `old`, then `SessionStart` with
    /// `source` under `new`, from the process `fields` name, Acme's by default.
    mutating func goOn(
        _ seconds: TimeInterval,
        _ command: String,
        from old: String,
        to new: String,
        _ fields: [String: Any] = [:],
    ) throws {
        try send(seconds, "SessionEnd", fields.merging(["reason": command]) { $1 }, session: old)
        try send(seconds, "SessionStart", fields.merging(["source": command]) { $1 }, session: new)
    }

    func issues(_ id: String = HookLine.acme) -> SessionIssues? {
        session(id)?.issues
    }
}

// MARK: - When no agent reports

@Test func `a session whose agent never reports has no issue, through a compact, a clear and a resume`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(1, "UserPromptSubmit")
    try replay.send(2, "Stop", HookLine.tasks())
    try replay.send(3, "SessionStart", ["source": "compact"])
    try replay.goOn(4, "clear", from: HookLine.acme, to: HookLine.acmeAfterClear)
    try replay.goOn(5, "resume", from: HookLine.acmeAfterClear, to: HookLine.acme)

    #expect(replay.store.sessions.map(\.id) == [HookLine.acme])
    #expect(replay.session()?.issues == nil)
    try withTemporaryFolder { temporary in
        try replay.store.save(in: temporary.url)
        let file = try Data(contentsOf: temporary.url.appending(path: SessionStore.fileName))
        let object = try #require(JSONSerialization.jsonObject(with: file) as? [String: Any])
        let sessions = try #require(object["sessions"] as? [[String: Any]])
        #expect(Set(object.keys) == ["sessions"])
        #expect(sessions.first?["issues"] == nil)
    }
    replay.store.prune { _ in false }
    #expect(replay.store.storedEndedIssues == nil)
}

// MARK: - Reports

@Test func `a report gives the session its issue at once, and a second report replaces it`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")

    let issue = SessionIssue(
        key: "ACM-412", title: "Invented title for ACM-412",
        address: URL(string: "https://acme.example/browse/ACM-412"), origin: .agent,
    )
    #expect(replay.issues()?.current == issue)
    #expect(replay.issues()?.earlier.isEmpty == true)

    try replay.report(2, "ACM-415")
    #expect(replay.issues()?.current?.key == "ACM-415")
    #expect(replay.issues()?.earlier.map(\.key) == ["ACM-412"])
}

@Test func `a report changes neither the session's state nor its last activity`() throws {
    var replay = SessionReplay()
    try replay.send(0, "UserPromptSubmit")
    try replay.send(1, "PermissionRequest")
    try replay.report(30, "ACM-412")

    #expect(replay.state(at: 30) == .waitingForYou)
    #expect(replay.session()?.lastActivity == HookLine.time(1))
}

@Test func `issue --clear leaves no current issue, and the cleared issue heads the earlier list`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")
    try replay.report(2, "ACM-415")
    try replay.runIssue(3, ["--clear"])

    #expect(replay.issues()?.current == nil)
    #expect(replay.issues()?.earlier.map(\.key) == ["ACM-415", "ACM-412"])
}

@Test func `issue --clear on a session with no issue leaves it with none`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.runIssue(1, ["--clear", "--target", "dev"])

    #expect(replay.session()?.issues == nil)
}

@Test func `a report needs both the session id and its claude process, and never adds a session`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    let before = replay.store

    try replay.report(1, "ACM-412", processID: 31007)
    try replay.report(1, "ACM-412", session: HookLine.globex)
    try replay.report(1, "ACM-412", session: HookLine.personal, processID: 30202)
    let noProcess = try JSONSerialization.data(withJSONObject: [
        "hook_event_name": HookEvent.issueReportName, "session_id": HookLine.acme, "dontburn_issue": ["key": "ACM-412"],
    ])
    try replay.store.receive(noProcess, at: HookLine.time(1))

    #expect(replay.store == before)
}

@Test func `two sessions in two tabs reporting at once each get their own issue`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(0, "SessionStart", HookLine.globexTab, session: HookLine.globex)

    try replay.report(5, "ACM-412")
    try replay.report(5, "GLX-88", session: HookLine.globex, processID: 30102)
    try replay.report(5, "ACM-415")
    try replay.report(5, "GLX-89", session: HookLine.globex, processID: 30102)
    // One tab's process naming the other tab's session is no report at all.
    try replay.report(5, "GLX-90", session: HookLine.acme, processID: 30102)
    try replay.report(5, "ACM-398", session: HookLine.globex, processID: 30002)

    #expect(replay.issues()?.current?.key == "ACM-415")
    #expect(replay.issues()?.earlier.map(\.key) == ["ACM-412"])
    #expect(replay.issues(HookLine.globex)?.current?.key == "GLX-89")
    #expect(replay.issues(HookLine.globex)?.earlier.map(\.key) == ["GLX-88"])
}

// MARK: - /clear, /compact and /resume

@Test(arguments: ["clear", "resume"])
func `the SessionEnd of a /clear or a /resume leaves the session as it is`(reason: String) throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")
    try replay.send(2, "UserPromptSubmit")
    try replay.send(3, "Stop", HookLine.tasks())
    let before = replay.store

    try replay.send(10, "SessionEnd", ["reason": reason])
    replay.store.prune { _ in true }

    #expect(replay.store == before)
    #expect(replay.state(at: 10) == .finished)
}

@Test func `a /clear keeps the row in place under the new id, with no current issue and its earlier list`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", HookLine.globexTab, session: HookLine.globex)
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(0, "SessionStart", ["claude_pid": 30202, "tty": "ttys006"], session: HookLine.personal)
    try replay.report(1, "ACM-412")
    try replay.report(2, "ACM-415")
    try replay.send(3, "UserPromptSubmit")
    try replay.send(4, "Stop", HookLine.tasks())

    try replay.goOn(10, "clear", from: HookLine.acme, to: HookLine.acmeAfterClear)

    #expect(replay.store.sessions.map(\.id) == [HookLine.globex, HookLine.acmeAfterClear, HookLine.personal])
    let row = try #require(replay.session(HookLine.acmeAfterClear))
    #expect(row.processID == 30002)
    #expect(row.tty == "ttys004")
    #expect(row.tabID == HookLine.acmeTab)
    #expect(row.issues?.current == nil)
    #expect(row.issues?.earlier.map(\.key) == ["ACM-415", "ACM-412"])
    #expect(replay.state(at: 10, of: HookLine.acmeAfterClear) == .registered)
}

@Test func `after a /clear a report counts only under the new id`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")
    try replay.goOn(10, "clear", from: HookLine.acme, to: HookLine.acmeAfterClear)

    try replay.report(11, "ACM-415")
    #expect(replay.issues(HookLine.acmeAfterClear)?.current == nil)

    try replay.report(12, "ACM-415", session: HookLine.acmeAfterClear)
    #expect(replay.issues(HookLine.acmeAfterClear)?.current?.key == "ACM-415")
    #expect(replay.issues(HookLine.acmeAfterClear)?.earlier.map(\.key) == ["ACM-412"])
}

@Test func `a /compact changes neither the row nor its issue`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")
    try replay.send(2, "UserPromptSubmit")
    try replay.send(3, "SessionStart", ["source": "compact"])

    #expect(replay.store.sessions.map(\.id) == [HookLine.acme])
    #expect(replay.issues()?.current?.key == "ACM-412")
    #expect(replay.state(at: 3) == .working)
}

@Test func `a /resume in a running claude brings back the issues the resumed session had`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")
    try replay.goOn(10, "clear", from: HookLine.acme, to: HookLine.acmeAfterClear)
    try replay.report(11, "ACM-415", session: HookLine.acmeAfterClear)

    try replay.goOn(20, "resume", from: HookLine.acmeAfterClear, to: HookLine.acme)
    #expect(replay.store.sessions.map(\.id) == [HookLine.acme])
    #expect(replay.issues()?.current?.key == "ACM-412")
    #expect(replay.issues()?.earlier.isEmpty == true)

    try replay.goOn(30, "resume", from: HookLine.acme, to: HookLine.acmeAfterClear)
    #expect(replay.store.sessions.map(\.id) == [HookLine.acmeAfterClear])
    #expect(replay.issues(HookLine.acmeAfterClear)?.current?.key == "ACM-415")
    #expect(replay.issues(HookLine.acmeAfterClear)?.earlier.map(\.key) == ["ACM-412"])
}

@Test func `a /resume to a session with nothing kept leaves the row with no issue`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")
    try replay.goOn(10, "resume", from: HookLine.acme, to: HookLine.personal)

    #expect(replay.store.sessions.map(\.id) == [HookLine.personal])
    #expect(replay.session(HookLine.personal)?.processID == 30002)
    #expect(replay.issues(HookLine.personal) == nil)
}

@Test func `a /resume to a session open in another tab drops this tab's row and keeps its issues`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(0, "SessionStart", HookLine.globexTab, session: HookLine.globex)
    try replay.report(1, "ACM-412")
    try replay.report(1, "GLX-88", session: HookLine.globex, processID: 30102)

    // In the Globex tab, the Acme session is resumed.
    try replay.goOn(10, "resume", from: HookLine.globex, to: HookLine.acme, HookLine.globexTab)
    #expect(replay.store.sessions.map(\.id) == [HookLine.acme])
    #expect(replay.session()?.processID == 30102)
    #expect(replay.issues()?.current?.key == "ACM-412")

    // The known limit: the row follows the latest process, so the older tab's report changes nothing.
    try replay.report(11, "ACM-415")
    #expect(replay.issues()?.current?.key == "ACM-412")

    // The Globex session, resumed later in a new process, gets its issue back.
    try replay.send(20, "SessionStart", ["source": "resume", "claude_pid": 30202], session: HookLine.globex)
    #expect(replay.issues(HookLine.globex)?.current?.key == "GLX-88")
}
