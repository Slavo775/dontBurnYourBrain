@testable import DontBurnCore
import Foundation
import Synchronization
import Testing

// Card #189's desk: an IssueTitles whose trackers are made by a stand-in that
// writes each make down, and a tracker that holds every lookup until the test
// lets it go.

/// ACM-436's title in Acme's sample Jira.
let paymentTitle = "Payment page times out on slow networks"

/// Makes the trackers ``IssueTitles`` asks for, as the app makes them from
/// an account's sign-in, and writes each make down as `account scope`, such
/// as `Acme Jira ACM`. An account in ``refused`` cannot be made, as after a
/// denied Keychain read.
@MainActor
final class TitleDesk {
    let jira = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
    let globex = TrackerAccount(kind: .jira, baseAddress: "https://globex.example", displayName: "Globex Jira")
    var tracker: any IssueTracking
    var refused: Set<UUID> = []
    private(set) var makes: [String] = []

    private(set) lazy var titles = IssueTitles { [unowned self] account, scope in
        makes.append("\(account.displayName) \(scope ?? "-")")
        guard !refused.contains(account.id) else { throw IssueTrackerError.signInRefused }
        return tracker
    }

    init(_ tracker: any IssueTracking) {
        self.tracker = tracker
    }

    /// A row of `key` with `title` of its own, `nil` for none, in Acme's Jira
    /// unless `account` says otherwise, in `scope`.
    func row(
        _ key: String, title: String? = nil, account: TrackerAccount? = nil, scope: String = "ACM",
    ) -> IssueTitles.Wanted {
        IssueTitles.Wanted(key: key, ownTitle: title, account: account ?? jira, scope: scope)
    }

    /// Starts an opening and looks `rows` up, as a page that appears does,
    /// and returns once the lookups ended.
    func open(_ rows: [IssueTitles.Wanted]) async throws {
        titles.beginOpening()
        try await ended(titles.lookUp(rows))
    }
}

/// Waits until `lookups` end, or until the test is cancelled, as its time
/// limit does, so lookups that never end fail the test instead of hanging
/// the run.
@MainActor
func ended(_ lookups: Task<Void, Never>) async throws {
    let (end, ending) = AsyncStream<Void>.makeStream()
    // Apart from the test's task, so a cancelled test stops waiting even when the lookups never end.
    Task {
        await lookups.value
        ending.finish()
    }
    for await _ in end {}
    try #require(!Task.isCancelled, "The lookups never ended")
}

/// Acme's sample Jira, which holds every lookup until ``releaseOldest()``
/// and counts the lookups it holds at once.
final class GateTracker: IssueTracking {
    private struct State {
        var held: [CheckedContinuation<Void, Never>] = []
        var entered = 0
        var holding = 0
        var most = 0
    }

    let capabilities: Set<TrackerCapability> = [.lookUp]
    /// One element each time a lookup is held, after it is kept, so a
    /// release that follows always finds it.
    let holds: AsyncStream<Void>
    private let holding: AsyncStream<Void>.Continuation
    private let sample = SampleData.tracker(for: .jira)
    private let state = Mutex(State())

    init() {
        (holds, holding) = AsyncStream.makeStream()
    }

    /// How many lookups came in so far.
    var entered: Int {
        state.withLock { $0.entered }
    }

    /// The most lookups held at once so far.
    var most: Int {
        state.withLock { $0.most }
    }

    /// Lets the lookup held longest go on.
    func releaseOldest() {
        state.withLock { $0.held.isEmpty ? nil : $0.held.removeFirst() }?.resume()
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
        await withCheckedContinuation { continuation in
            state.withLock { state in
                state.held.append(continuation)
                state.entered += 1
                state.holding += 1
                state.most = max(state.most, state.holding)
            }
            holding.yield()
        }
        state.withLock { $0.holding -= 1 }
        return try await sample.issue(for: reference)
    }
}
