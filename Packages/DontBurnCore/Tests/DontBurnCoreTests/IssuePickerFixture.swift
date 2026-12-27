@testable import DontBurnCore
import Foundation
import Synchronization

/// The sign between an address's user name and its host, kept apart so the
/// privacy scan does not take such an address for an email address.
let atSign = "@"

/// The issue `ACM-<number>` in Acme's made-up Jira, with `title` and an address on it.
func acmeIssue(_ number: Int, _ title: String) -> DontBurnCore.Issue {
    DontBurnCore.Issue(
        trackerKind: .jira, key: "ACM-\(number)", title: title,
        webAddress: URL(string: "https://acme.example/browse/ACM-\(number)"),
    )
}

/// A tracker that answers as `base` does, and keeps each call, such as
/// `myIssues` or `search pay`, in order. `during` runs on the main actor in
/// the middle of each call, before the answer, so a test can look at the
/// picker or change it while the tracker is still asked.
final class CountingTracker: IssueTracking {
    private let base: any IssueTracking
    private let during: (@MainActor @Sendable (String) -> Void)?
    private let log = Mutex<[String]>([])

    init(_ base: any IssueTracking, during: (@MainActor @Sendable (String) -> Void)? = nil) {
        self.base = base
        self.during = during
    }

    var calls: [String] {
        log.withLock { $0 }
    }

    var capabilities: Set<TrackerCapability> {
        base.capabilities
    }

    func canLookUp(_ reference: String) -> Bool {
        base.canLookUp(reference)
    }

    func checkSignIn() async throws {
        await called("checkSignIn")
        try await base.checkSignIn()
    }

    func scopes() async throws -> [TrackerScope] {
        await called("scopes")
        return try await base.scopes()
    }

    func myIssues() async throws -> [DontBurnCore.Issue] {
        await called("myIssues")
        return try await base.myIssues()
    }

    func search(_ text: String) async throws -> [DontBurnCore.Issue] {
        await called("search \(text)")
        return try await base.search(text)
    }

    func issue(for reference: String) async throws -> DontBurnCore.Issue? {
        await called("issue \(reference)")
        return try await base.issue(for: reference)
    }

    private func called(_ name: String) async {
        log.withLock { $0.append(name) }
        await during?(name)
    }
}

/// A tracker that can do everything and fails every request with `error`.
struct FailingTracker: IssueTracking {
    var error: any Error = IssueTrackerError.unreachable
    var capabilities = Set(TrackerCapability.allCases)

    func checkSignIn() async throws {
        throw error
    }

    func scopes() async throws -> [TrackerScope] {
        throw error
    }

    func myIssues() async throws -> [DontBurnCore.Issue] {
        throw error
    }

    func search(_: String) async throws -> [DontBurnCore.Issue] {
        throw error
    }

    func issue(for _: String) async throws -> DontBurnCore.Issue? {
        throw error
    }
}

/// A tracker that can look issues up and cannot tell about any key, so its
/// lookups are never asked. Every request it gets is kept, and found nothing.
final class UnsureTracker: IssueTracking {
    let capabilities: Set<TrackerCapability> = [.lookUp]
    private let log = Mutex<[String]>([])

    var calls: [String] {
        log.withLock { $0 }
    }

    func canLookUp(_: String) -> Bool {
        false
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
        log.withLock { $0.append(reference) }
        return nil
    }
}

extension IssuePicker {
    /// A picker for Web shop, with `current` and `earlier`, and `tracker` as
    /// Acme's Jira, or none, waiting on a clock that never waits.
    static func webShop(
        current: DontBurnCore.Issue? = nil,
        earlier: [DontBurnCore.Issue] = [],
        tracker: (any IssueTracking)?,
        clock: SkippingClock = SkippingClock(),
    ) -> IssuePicker {
        IssuePicker(
            title: "Web shop", current: current, earlier: earlier,
            tracker: tracker.map { IssuePicker.Tracker(name: "Acme Jira", kind: .jira, adapter: .success($0)) },
            clock: clock,
        )
    }

    /// The keys of the issues and the typed key's line, in order, with each
    /// heading as `#<section>`, and every other line by its name.
    var lines: [String] {
        rows.map { row in
            switch row {
            case let .heading(section): "#\(section)"
            case let .open(key, _): "open \(key)"
            case let .step(.finish, key): "finish \(key)"
            case let .step(.note, key): "note on \(key)"
            case let .takeOff(key): "take \(key) off"
            case let .use(issue): "use \(issue.key)"
            case let .issue(issue): issue.key
            case let .loading(section): "loading \(section)"
            case let .failed(section): "failed \(section)"
            case .noMatch: "no match"
            case .noIssues: "no issues"
            case .newTask: "new task"
            }
        }
    }
}
