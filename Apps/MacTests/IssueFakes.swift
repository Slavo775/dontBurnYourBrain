import DontBurnCore
import Foundation
import Observation
import Security
import SwiftData
import Synchronization
import Testing

/// A hook channel that opens nothing: the test hands the monitor each message.
final class FakeChannel: HookMessageReceiving {
    private var receive: (@MainActor (HookEvent, Date) -> Void)?
    /// Whether the monitor holds it open.
    private(set) var isOpen = false
    /// How often it was opened.
    private(set) var openings = 0

    func start(receiving receive: @escaping @MainActor (HookEvent, Date) -> Void) throws {
        self.receive = receive
        isOpen = true
        openings += 1
    }

    func stop() {
        isOpen = false
    }

    /// Hands `message` to the monitor at `time`, as the hook tool's message
    /// arrives: one the app refuses gets no further than the channel.
    @MainActor
    func send(_ message: Data, at time: Date = Sample.start) {
        guard let event = try? HookEvent.decode(message) else { return }
        receive?(event, time)
    }
}

/// A tracker that only looks issues up: it finds the issues in `found` by
/// key, and with a `failure` fails the lookup of every other key. It keeps
/// each key it was asked about, and those whose lookup was cancelled. The
/// first lookup waits on the first of `holds` until the test lets it go on,
/// the second on the second, and those past the last go on at once.
final class LookUpTracker: IssueTracking {
    let capabilities: Set<TrackerCapability> = [.lookUp]
    private let found: [String: DontBurnCore.Issue]
    private let failure: IssueTrackerError?
    private let holds: [Hold]
    private let log = Mutex(Log())
    /// One element as each lookup ends, read by ``waitUntilEnded(_:sourceLocation:)``.
    private let ends = AsyncStream<Void>.makeStream()

    private struct Log {
        var asked: [String] = []
        var cancelled: [String] = []
        var ended = 0
    }

    init(found: [DontBurnCore.Issue] = [], failure: IssueTrackerError? = nil, holds: [Hold] = []) {
        self.found = Dictionary(uniqueKeysWithValues: found.map { ($0.key, $0) })
        self.failure = failure
        self.holds = holds
    }

    /// The keys asked about, in order.
    var asked: [String] {
        log.withLock { $0.asked }
    }

    /// The keys whose lookup was cancelled before it answered.
    var cancelled: [String] {
        log.withLock { $0.cancelled }
    }

    /// How many lookups have answered, or failed.
    var ended: Int {
        log.withLock { $0.ended }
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
        let call = log.withLock { log in
            log.asked.append(reference)
            return log.asked.count
        }
        if call <= holds.count {
            await holds[call - 1].wait()
        }
        if Task.isCancelled {
            log.withLock { $0.cancelled.append(reference) }
        }
        defer {
            log.withLock { $0.ended += 1 }
            ends.continuation.yield()
        }
        if let issue = found[reference] {
            return issue
        }
        if let failure {
            throw failure
        }
        return nil
    }

    /// Returns once `count` lookups have answered, or failed. It waits for
    /// each lookup's end, never for a time or a count of yields. The column
    /// takes the answer after that, on the main actor.
    ///
    /// When the test is cancelled first, as its time limit does, it stops
    /// waiting and fails, so a lookup that never ends fails the test instead
    /// of hanging the run.
    func waitUntilEnded(_ count: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        for await _ in ends.stream where ended >= count {
            return
        }
        Testing.Issue.record("Only \(ended) of \(count) lookups ended", sourceLocation: sourceLocation)
    }
}

/// The session column over a monitor fed through a fake channel, with the
/// sample projects in memory: Web shop, with Acme's Jira, holds
/// `/code/acme-web`, and Mobile app, with no tracker, `/code/acme-mobile`.
/// Every tracker is `tracker`. The sessions are saved in a temporary folder,
/// which ``remove()`` takes away. Each session's `claude` is this test's own
/// process, so it counts as running.
@MainActor
struct IssueDesk {
    let column: SessionColumn
    let channel = FakeChannel()
    let tracker: LookUpTracker
    let folder: URL

    /// Every desk's stores, kept for the whole run: a column's task can still
    /// look at its projects after its test ended, and SwiftData resets the
    /// models of a container that is gone.
    private static var keptStores: [(synced: ModelContainer, local: ModelContainer)] = []

    /// With a `maker`, every tracker the column asks for is made by it, and
    /// with a `mobileScope`, Mobile app has Web shop's account in that scope.
    init(tracker: LookUpTracker, maker: TrackerMaker? = nil, mobileScope: String? = nil) throws {
        self.tracker = tracker
        folder = FileManager.default.temporaryDirectory.appending(path: "DontBurnTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let monitor = SessionMonitor(directory: folder, receiver: channel)
        monitor.start()
        let stores = try (synced: ModelStore.inMemory(), local: ModelStore.localInMemory())
        Self.keptStores.append(stores)
        try SampleData.seed(into: stores.synced.mainContext, now: Sample.start)
        let projects = try stores.synced.mainContext.fetch(FetchDescriptor<Project>())
        let folders = ProjectFolders(context: stores.local.mainContext)
        for (name, path) in [("Web shop", "/code/acme-web"), ("Mobile app", "/code/acme-mobile")] {
            try folders.add(path, to: #require(projects.first { $0.name == name }), among: projects)
        }
        if let mobileScope {
            let webShop = try #require(projects.first { $0.name == "Web shop" })
            let mobileApp = try #require(projects.first { $0.name == "Mobile app" })
            mobileApp.trackerAccount = webShop.trackerAccount
            mobileApp.trackerScope = mobileScope
        }
        let focus = TerminalFocus(
            isSample: false, adapters: [], isInstalled: { _ in false }, readPermission: { _ in .allowed },
            isScreenLocked: { false },
        )
        column = SessionColumn(
            monitor: monitor, focus: focus, container: stores.synced, localContainer: stores.local,
            fixedTime: Sample.start,
            tracker: { account, scope, _ in
                maker?.make(account, scope)
                    ?? IssuePicker.Tracker(name: account.displayName, kind: account.kind, adapter: .success(tracker))
            },
            readHooks: { [] },
        )
    }

    /// Takes the temporary folder away.
    func remove() {
        // A folder of this test's own, so a failure to remove it only leaves it for the system to clear.
        try? FileManager.default.removeItem(at: folder)
    }

    /// The session `id` starts in `folder`.
    func start(_ id: String, in folder: String = "/code/acme-web") throws {
        try send(["hook_event_name": "SessionStart", "session_id": id, "cwd": folder, "source": "startup"])
    }

    /// The agent of the session `id` reports `key`, with `title`, from the
    /// session's own process, or from `processID`.
    func report(_ id: String, _ key: String, title: String = "Agent's title", processID: Int32 = getpid()) throws {
        let event = try HookEvent(issue: IssueReport(key: key, title: title), sessionID: id, processID: processID)
        try channel.send(JSONEncoder().encode(event))
    }

    /// The session `id` sends its event `name`.
    func send(_ name: String, _ id: String, in folder: String = "/code/acme-web") throws {
        try send(["hook_event_name": name, "session_id": id, "cwd": folder])
    }

    private func send(_ object: [String: Any]) throws {
        var object = object
        object["claude_pid"] = getpid()
        try channel.send(JSONSerialization.data(withJSONObject: object))
    }

    /// The current issue of the session `id`, as the monitor keeps it now.
    func current(_ id: String) -> SessionIssue? {
        column.monitor?.currentSessions().first { $0.id == id }?.issues?.current
    }

    /// The sessions as saved in the temporary folder, with what still waits for its save.
    func saved() -> SessionStore {
        column.monitor?.saveNow()
        return SessionStore.load(in: folder)
    }
}

/// Makes the column's trackers, as the app's `TrackerConnections` does, and
/// keeps each call: every one fails, as a sign-in the Keychain did not give,
/// while `fails` is true, and otherwise gives `adapter`.
@MainActor
final class TrackerMaker {
    var fails: Bool
    let adapter: any IssueTracking
    /// Each call, as the account's name and the scope.
    private(set) var calls: [String] = []

    init(fails: Bool, adapter: any IssueTracking = LookUpTracker()) {
        self.fails = fails
        self.adapter = adapter
    }

    func make(_ account: TrackerAccount, _ scope: String?) -> IssuePicker.Tracker {
        calls.append("\(account.displayName) \(scope ?? "no scope")")
        return IssuePicker.Tracker(
            name: account.displayName, kind: account.kind,
            adapter: fails ? .failure(SecretStoreError.keychain(errSecAuthFailed)) : .success(adapter),
        )
    }
}

extension SessionColumn {
    /// Returns once `condition` holds: at once when it holds already, or after
    /// the change of ``list`` that makes it hold, as when the column took a
    /// lookup's answer. It waits for those changes, never for a time or a
    /// count of yields, so a busy machine only makes it later.
    ///
    /// When the test is cancelled first, as its time limit does, it stops
    /// waiting and fails, so a change that never comes fails the test instead
    /// of hanging the run.
    func waitUntil(_ condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async {
        let (changes, changed) = AsyncStream<Void>.makeStream()
        // The first look, before any change.
        changed.yield()
        for await _ in changes {
            if condition() {
                return
            }
            // Called once, at the next change, which comes from the main actor
            // like this test. So the test goes on only after the column's step
            // that made the change, such as taking a lookup's answer, has ended.
            withObservationTracking { _ = list } onChange: { changed.yield() }
        }
        Testing.Issue.record("The column never got there", sourceLocation: sourceLocation)
    }
}
