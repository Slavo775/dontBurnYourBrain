import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #147: a stand-in agent session reports ACM-412 through the hook
// channel, and the monitor keeps how long it worked, saves it next to the
// sessions, and keeps a dismissed proposal dismissed after a restart. The
// channel is a fake that the test feeds with fixed times, the stores are the
// sample set in memory, and the files live in a temporary folder.

/// A hook channel that opens nothing: the test hands the monitor each message with the time it came.
private final class ClockedChannel: HookMessageReceiving {
    private var receive: (@MainActor (Data, Date) -> Void)?

    func start(receiving receive: @escaping @MainActor (Data, Date) -> Void) throws {
        self.receive = receive
    }

    func stop() {}

    @MainActor
    func send(_ message: Data, at time: Date) {
        receive?(message, time)
    }
}

/// Gregorian in UTC, so the day of each instant does not hang on the Mac's time zone.
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// The instant `seconds` after ``Sample/start``.
private func second(_ seconds: TimeInterval) -> Date {
    Sample.start.addingTimeInterval(seconds)
}

/// A monitor over a temporary folder, fed through a ``ClockedChannel``, with
/// the sample projects in memory: Web shop, on Acme's Jira, holds
/// `/code/acme-web`, and Mobile app, with no tracker, `/code/acme-mobile`.
/// Each session's project comes from those folders, as the app's own wiring
/// takes it. Each session's `claude` is this test's own process.
@MainActor
private struct AgentDesk {
    let monitor: SessionMonitor
    let channel = ClockedChannel()
    let folder: URL
    let synced: ModelContainer
    let local: ModelContainer

    /// Every desk's stores, kept for the whole run, as SwiftData resets the
    /// models of a container that is gone.
    private static var keptStores: [ModelContainer] = []

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "DontBurnTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        synced = try ModelStore.inMemory()
        local = try ModelStore.localInMemory()
        Self.keptStores += [synced, local]
        try SampleData.seed(into: synced.mainContext, now: Sample.start)
        let projects = try synced.mainContext.fetch(FetchDescriptor<Project>())
        let folders = ProjectFolders(context: local.mainContext)
        for (name, path) in [("Web shop", "/code/acme-web"), ("Mobile app", "/code/acme-mobile")] {
            try folders.add(path, to: #require(projects.first { $0.name == name }), among: projects)
        }
        monitor = SessionMonitor(directory: folder, receiver: channel)
        monitor.project = { [folders] session in
            // A store that cannot be read gives no project, as in the app.
            try? session.project(in: folders, among: projects)?.id
        }
        monitor.start()
    }

    /// Takes the temporary folder away.
    func remove() {
        // A folder of this test's own, so a failure to remove it only leaves it for the system to clear.
        try? FileManager.default.removeItem(at: folder)
    }

    /// The session `id` in `folder` sends its event `name`, with `fields`, at `seconds`.
    func send(
        _ seconds: TimeInterval, _ name: String, _ id: String = Sample.acme, in folder: String = "/code/acme-web",
        _ fields: [String: Any] = [:],
    ) throws {
        var object: [String: Any] = ["hook_event_name": name, "session_id": id, "cwd": folder, "claude_pid": getpid()]
        object.merge(fields) { $1 }
        try channel.send(JSONSerialization.data(withJSONObject: object), at: second(seconds))
    }

    /// The agent of the session `id` reports `key` at `seconds`, as `dontburn-hook issue` sends it.
    func report(_ seconds: TimeInterval, _ key: String, _ id: String = Sample.acme) throws {
        let issue = try IssueReport(key: key, title: "Agent's title")
        let event = HookEvent(issue: issue, sessionID: id, processID: getpid())
        try channel.send(JSONEncoder().encode(event), at: second(seconds))
    }

    /// The proposals of the monitor's agent time at `seconds`, as the window reads them.
    func proposed(at seconds: TimeInterval = 3600) throws -> ProposedTime {
        try ProposedTime(
            log: monitor.agentTime, ownMinutes: monitor.proposals.ownMinutes, in: synced.mainContext,
            now: second(seconds), calendar: utc,
        ) { SampleData.tracker(for: $0.kind).capabilities.contains(.keepTime) }
    }

    /// The agent time saved in the temporary folder.
    func saved() -> AgentTimeLog {
        AgentTimeLog.load(in: folder)
    }

    /// Each stretch of `log` as `key start–end` in seconds from ``Sample/start``, with ` cut`.
    static func lines(_ log: AgentTimeLog) -> [String] {
        log.stretches.map {
            let start = Int($0.start.timeIntervalSince(Sample.start))
            let end = Int($0.end.timeIntervalSince(Sample.start))
            return "\($0.issueKey) \(start)–\(end)\($0.isCut ? " cut" : "")"
        }
    }
}

@MainActor
struct ProposalMonitorTests {
    @Test func `a stand-in session that reports ACM-412 is proposed with its agent time and his own`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }

        try desk.send(0, "SessionStart", in: "/code/acme-web", ["source": "startup"])
        try desk.send(10, "UserPromptSubmit")
        try desk.report(20, "ACM-412")
        try desk.send(200, "PostToolUse")
        try desk.send(620, "Stop")

        #expect(AgentDesk.lines(desk.monitor.agentTime) == ["ACM-412 20–620"])
        let webShop = try #require(
            try desk.synced.mainContext.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" },
        )
        #expect(desk.monitor.agentTime.stretches.map(\.projectID) == [webShop.id])
        // The Stop ended the stretch, so it was saved at once.
        #expect(desk.saved() == desk.monitor.agentTime)
        let proposal = try #require(try desk.proposed().proposals.first)
        #expect(proposal.issueKey == "ACM-412")
        #expect(proposal.agentTime == 10 * 60)
        #expect(proposal.ownTime == 15 * 60)
        #expect(proposal.total == 30 * 60)
    }

    @Test func `a dismissed proposal stays gone after a restart, and the agent time stays`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        try desk.send(10, "UserPromptSubmit")
        try desk.report(20, "ACM-412")
        try desk.send(620, "Stop")
        let id = try #require(try desk.proposed().proposals.first).id

        desk.monitor.close(id)
        #expect(try desk.proposed().days.isEmpty)

        let restarted = SessionMonitor(directory: desk.folder, receiver: ClockedChannel(), now: second(3600))
        #expect(restarted.agentTime.closed == [id])
        #expect(AgentDesk.lines(restarted.agentTime) == ["ACM-412 20–620"])
        let proposed = try ProposedTime(
            log: restarted.agentTime, ownMinutes: 15, in: desk.synced.mainContext, now: second(3600),
            calendar: utc,
        ) { SampleData.tracker(for: $0.kind).capabilities.contains(.keepTime) }
        #expect(proposed.days.isEmpty)
    }

    @Test func `ACM-413 in Mobile app is kept, but never proposed, as its project keeps no time`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        try desk.send(10, "UserPromptSubmit", Sample.globex, in: "/code/acme-mobile")
        try desk.report(20, "ACM-413", Sample.globex)
        try desk.send(620, "Stop", Sample.globex, in: "/code/acme-mobile")

        #expect(AgentDesk.lines(desk.monitor.agentTime) == ["ACM-413 20–620"])
        #expect(try desk.proposed().days.isEmpty)
    }

    @Test func `a session outside every project's folder keeps no agent time and writes no file`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        try desk.send(10, "UserPromptSubmit", in: "/code/globex-data")
        try desk.report(20, "GLX-88")
        try desk.send(620, "Stop", in: "/code/globex-data")

        #expect(desk.monitor.agentTime.stretches.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: desk.folder.appending(path: AgentTimeLog.fileName).path))
    }

    @Test func `a stretch that only goes on is shown and saved at most once a minute`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        try desk.send(10, "UserPromptSubmit")
        try desk.report(20, "ACM-412")
        #expect(AgentDesk.lines(desk.saved()) == ["ACM-412 20–20"])

        try desk.send(50, "PostToolUse")
        try desk.send(79, "PostToolUse")
        // What the window reads changes only with what is saved.
        #expect(AgentDesk.lines(desk.monitor.agentTime) == ["ACM-412 20–20"])
        #expect(AgentDesk.lines(desk.saved()) == ["ACM-412 20–20"])

        try desk.send(80, "PostToolUse")
        #expect(AgentDesk.lines(desk.monitor.agentTime) == ["ACM-412 20–80"])
        #expect(AgentDesk.lines(desk.saved()) == ["ACM-412 20–80"])
    }

    @Test func `the sample monitor shows the sample agent time and takes no event, a real one shows none`() throws {
        let desk = try AgentDesk()
        defer { desk.remove() }
        let projects = try desk.synced.mainContext.fetch(FetchDescriptor<Project>())
        let sampleTime = SessionScenario.list.agentTime(projects: projects, now: Sample.start)
        let channel = ClockedChannel()
        let sample = try SessionMonitor(sample: Sample.store(), receiver: channel)
        sample.start()
        #expect(sample.agentTime == AgentTimeLog())

        sample.showSample(sampleTime)
        try channel.send(
            JSONSerialization.data(withJSONObject: [
                "hook_event_name": "UserPromptSubmit", "session_id": Sample.acme, "cwd": "/code/acme-web",
                "claude_pid": getpid(),
            ]),
            at: second(10),
        )
        desk.monitor.showSample(sampleTime)

        #expect(sample.agentTime == sampleTime)
        #expect(desk.monitor.agentTime == AgentTimeLog())
    }

    @Test func `proposals are on with 15 minutes of his own until he changes them`() {
        let settings = ProposalSettings(defaults: nil)
        #expect(settings.isOn)
        #expect(settings.ownMinutes == 15)

        settings.isOn = false
        settings.ownMinutes = 40
        #expect(!settings.isOn)
        #expect(settings.ownMinutes == 40)
    }
}
