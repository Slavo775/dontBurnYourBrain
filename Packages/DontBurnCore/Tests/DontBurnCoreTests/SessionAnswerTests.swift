@testable import DontBurnCore
import Foundation
import Testing

private let toolEnds = ["PostToolUse", "PostToolUseFailure"]

/// The Acme session working since +1, then waiting since +10 for a prompt
/// asked by the agent `agent`, or by the main thread.
private func waiting(for agent: String? = nil) throws -> SessionReplay {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(1, "UserPromptSubmit")
    try replay.send(10, "PermissionRequest", agent.map { ["agent_id": $0] } ?? [:])
    return replay
}

/// A tool end's fields: a made-up tool, in the agent `agent`, or in the main thread.
private func tool(in agent: String? = nil) -> [String: Any] {
    var fields: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "made-up"]]
    fields["agent_id"] = agent
    return fields
}

// MARK: - Which tool end answers a prompt

@Test(arguments: toolEnds)
func `the main thread's tool end answers the main thread's prompt`(name: String) throws {
    var replay = try waiting()
    try replay.send(20, name, tool())

    #expect(replay.state(at: 20) == .working)
    #expect(replay.session()?.lastActivity == HookLine.time(20))
}

@Test(arguments: toolEnds)
func `a subagent's tool end leaves the main thread's prompt waiting and changes nothing`(name: String) throws {
    var replay = try waiting()
    let before = try #require(replay.session())
    try replay.send(20, name, tool(in: "agent-a"))

    #expect(replay.session() == before)
    #expect(replay.state(at: 20) == .waitingForYou)
}

@Test(arguments: toolEnds)
func `a subagent's prompt is answered only by that subagent's tool end`(name: String) throws {
    var replay = try waiting(for: "agent-a")
    let before = try #require(replay.session())
    try replay.send(15, name, tool())
    try replay.send(16, name, tool(in: "agent-b"))
    #expect(replay.session() == before)

    try replay.send(20, name, tool(in: "agent-a"))
    #expect(replay.state(at: 20) == .working)
}

@Test func `the prompt's second event keeps the agent that asked first`() throws {
    var replay = try waiting(for: "agent-a")
    try replay.send(11, "Notification", ["notification_type": "permission_prompt"])
    try replay.send(12, "PostToolUse", tool())
    #expect(replay.state(at: 12) == .waitingForYou)

    try replay.send(13, "PostToolUse", tool(in: "agent-a"))
    #expect(replay.state(at: 13) == .working)
}

@Test func `a new prompt after an answer is asked by its own agent`() throws {
    var replay = try waiting(for: "agent-a")
    try replay.send(20, "PostToolUse", tool(in: "agent-a"))
    try replay.send(30, "PermissionRequest")
    try replay.send(31, "PostToolUse", tool(in: "agent-a"))
    #expect(replay.state(at: 31) == .waitingForYou)

    try replay.send(32, "PostToolUseFailure", tool())
    #expect(replay.state(at: 32) == .working)
}

// MARK: - Outside a wait

@Test(arguments: toolEnds)
func `outside a wait a tool end changes nothing, not even the last activity`(name: String) throws {
    var replay = SessionReplay()
    try replay.send(0, "SessionStart", ["source": "startup"])
    try replay.send(1, "UserPromptSubmit")
    var before = try #require(replay.session())
    try replay.send(5, name, tool())
    #expect(replay.session() == before)

    try replay.send(10, "Stop", HookLine.tasks())
    before = try #require(replay.session())
    try replay.send(11, name, tool())
    try replay.send(60, name, tool())
    #expect(replay.session() == before)
    #expect(replay.state(at: 60) == .finished)
}

@Test(arguments: toolEnds)
func `a tool end adds no session the store has not seen`(name: String) throws {
    var replay = try waiting()
    try replay.send(20, name, tool(), session: HookLine.globex)

    #expect(replay.store.sessions.map(\.id) == [HookLine.acme])
}

@Test(arguments: toolEnds)
func `a tool end from another claude process answers no prompt and moves no session`(name: String) throws {
    var replay = try waiting()
    let before = try #require(replay.session())
    try replay.send(20, name, tool().merging(["claude_pid": 31007, "tty": "ttys011"]) { $1 })

    #expect(replay.session() == before)
    #expect(replay.state(at: 20) == .waitingForYou)
}

// MARK: - The sessions file

@Test func `the agent a session waits for is kept across a save and a load`() throws {
    try withTemporaryFolder { temporary in
        let saved = try waiting(for: "agent-a")
        try saved.store.save(in: temporary.url)
        var replay = SessionReplay(store: SessionStore.load(in: temporary.url))

        try replay.send(20, "PostToolUse", tool())
        #expect(replay.state(at: 20) == .waitingForYou)
        try replay.send(21, "PostToolUse", tool(in: "agent-a"))
        #expect(replay.state(at: 21) == .working)
    }
}

@Test func `an older file with no waiting agent loads, and the main thread answers its prompt`() throws {
    try withTemporaryFolder { temporary in
        let session = [
            #"{"tool":"claude","id":"\#(HookLine.acme)","folder":"/code/acme-web","processID":30002,"#,
            #""tty":"ttys004","lastActivity":790159290,"state":"waitingForYou"}"#,
        ].joined()
        try Data(#"{"sessions":[\#(session)]}"#.utf8).write(to: temporary.url.appending(path: SessionStore.fileName))
        var replay = SessionReplay(store: SessionStore.load(in: temporary.url))
        #expect(replay.store.sessions.map(\.id) == [HookLine.acme])
        #expect(replay.state(at: 20) == .waitingForYou)

        try replay.send(20, "PostToolUse", tool(in: "agent-a"))
        #expect(replay.state(at: 20) == .waitingForYou)
        try replay.send(21, "PostToolUse", tool())
        #expect(replay.state(at: 21) == .working)
    }
}

// MARK: - Saving

@Test(arguments: toolEnds)
func `a tool end that answers nothing leaves the whole store equal, so the app does not save it`(name: String) throws {
    var replay = try waiting(for: "agent-a")
    try replay.send(0, "UserPromptSubmit", ["claude_pid": 30102], session: HookLine.globex)
    try replay.send(5, "Stop", HookLine.tasks(), session: HookLine.globex)
    let before = replay.store

    try replay.send(20, name, tool())
    try replay.send(21, name, tool(in: "agent-b"))
    try replay.send(22, name, tool().merging(["claude_pid": 30102]) { $1 }, session: HookLine.globex)
    try replay.send(23, name, tool(), session: "unseen")
    #expect(replay.store == before)

    try replay.send(24, name, tool(in: "agent-a"))
    #expect(replay.store != before)
}
