@testable import DontBurnCore
import Foundation
import Testing

/// The change between two looks at a replay: its sessions as they were
/// before `send` ran, looked at at `then`, and as they are after, at `now`.
private func change(
    in replay: inout SessionReplay,
    from then: TimeInterval,
    to now: TimeInterval,
    _ send: (inout SessionReplay) throws -> Void = { _ in },
) rethrows -> SessionChange {
    let old = replay.store.sessions
    try send(&replay)
    return SessionChange(from: old, at: HookLine.time(then), to: replay.store.sessions, at: HookLine.time(now))
}

/// The Acme session, registered at +0 and working since +1.
private func working() throws -> SessionReplay {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(1, "UserPromptSubmit")
    return replay
}

private let nothing: [AgentSession.ID] = []

// MARK: - Waiting

@Test func `a session that starts waiting is named once, and the prompt's second event names it no more`() throws {
    var replay = try working()

    let asked = try change(in: &replay, from: 1, to: 10) { try $0.send(10, "PermissionRequest") }
    let notified = try change(in: &replay, from: 10, to: 11) {
        try $0.send(11, "Notification", ["notification_type": "permission_prompt"])
    }

    #expect(asked.startedWaiting == [HookLine.acme])
    #expect(asked.finished == nothing)
    #expect(asked.stoppedWaiting == nothing)
    #expect(notified.startedWaiting == nothing)
    #expect(notified.stoppedWaiting == nothing)
}

@Test func `a permission_prompt alone starts a wait too`() throws {
    var replay = try working()

    let notified = try change(in: &replay, from: 1, to: 10) {
        try $0.send(10, "Notification", ["notification_type": "permission_prompt"])
    }

    #expect(notified.startedWaiting == [HookLine.acme])
}

@Test(arguments: ["PostToolUse", "PostToolUseFailure"])
func `a session that waits again after an answer is named again`(answer: String) throws {
    var replay = try working()
    try replay.send(10, "PermissionRequest")

    let answered = try change(in: &replay, from: 10, to: 20) { try $0.send(20, answer, ["tool_name": "Bash"]) }
    let askedAgain = try change(in: &replay, from: 20, to: 30) { try $0.send(30, "PermissionRequest") }

    #expect(answered.stoppedWaiting == [HookLine.acme])
    #expect(answered.startedWaiting == nothing)
    #expect(answered.finished == nothing)
    #expect(askedAgain.startedWaiting == [HookLine.acme])
}

@Test(arguments: [nil, "agent-a"] as [String?])
func `the next instruction ends a wait that no answer ended, as after a deny`(agent: String?) throws {
    var replay = try working()
    try replay.send(10, "PermissionRequest", agent.map { ["agent_id": $0] } ?? [:])
    // The user says "No". Claude Code asks what to do instead and sends no event.
    let denied = try change(in: &replay, from: 10, to: 600)

    let instructed = try change(in: &replay, from: 600, to: 601) { try $0.send(601, "UserPromptSubmit") }

    #expect(denied.stoppedWaiting == nothing)
    #expect(denied.finished == nothing)
    #expect(replay.state(at: 601) == .working)
    #expect(instructed.stoppedWaiting == [HookLine.acme])
    #expect(instructed.startedWaiting == nothing)
    #expect(instructed.finished == nothing)
}

@Test func `a session that goes away while waiting stops waiting, and finishes nothing`() throws {
    var replay = try working()
    try replay.send(10, "PermissionRequest")
    let old = replay.store.sessions

    let gone = SessionChange(from: old, at: HookLine.time(10), to: [], at: HookLine.time(20))
    let ended = try change(in: &replay, from: 10, to: 20) { try $0.send(20, "SessionEnd", ["reason": "other"]) }

    #expect(gone.stoppedWaiting == [HookLine.acme])
    #expect(ended.stoppedWaiting == [HookLine.acme])
    #expect(gone.finished == nothing)
    #expect(ended.finished == nothing)
}

@Test func `a session the earlier look did not have counts as starting to wait, but never as finished`() throws {
    var replay = SessionReplay()

    let asked = try change(in: &replay, from: 0, to: 10) { try $0.send(10, "PermissionRequest") }
    let stopped = try change(in: &replay, from: 10, to: 60) {
        try $0.send(20, "Stop", HookLine.tasks(), session: HookLine.globex)
    }

    #expect(asked.startedWaiting == [HookLine.acme])
    #expect(stopped.finished == nothing)
}

@Test func `several sessions are named oldest first`() throws {
    var replay = SessionReplay()
    try replay.send(0, "UserPromptSubmit")
    try replay.send(1, "UserPromptSubmit", ["claude_pid": 30102], session: HookLine.globex)

    let asked = try change(in: &replay, from: 1, to: 10) {
        try $0.send(9, "PermissionRequest", ["claude_pid": 30102], session: HookLine.globex)
        try $0.send(10, "PermissionRequest")
    }

    #expect(asked.startedWaiting == [HookLine.acme, HookLine.globex])
}

// MARK: - Finishing

@Test func `a finish is named only once the finish delay has passed with the session still finished`() throws {
    var replay = try working()

    let stopped = try change(in: &replay, from: 9, to: 10) { try $0.send(10, "Stop", HookLine.tasks()) }
    let end = 10 + AgentSession.finishDelay
    let justBefore = try change(in: &replay, from: 10, to: end - 0.01)
    let atTheEnd = try change(in: &replay, from: end - 0.01, to: end)
    let later = try change(in: &replay, from: end, to: 600)

    #expect(stopped.finished == nothing)
    #expect(stopped.nextLook == HookLine.time(end))
    #expect(justBefore.finished == nothing)
    #expect(atTheEnd.finished == [HookLine.acme])
    #expect(atTheEnd.nextLook == nil)
    #expect(later.finished == nothing)
}

@Test func `a new turn inside the finish delay finishes nothing`() throws {
    var replay = try working()

    let restarted = try change(in: &replay, from: 9, to: 12) {
        try $0.send(10, "Stop", HookLine.tasks())
        try $0.send(12, "UserPromptSubmit")
    }
    let later = try change(in: &replay, from: 12, to: 60)

    #expect(restarted.finished == nothing)
    #expect(restarted.nextLook == nil)
    #expect(later.finished == nothing)
}

@Test func `a Stop while subagents still run finishes nothing`() throws {
    var replay = try working()

    let stopped = try change(in: &replay, from: 9, to: 60) { try $0.send(10, "Stop", HookLine.tasks("subagent")) }

    #expect(stopped.finished == nothing)
    #expect(stopped.nextLook == nil)
}

@Test func `a late idle_prompt after a finished turn is no second finish`() throws {
    var replay = try working()
    try replay.send(10, "Stop", HookLine.tasks())
    _ = try change(in: &replay, from: 10, to: 13)

    let idle = try change(in: &replay, from: 13, to: 70) {
        try $0.send(70, "Notification", ["notification_type": "idle_prompt"])
    }

    #expect(idle.finished == nothing)
    #expect(idle.startedWaiting == nothing)
}

@Test func `an idle_prompt after a prompt that was denied ends the wait as a finish`() throws {
    var replay = try working()
    try replay.send(10, "PermissionRequest")

    let idle = try change(in: &replay, from: 10, to: 70) {
        try $0.send(70, "Notification", ["notification_type": "idle_prompt"])
    }

    #expect(idle.finished == [HookLine.acme])
    #expect(idle.stoppedWaiting == [HookLine.acme])
}

@Test func `the next look is the earliest end of a finish delay still ahead, or none`() throws {
    var replay = SessionReplay()
    try replay.send(0, "UserPromptSubmit")
    try replay.send(0, "UserPromptSubmit", ["claude_pid": 30102], session: HookLine.globex)
    try replay.send(5, "Stop", HookLine.tasks(), session: HookLine.globex)
    try replay.send(4, "Stop", HookLine.tasks())
    let sessions = replay.store.sessions
    func nextLook(at now: TimeInterval) -> Date? {
        SessionChange(from: sessions, at: HookLine.time(5), to: sessions, at: HookLine.time(now)).nextLook
    }

    #expect(nextLook(at: 5) == HookLine.time(7))
    #expect(nextLook(at: 7) == HookLine.time(8))
    #expect(nextLook(at: 8) == nil)
    #expect(SessionChange(from: [], at: HookLine.time(0), to: [], at: HookLine.time(0)).nextLook == nil)
}

// MARK: - No alert without a change

@Test func `the sessions as loaded raise no alert, whenever they are first looked at`() throws {
    var replay = SessionReplay()
    try replay.send(0, "PermissionRequest")
    try replay.send(0, "UserPromptSubmit", ["claude_pid": 30102], session: HookLine.globex)
    try replay.send(1, "Stop", HookLine.tasks(), session: HookLine.globex)
    try replay.send(0, "UserPromptSubmit", ["claude_pid": 30202], session: "working")
    let loaded = replay.store.sessions

    for now in [2, 1 + AgentSession.finishDelay, 3600] {
        let change = SessionChange(from: loaded, at: .distantFuture, to: loaded, at: HookLine.time(now))
        #expect(change.startedWaiting == nothing, "at \(now)")
        #expect(change.finished == nothing, "at \(now)")
        #expect(change.stoppedWaiting == nothing, "at \(now)")
    }
}

@Test(arguments: SessionScenario.allCases)
func `the sample sessions raise no alert, at launch or later`(scenario: SessionScenario) throws {
    let now = HookLine.start
    let sessions = try scenario.store(root: URL(filePath: "/sample", directoryHint: .isDirectory), now: now).sessions

    for (then, later) in [(Date.distantFuture, now), (now, now.addingTimeInterval(3600))] {
        let change = SessionChange(from: sessions, at: then, to: sessions, at: later)
        #expect(change.startedWaiting.isEmpty)
        #expect(change.finished.isEmpty)
        #expect(change.stoppedWaiting.isEmpty)
    }
}

// MARK: - Plain ids

@Test(arguments: [
    HookLine.acme, "a", "Z", "0", "acme-web_01", "ACME-412",
    String(repeating: "a", count: AgentSession.maximumPlainIDLength),
])
func `a plain id is 1 to 64 ASCII letters, digits, hyphens and underscores`(id: String) {
    #expect(AgentSession.isPlainID(id))
}

@Test(arguments: [
    "", String(repeating: "a", count: AgentSession.maximumPlainIDLength + 1), "a.b", "../acme", "acme/web", "acme web",
    "acme\n", "acme\u{0}", "acme:1", "café", "ａcme", "acme\u{2011}web", "acme🔥", "*", "acme.globex.made-up",
])
func `any other id is not plain`(id: String) {
    #expect(!AgentSession.isPlainID(id))
}
