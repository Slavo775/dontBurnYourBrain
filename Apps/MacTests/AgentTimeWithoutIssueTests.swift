import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #213: the monitor keeps agent time without an issue only for a
// project it is told keeps it, and records none while proposals are off.
// Card #214: it is proposed under its summary. With a folder for their agent
// time, the sample sessions take their own messages and no one else's, for
// the Dev check.

extension AgentDesk {
    /// The agent of the session `id` reports `sentence` at `seconds`, as
    /// `dontburn-hook topic` sends it.
    func topic(_ seconds: TimeInterval, _ sentence: String, _ id: String = Sample.acme) throws {
        let event = HookEvent(topic: sentence, sessionID: id, processID: getpid())
        try channel.send(JSONEncoder().encode(event), at: second(seconds))
    }

    /// The identifier of the sample project Web shop, on Acme's Jira.
    func webShop() throws -> UUID {
        try #require(synced.mainContext.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" }).id
    }
}

@MainActor
struct AgentTimeWithoutIssueTests {
    @Test func `time without an issue is kept once its project keeps it, proposed under its summary, and not while off`(
    ) throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        try desk.send(10, "UserPromptSubmit")
        try desk.topic(20, "Fix the checkout redirect loop")
        try desk.send(100, "PostToolUse")
        #expect(desk.monitor.agentTime.stretches.isEmpty)

        let webShop = try desk.webShop()
        desk.monitor.keepsTimeWithoutIssue = { $0 == webShop }
        try desk.send(200, "PostToolUse")
        try desk.send(300, "PostToolUse")
        #expect(AgentDesk.lines(desk.monitor.agentTime) == ["- 200–300"])
        #expect(desk.monitor.agentTime.stretches.first?.summary == "Fix the checkout redirect loop")
        #expect(try desk.proposed().proposals.map(\.issueKey) == ["summary:fix the checkout redirect loop"])
        #expect(desk.saved() == desk.monitor.agentTime)

        desk.monitor.proposals.isOn = false
        try desk.send(400, "PostToolUse")
        try desk.topic(450, "Write the order history tests")
        try desk.send(500, "PostToolUse")

        #expect(AgentDesk.lines(desk.monitor.agentTime) == ["- 200–300 cut"])
        #expect(desk.saved() == desk.monitor.agentTime)
    }

    @Test func `with a folder for their agent time, the sample sessions take their own messages only`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        let webShop = try desk.webShop()
        let folder = desk.folder.appending(path: "sample", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let channel = ClockedChannel()
        let sample = try SessionMonitor(sample: Sample.store(), receiver: channel, agentTimeFolder: folder)
        sample.project = { $0.id == Sample.acme ? webShop : nil }
        sample.keepsTimeWithoutIssue = { _ in true }
        sample.start()
        let send = { (seconds: TimeInterval, name: String, id: String, processID: Int32) in
            let object: [String: Any] = [
                "hook_event_name": name, "session_id": id, "cwd": "/code/acme-web", "claude_pid": processID,
            ]
            try channel.send(JSONSerialization.data(withJSONObject: object), at: second(seconds))
        }

        // Another process with the Acme session's id, and a session that is no sample.
        try send(10, "UserPromptSubmit", Sample.acme, getpid())
        try send(20, "UserPromptSubmit", "made-up-session", 30001)
        #expect(sample.agentTime.stretches.isEmpty)
        #expect(sample.currentSessions().map(\.id) == Sample.all)

        try send(30, "UserPromptSubmit", Sample.acme, 30001)
        let topic = HookEvent(topic: "Fix the checkout redirect loop", sessionID: Sample.acme, processID: 30001)
        try channel.send(JSONEncoder().encode(topic), at: second(40))
        try send(100, "Stop", Sample.acme, 30001)

        #expect(AgentDesk.lines(sample.agentTime) == ["- 30–40", "- 40–100"])
        #expect(sample.agentTime.stretches.map(\.summary) == [nil, "Fix the checkout redirect loop"])
        #expect(AgentTimeLog.load(in: folder) == sample.agentTime)
        // The sessions are saved at most once a second, so the last change may still wait.
        sample.saveNow()
        #expect(SessionStore.load(in: folder).sessions.first { $0.id == Sample.acme }?.topic != nil)
    }
}
