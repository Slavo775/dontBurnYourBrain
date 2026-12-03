@testable import DontBurnCore
import Foundation
import Testing

// The issues of sessions whose rows went, kept by session id so a resumed
// session gets them back, and the sessions file that holds them.

private let week = EndedIssues.keepingTime

/// One issue, current, as the agent reported it.
private func oneIssue(_ key: String = "ACM-412") throws -> SessionIssues {
    var issues = SessionIssues()
    try issues.take(agentReport(key))
    return issues
}

/// The Acme session with `ACM-412`, started at +0, whose last event came at +100.
private func acmeWithIssue() throws -> SessionReplay {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(1, "ACM-412")
    try replay.send(100, "UserPromptSubmit")
    return replay
}

/// Resumes the Acme session at `seconds` in a new `claude` process, from the shell.
private func resumeInNewProcess(_ replay: inout SessionReplay, at seconds: TimeInterval) throws {
    try replay.send(seconds, "SessionStart", ["source": "resume", "claude_pid": 31007, "tty": "ttys011"])
}

// MARK: - Kept and given back

@Test func `a session whose process is gone keeps its issues, and a resume in a new process gets them once`() throws {
    var replay = try acmeWithIssue()
    let reported = try #require(replay.issues())
    replay.store.prune { _ in false }
    #expect(replay.store.sessions.isEmpty)
    #expect(replay.store.storedEndedIssues != nil)

    try resumeInNewProcess(&replay, at: 600)

    #expect(replay.session()?.processID == 31007)
    #expect(replay.issues() == reported)
    #expect(replay.store.storedEndedIssues == nil)
}

@Test func `a session dropped by forget keeps its issues too`() throws {
    var replay = try acmeWithIssue()
    replay.store.forget(HookLine.acme)
    try resumeInNewProcess(&replay, at: 600)

    #expect(replay.issues()?.current?.key == "ACM-412")
}

@Test(arguments: [(week - 0.001, true), (week, false), (week + 3600, false)])
func `the issues of a session that ended are kept for seven days from its end`(
    after: TimeInterval,
    kept: Bool,
) throws {
    var replay = try acmeWithIssue()
    try replay.send(200, "SessionEnd", ["reason": "prompt_input_exit"])
    replay.store.prune { _ in true }
    #expect(replay.store.sessions.isEmpty)

    try resumeInNewProcess(&replay, at: 200 + after)

    #expect((replay.issues() != nil) == kept)
    #expect(replay.store.storedEndedIssues == nil)
}

@Test func `issues kept for seven days go at the next event, whatever session it names`() throws {
    var replay = try acmeWithIssue()
    replay.store.prune { _ in false }
    try replay.send(100 + week, "SessionStart", HookLine.globexTab, session: HookLine.globex)

    #expect(replay.store.storedEndedIssues == nil)
}

@Test func `a row given another id keeps its issues from the time of the change, not of its last activity`() throws {
    var replay = try acmeWithIssue()
    try replay.goOn(1000, "clear", from: HookLine.acme, to: HookLine.acmeAfterClear)

    // Seven days after the last activity before the /clear, but not after the /clear.
    var early = replay
    try early.goOn(100 + week + 1, "resume", from: HookLine.acmeAfterClear, to: HookLine.acme)
    #expect(early.issues()?.current?.key == "ACM-412")

    try replay.goOn(1000 + week, "resume", from: HookLine.acmeAfterClear, to: HookLine.acme)
    #expect(replay.issues() == nil)
}

@Test func `a session with no issue leaves nothing to keep`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.goOn(1, "clear", from: HookLine.acme, to: HookLine.acmeAfterClear)
    replay.store.prune { _ in false }

    #expect(replay.store.storedEndedIssues == nil)

    var ended = EndedIssues()
    ended.remember(nil, of: HookLine.acme, since: HookLine.start)
    ended.remember(SessionIssues(), of: HookLine.acme, since: HookLine.start)
    #expect(ended.isEmpty)
}

@Test func `at most 200 sessions' issues are kept, and the oldest goes first`() throws {
    let issues = try oneIssue()
    var ended = EndedIssues()
    // The oldest is remembered last, as a row dropped long after its last activity is.
    for index in [Array(1 ... EndedIssues.limit), [0]].joined() {
        ended.remember(issues, of: "session-\(index)", since: HookLine.time(TimeInterval(index)))
    }

    #expect(EndedIssues.limit == 200)
    #expect(ended.take("session-0") == nil)
    let kept = (1 ... EndedIssues.limit).filter { ended.take("session-\($0)") == issues }
    #expect(kept.count == EndedIssues.limit)
    #expect(ended.isEmpty)
}

@Test func `remembering a session again keeps only its newest issues`() throws {
    var ended = EndedIssues()
    try ended.remember(oneIssue("ACM-412"), of: HookLine.acme, since: HookLine.time(0))
    try ended.remember(oneIssue("ACM-415"), of: HookLine.acme, since: HookLine.time(1))

    #expect(ended.take(HookLine.acme)?.current?.key == "ACM-415")
    #expect(ended.take(HookLine.acme) == nil)
}

// MARK: - The sessions file

@Test func `a file written before session issues loads, and saves again without issue fields`() throws {
    try withTemporaryFolder { temporary in
        let file = temporary.url.appending(path: SessionStore.fileName)
        let old = #"{"sessions":[{"tool":"claude","id":"s","folder":"/code/acme-web","processID":30002,"#
            + #""lastActivity":0,"state":"working"}]}"#
        try Data(old.utf8).write(to: file)

        let loaded = SessionStore.load(in: temporary.url)
        #expect(loaded.sessions.map(\.id) == ["s"])
        #expect(loaded.sessions.first?.issues == nil)
        #expect(loaded.storedEndedIssues == nil)

        try loaded.save(in: temporary.url)
        let object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let sessions = try #require(object["sessions"] as? [[String: Any]])
        #expect(Set(object.keys) == ["sessions"])
        #expect(sessions.first?["issues"] == nil)
    }
}

@Test func `issues and the issues kept by old id survive a save and a load`() throws {
    var replay = try acmeWithIssue()
    try replay.goOn(1000, "clear", from: HookLine.acme, to: HookLine.acmeAfterClear)
    try replay.report(1001, "ACM-415", session: HookLine.acmeAfterClear)

    try withTemporaryFolder { temporary in
        try replay.store.save(in: temporary.url)
        let file = try Data(contentsOf: temporary.url.appending(path: SessionStore.fileName))
        let object = try #require(JSONSerialization.jsonObject(with: file) as? [String: Any])
        #expect(Set(object.keys) == ["sessions", "endedIssues"])

        var loaded = SessionReplay(store: SessionStore.load(in: temporary.url))
        #expect(loaded.store == replay.store)
        try loaded.goOn(2000, "resume", from: HookLine.acmeAfterClear, to: HookLine.acme)
        #expect(loaded.issues()?.current?.key == "ACM-412")
    }
}

@Test func `a reason from any event is compared, never saved`() throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup", "reason": "made-up-start-reason"])
    try replay.send(1, "UserPromptSubmit", ["reason": "made-up-prompt-reason"])
    try replay.send(2, "Stop", HookLine.tasks().merging(["reason": "made-up-stop-reason"]) { $1 })
    try replay.send(3, "SessionEnd", ["reason": "made-up-end-reason"])

    #expect(replay.state(at: 3) == .gone)
    try withTemporaryFolder { temporary in
        try replay.store.save(in: temporary.url)
        let saved = try String(contentsOf: temporary.url.appending(path: SessionStore.fileName), encoding: .utf8)
        #expect(!saved.contains("reason"))
    }
}
