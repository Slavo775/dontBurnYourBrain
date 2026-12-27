import DontBurnCore
import Foundation
import SwiftData
import Synchronization
import Testing

// Card #275: when the app writes time by itself. What it writes, and what it
// leaves to the owner, is tested in the package, see `TimeByItselfTests`.

/// The sample Tasks app, which keeps the name of each call that changes something.
private final class LoggedTasksApp: IssueTracking {
    let capabilities = TrackerKind.tasksApp.capabilities
    private let sample = SampleData.tracker(for: .tasksApp)
    private let log = Mutex<[String]>([])

    /// Each change so far, such as `add T-42 30` with the minutes it has then.
    var changes: [String] {
        log.withLock { $0 }
    }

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

    func issue(for reference: String) async throws -> DontBurnCore.Issue? {
        try await sample.issue(for: reference)
    }

    func addWorklog(_ draft: WorklogDraft, to issueKey: String) async throws -> Worklog {
        log.withLock { $0.append("add \(issueKey) \(draft.seconds / 60)") }
        return try await sample.addWorklog(draft, to: issueKey)
    }

    func addWorklog(
        _ draft: WorklogDraft, for topic: TimeTopic, onto issueKey: String?, in scope: String,
    ) async throws -> CopiedWorklog {
        log.withLock { $0.append("copy \(topic.title) \(draft.seconds / 60)") }
        return try await sample.addWorklog(draft, for: topic, onto: issueKey, in: scope)
    }

    func updateWorklog(_ id: String, on issueKey: String, seconds: Int, comment: String) async throws -> Worklog {
        log.withLock { $0.append("update \(issueKey) \(seconds / 60)") }
        return try await sample.updateWorklog(id, on: issueKey, seconds: seconds, comment: comment)
    }

    func removeWorklog(_ id: String, from issueKey: String) async throws {
        log.withLock { $0.append("remove \(issueKey)") }
        try await sample.removeWorklog(id, from: issueKey)
    }

    func worklog(_ id: String, on issueKey: String) async throws -> Worklog? {
        try await sample.worklog(id, on: issueKey)
    }

    func worklog(matching draft: WorklogDraft, on issueKey: String, besides ids: Set<String>) async throws -> Worklog? {
        try await sample.worklog(matching: draft, on: issueKey, besides: ids)
    }
}

/// A clock whose sleeps end at once, so no test waits, and that keeps how long each was to be.
private final class NoWaitClock: Clock {
    private let log = Mutex<[Duration]>([])

    var now: ContinuousClock.Instant {
        ContinuousClock.now
    }

    var minimumResolution: Duration {
        .zero
    }

    /// How many sleeps began.
    var count: Int {
        log.withLock { $0.count }
    }

    /// The longest sleep so far.
    var longest: Duration? {
        log.withLock { $0.max() }
    }

    func sleep(until deadline: ContinuousClock.Instant, tolerance _: Duration?) async throws {
        let length = now.duration(to: deadline)
        log.withLock { $0.append(length) }
        try Task.checkCancellation()
    }
}

/// The sample data with Globex's data platform on the sample Tasks app, and
/// what writes its time by itself.
@MainActor
private final class WritingDesk {
    let app = LoggedTasksApp()
    let clock = NoWaitClock()
    let setting: WritesTimeSetting
    let sender: WorklogSender
    /// Kept for the whole test: SwiftData resets the models of a container that is gone.
    let container: ModelContainer
    let globex: Workspace
    let project: Project
    /// One element each time the sender is free again, as after each write.
    private let freed = AsyncStream<Void>.makeStream()
    private var writing: TimeWriting?

    static let footer = SampleData.tasksAppTasks[0]
    static let nightlyImport = SampleData.tasksAppTasks[1]

    /// The desk at ``Sample/start``, with the switch on since `days` days before, or off with `nil`.
    init(onSince days: Int?) throws {
        container = try ModelStore.inMemory()
        let context = container.mainContext
        try SampleData.seed(into: context, now: Sample.start)
        let account = try TrackerAccountRoster(context: context, secrets: InMemorySecrets())
            .connectTasksApp(at: SampleData.tasksAppAddress, scopes: [])
        globex = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Globex" })
        project = try #require(globex.projects?.first { $0.name == "Data platform" })
        project.useTracker(account)
        try context.save()
        setting = WritesTimeSetting(defaults: nil)
        if let days {
            setting.turn(on: true, at: Self.day(-days))
        }
        sender = WorklogSender(context: context, timeZone: .current) { [app] _ in app }
        writing = TimeWriting(
            context: context, sender: sender, setting: setting, clock: clock, now: { Self.day(0) },
        )
        // After its own, so the desk hears of a write once it is over.
        let follow = sender.onFree
        sender.onFree = { [freed] in
            follow?()
            freed.continuation.yield()
        }
    }

    var context: ModelContext {
        container.mainContext
    }

    /// Two in the afternoon, `days` days after the sample's day.
    static func day(_ days: Int, _ hour: Int = 14, _ minute: Int = 0) -> Date {
        let calendar = Calendar.current
        let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: Sample.start)) ?? .distantPast
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? .distantPast
    }

    /// Returns once the sender is free `count` times again.
    func untilFree(_ count: Int = 1) async {
        var left = count
        for await _ in freed.stream {
            left -= 1
            if left == 0 {
                return
            }
        }
        Testing.Issue.record("The sender was never free")
    }

    /// Tracks `minutes` on `issue` from `hour` on, `days` days after today, in one save.
    @discardableResult
    func track(
        _ minutes: Int, on issue: DontBurnCore.Issue = footer, day days: Int = 0, at hour: Int,
    ) throws -> TimeEntry {
        let entry = try track(minutes, of: project, day: days, at: hour)
        try entry.link(issue, from: project.trackerAccount)
        try context.save()
        return entry
    }

    /// Tracks `minutes` of `project` on no issue, and saves nothing.
    @discardableResult
    func track(_ minutes: Int, of project: Project, day days: Int, at hour: Int) throws -> TimeEntry {
        let entry = TimeEntry(
            workspace: globex, start: Self.day(days, hour), end: Self.day(days, hour, minutes), source: .manual,
        )
        context.insert(entry)
        try entry.assign(project)
        return entry
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TimeWritingTests {
    @Test func `it writes when the app starts, and after each kind of change, however old the day`() async throws {
        let desk = try WritingDesk(onSince: 40)
        try desk.track(30, at: 8)
        await desk.untilFree()
        #expect(desk.app.changes == ["add T-42 30"])
        #expect(try #require(desk.clock.longest) > .seconds(2))

        let old = try desk.track(20, day: -30, at: 8)
        await desk.untilFree()
        #expect(desk.app.changes.last == "add T-42 20")

        let editor = EntryEditor(context: desk.context)
        var draft = EntryDraft(old, now: WritingDesk.day(0))
        draft.end = WritingDesk.day(-30, 8, 50)
        try editor.update(old, to: draft, at: WritingDesk.day(0))
        await desk.untilFree()
        #expect(desk.app.changes.last == "update T-42 50")

        draft.issue = WritingDesk.nightlyImport
        try editor.update(old, to: draft, at: WritingDesk.day(0))
        await desk.untilFree()
        #expect(Set(desk.app.changes.suffix(2)) == ["add T-38 50", "remove T-42"])

        try editor.delete(old, at: WritingDesk.day(0))
        await desk.untilFree()
        #expect(desk.app.changes.last == "remove T-38")
    }

    @Test func `several changes are one write, and what it saves itself starts no other`() async throws {
        let desk = try WritingDesk(onSince: 0)
        try desk.track(30, at: 8)
        try desk.track(15, at: 9)
        try desk.track(10, at: 10)
        await desk.untilFree()
        #expect(desk.app.changes == ["add T-42 55"])

        let pauses = desk.clock.count
        desk.globex.name = "Globex Corporation"
        try desk.context.save()
        try desk.track(5, at: 11)
        await desk.untilFree()
        #expect(desk.app.changes == ["add T-42 55", "update T-42 60"])
        // One for the entry, and none for the first write's saves or for the workspace's name.
        #expect(desk.clock.count == pauses + 1)
    }

    @Test func `off it writes nothing, and switched on it writes from today on`() async throws {
        let desk = try WritingDesk(onSince: nil)
        try desk.track(30, day: -1, at: 8)
        try desk.track(20, at: 8)
        #expect(desk.clock.count == 0)

        desk.setting.turn(on: true, at: WritingDesk.day(0))
        await desk.untilFree()
        #expect(desk.app.changes == ["add T-42 20"])

        desk.setting.turn(on: false, at: WritingDesk.day(0))
        let pauses = desk.clock.count
        try desk.track(20, at: 9)
        #expect(desk.clock.count == pauses)
        #expect(desk.app.changes == ["add T-42 20"])
    }

    @Test func `asked to try again, it writes the days it is given too, however old`() async throws {
        let desk = try WritingDesk(onSince: nil)
        try desk.track(20, day: -30, at: 8)
        desk.setting.turn(on: true, at: WritingDesk.day(-40))
        await desk.untilFree()
        #expect(desk.app.changes.isEmpty)

        desk.setting.tryAgain([WritingDesk.day(-30)])
        await desk.untilFree()
        #expect(desk.app.changes == ["add T-42 20"])
    }

    @Test func `switched on again, it brings what a second tracker missed meanwhile, however old`() async throws {
        let desk = try WritingDesk(onSince: 0)
        let website = Project(name: "Website", workspace: desk.globex)
        desk.context.insert(website)
        try TimeCopyRoster(context: desk.context).start(
            website, in: "website", of: #require(desk.project.trackerAccount), at: WritingDesk.day(-40),
            calendar: .current,
        )
        await desk.untilFree()
        let today = Calendar.current.startOfDay(for: WritingDesk.day(0))
        #expect(try desk.context.fetch(FetchDescriptor<TimeCopyPlace>()).allSatisfy { $0.waitsSince == today })

        desk.setting.turn(on: false, at: WritingDesk.day(0))
        try desk.track(25, of: website, day: -30, at: 8)
        try desk.context.save()
        #expect(desk.app.changes.isEmpty)
        desk.setting.turn(on: true, at: WritingDesk.day(0))
        await desk.untilFree()
        #expect(desk.app.changes == ["copy  25"])
    }

    @Test func `under the sheet it waits, and goes on once the sheet is closed`() async throws {
        let desk = try WritingDesk(onSince: 0)
        await desk.untilFree()
        desk.sender.isAsking = true
        try desk.track(30, at: 8)
        #expect(desk.app.changes.isEmpty)

        desk.sender.isAsking = false
        // Once as the sheet closes, and once more after the write.
        await desk.untilFree(2)
        #expect(desk.app.changes == ["add T-42 30"])
    }
}

@MainActor
struct WritesTimeSettingTests {
    private let name = "WritesTimeSettingTests.\(UUID().uuidString)"

    @Test func `it is off at first, kept as trackers.writesTimeSince, and on again keeps its first day`() throws {
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let setting = WritesTimeSetting(defaults: defaults)
        var changes = 0
        setting.onChange = { _ in changes += 1 }
        #expect(setting.since == nil)

        setting.turn(on: true, at: Sample.start)
        let first = Calendar.current.startOfDay(for: Sample.start)
        #expect(defaults.object(forKey: "trackers.writesTimeSince") as? Date == first)
        setting.turn(on: true, at: Sample.start.addingTimeInterval(7 * 24 * 60 * 60))
        #expect(WritesTimeSetting(defaults: defaults).since == first)

        setting.turn(on: false, at: Sample.start)
        #expect(defaults.object(forKey: WritesTimeSetting.key) == nil)
        #expect(changes == 2)

        defaults.set("yes", forKey: WritesTimeSetting.key)
        #expect(WritesTimeSetting(defaults: defaults).since == nil)
    }
}
