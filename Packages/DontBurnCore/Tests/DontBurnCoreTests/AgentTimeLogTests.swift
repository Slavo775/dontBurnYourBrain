@testable import DontBurnCore
import Foundation
import Testing

// Card #147, the owner's decisions 1, 2 and 7: only the time a session works
// on its issue counts, parallel sessions keep a stretch each, and a stretch
// that no event ends is cut at its last event.

// MARK: - Working only

@Test func `a stretch runs from the report to the Stop, and says when it began or ended`() throws {
    var replay = AgentReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(60, "PostToolUse")
    try replay.send(300, "PostToolUse")
    #expect(replay.lines == ["acme ACM-412 20–300 open"])

    try replay.send(600, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 20–600"])
    // Only a stretch that began or ended asks for a save at once.
    #expect(replay.changes == [false, false, true, false, false, true])
    #expect(replay.log.stretches.first?.projectID == replayWebShop)
    #expect(replay.log.stretches.first?.issueTitle == "Invented title for ACM-412")
}

@Test func `an issue reported before the prompt counts from the prompt`() throws {
    var replay = AgentReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.report(5, "ACM-412")
    #expect(replay.lines.isEmpty)

    try replay.send(40, "UserPromptSubmit")
    try replay.send(100, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 40–100"])
}

@Test func `waiting for him, and the time between turns, do not count`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PermissionRequest")
    try replay.send(130, "Notification", ["notification_type": "permission_prompt"])
    // He allows it five minutes later.
    try replay.send(400, "PostToolUse")
    try replay.send(500, "Stop", HookLine.tasks())
    try replay.send(900, "UserPromptSubmit")
    try replay.send(960, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 20–100", "acme ACM-412 400–500", "acme ACM-412 900–960"])
}

@Test func `a Stop that leaves a background subagent working carries the stretch on`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(300, "Stop", HookLine.tasks("subagent"))
    try replay.send(400, "SubagentStop", HookLine.subagent("general-purpose"))
    try replay.send(500, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 20–500"])
}

// MARK: - What ends a stretch

@Test func `a report of another issue ends one stretch and starts the next at the report`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    try replay.report(200, "ACM-415")
    try replay.send(250, "PostToolUse")
    try replay.send(300, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 20–200", "acme ACM-415 200–300"])
}

@Test func `his choice of issue while the agent works takes effect at the session's next event`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    replay.store.choose(issue415, for: HookLine.acme)
    try replay.send(200, "PostToolUse")
    replay.store.clearIssue(of: HookLine.acme)
    try replay.send(260, "PostToolUse")
    try replay.send(300, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 20–200", "acme ACM-415 200–260"])
}

@Test func `a clear cuts the stretch at its last event, and the cleared session counts only once it reports`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    try replay.clear(150, from: HookLine.acme, to: HookLine.acmeAfterClear)
    #expect(replay.lines == ["acme ACM-412 20–150 cut"])

    try replay.send(200, "UserPromptSubmit", session: HookLine.acmeAfterClear)
    try replay.send(210, "PostToolUse", session: HookLine.acmeAfterClear)
    #expect(replay.lines == ["acme ACM-412 20–150 cut"])

    try replay.report(220, "ACM-415", session: HookLine.acmeAfterClear)
    try replay.send(300, "Stop", HookLine.tasks(), session: HookLine.acmeAfterClear)
    #expect(replay.lines == ["acme ACM-412 20–150 cut", "cleared ACM-415 220–300"])
}

@Test func `an idle prompt cuts the stretch at its last event`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    // An Esc sends no Stop. The idle prompt comes a minute later.
    try replay.send(160, "Notification", ["notification_type": "idle_prompt"])

    #expect(replay.lines == ["acme ACM-412 20–100 cut"])
}

@Test func `half an hour with no event cuts the stretch at its last event, and the next turn starts anew`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    try replay.send(100 + AgentTimeLog.silenceLimit, "PostToolUse")

    #expect(replay.lines == ["acme ACM-412 20–100 cut", "acme ACM-412 1900–1900 open"])
    #expect(replay.changes.last == true)

    try replay.send(2000, "Stop", HookLine.tasks())
    #expect(replay.lines == ["acme ACM-412 20–100 cut", "acme ACM-412 1900–2000"])
}

@Test func `a second less than half an hour with no event carries the stretch on`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    try replay.send(100 + AgentTimeLog.silenceLimit - 1, "PostToolUse")

    #expect(replay.lines == ["acme ACM-412 20–1899 open"])
}

@Test func `another session's event cuts a stretch that went half an hour with no event`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    try replay.send(2000, "UserPromptSubmit", HookLine.globexTab, session: HookLine.globex)

    #expect(replay.lines == ["acme ACM-412 20–100 cut"])
}

@Test func `a session's end ends its stretch at the end`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    try replay.send(130, "SessionEnd", ["reason": "prompt_input_exit"])

    #expect(replay.lines == ["acme ACM-412 20–130"])
    #expect(replay.store.sessions.isEmpty)
}

@Test func `a stretch whose session went with its process is cut at its last event`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    replay.store.prune { $0.id != HookLine.acme }
    try replay.send(200, "UserPromptSubmit", HookLine.globexTab, session: HookLine.globex)

    #expect(replay.lines == ["acme ACM-412 20–100 cut"])
}

@Test func `a session's folder that changes project ends the stretch and starts one in the other project`() throws {
    let mobileApp = UUID()
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    replay.projects["/code/acme-web"] = mobileApp
    try replay.send(200, "PostToolUse")
    try replay.send(300, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 20–200", "acme ACM-412 200–300"])
    #expect(replay.log.stretches.map(\.projectID) == [replayWebShop, mobileApp])
}

@Test func `an event from another process than the session's changes nothing of its stretch`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(100, "PostToolUse")
    // The older tab of a resumed session ends, and a tool runs there.
    try replay.send(150, "SessionEnd", ["reason": "prompt_input_exit", "claude_pid": 39999])
    try replay.send(160, "PostToolUse", ["claude_pid": 39999])
    #expect(replay.lines == ["acme ACM-412 20–100 open"])

    try replay.send(200, "PostToolUse")
    #expect(replay.lines == ["acme ACM-412 20–200 open"])
}

// MARK: - No issue, no project

@Test func `a working session with no issue makes no stretch`() throws {
    var replay = AgentReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(10, "UserPromptSubmit")
    try replay.send(100, "PostToolUse")
    try replay.send(200, "Stop", HookLine.tasks())

    #expect(replay.log.stretches.isEmpty)
    #expect(replay.changes.allSatisfy { !$0 })
}

@Test func `a session whose folder lies in no project makes no stretch, even with an issue`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit", HookLine.globexTab, session: HookLine.globex)
    try replay.report(20, "GLX-88", session: HookLine.globex, processID: 30102)
    try replay.send(100, "PostToolUse", HookLine.globexTab, session: HookLine.globex)
    try replay.send(200, "Stop", HookLine.globexTab.merging(HookLine.tasks()) { $1 }, session: HookLine.globex)

    #expect(replay.store.sessions.first?.issues?.current?.key == "GLX-88")
    #expect(replay.log.stretches.isEmpty)
}

// MARK: - Parallel sessions

@Test func `two sessions on one issue at once keep a stretch each`() throws {
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(30, "UserPromptSubmit", HookLine.secondAcmeTab, session: HookLine.personal)
    try replay.report(40, "ACM-412", session: HookLine.personal, processID: 30202)
    try replay.send(200, "PostToolUse")
    try replay.send(250, "PostToolUse", HookLine.secondAcmeTab, session: HookLine.personal)
    try replay.send(300, "Stop", HookLine.secondAcmeTab.merging(HookLine.tasks()) { $1 }, session: HookLine.personal)
    try replay.send(600, "Stop", HookLine.tasks())

    #expect(replay.lines == ["acme ACM-412 20–600", "second ACM-412 40–300"])
}

// MARK: - Fourteen days

@Test func `stretches whose last event is fourteen days old go at the next event, younger ones stay`() throws {
    let fourteenDays = TimeInterval(AgentTimeLog.keepingDays * 24 * 60 * 60)
    var replay = AgentReplay()
    try replay.send(10, "UserPromptSubmit")
    try replay.report(20, "ACM-412")
    try replay.send(600, "Stop", HookLine.tasks())

    try replay.send(600 + fourteenDays - 1, "UserPromptSubmit", HookLine.globexTab, session: HookLine.globex)
    #expect(replay.lines == ["acme ACM-412 20–600"])
    #expect(replay.changes.last == false)

    try replay.send(600 + fourteenDays, "PostToolUse", HookLine.globexTab, session: HookLine.globex)
    #expect(replay.lines.isEmpty)
    #expect(replay.changes.last == true)
}

@Test func `a closed proposal is kept for fifteen days after its day began, then goes`() {
    let day = prague.startOfDay(for: nine)
    let id = ProposalID(day: day, projectID: replayWebShop, issueKey: "ACM-412")
    var log = AgentTimeLog()
    log.close(id)
    let fifteenDays = TimeInterval((AgentTimeLog.keepingDays + 1) * 24 * 60 * 60)
    // Any event drops what is old, even one of no session.
    let event = HookEvent(issue: nil, sessionID: "none", processID: 1)

    #expect(!log.record(event, sessions: [], at: day.addingTimeInterval(fifteenDays - 1)) { _ in nil })
    #expect(log.closed == [id])
    #expect(log.record(event, sessions: [], at: day.addingTimeInterval(fifteenDays)) { _ in nil })
    #expect(log.closed.isEmpty)
}
