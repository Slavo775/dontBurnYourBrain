import DontBurnCore
import Foundation
import Testing

/// Card #258: what a burst of `PostToolUse`, one per tool of a working
/// session, does and leaves alone.
@MainActor
struct SessionBurstTests {
    @Test func `a thousand tools of a working session change no session, and its stretch goes on`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        try desk.send(0, "SessionStart")
        try desk.send(1, "UserPromptSubmit")
        try desk.report(2, "ACM-412")
        let before = desk.monitor.currentSessions()

        for number in 0 ..< 1000 {
            try desk.send(3 + Double(number) / 100, "PostToolUse", Sample.acme, ["tool_name": "Read"])
        }

        #expect(desk.monitor.currentSessions() == before)
        try desk.send(60, "Stop")
        #expect(AgentDesk.lines(desk.monitor.agentTime) == ["ACM-412 2–60"])
    }

    @Test func `changes within a second are saved together, the last one too`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        try desk.send(0, "SessionStart")
        // The first change is saved at once.
        #expect(SessionStore.load(in: desk.folder).sessions.map(\.id) == [Sample.acme])

        try desk.send(1, "SessionStart", Sample.globex, in: "/code/acme-mobile")
        try desk.send(2, "UserPromptSubmit", Sample.globex, in: "/code/acme-mobile")
        #expect(SessionStore.load(in: desk.folder).sessions.count == 1)
        desk.monitor.saveNow()

        let saved = SessionStore.load(in: desk.folder).sessions
        #expect(saved == desk.monitor.currentSessions())
        #expect(saved.map(\.id) == [Sample.acme, Sample.globex])
        #expect(saved.last?.state(at: second(2)) == .working)
    }

    @Test func `old agent time goes with an event, but is looked for at most once a minute`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        let old = TimeInterval(AgentTimeLog.keepingDays * 24 * 60 * 60)
        try desk.send(0, "SessionStart")
        try desk.send(1, "UserPromptSubmit")
        try desk.report(1, "ACM-412")
        try desk.send(100, "Stop")
        #expect(desk.monitor.agentTime.stretches.count == 1)

        // Still kept, and looked for here.
        try desk.send(old + 90, "PostToolUse")
        #expect(desk.monitor.agentTime.stretches.count == 1)
        // Too old by now, but it was looked for less than a minute ago.
        try desk.send(old + 101, "PostToolUse")
        #expect(desk.monitor.agentTime.stretches.count == 1)
        try desk.send(old + 150, "PostToolUse")

        #expect(desk.monitor.agentTime.stretches.isEmpty)
    }
}
