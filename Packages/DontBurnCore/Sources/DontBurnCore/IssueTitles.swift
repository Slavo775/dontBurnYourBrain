import Foundation
import Observation

/// The titles of the issues that Proposed and Time review know only by key,
/// looked up in each account's tracker and kept in memory for the app's run.
///
/// A row's own title, from an agent's session or a time entry, always wins,
/// and a row that has one starts no lookup. Each opening of a page, see
/// ``beginOpening()``, makes each account's tracker at most once per scope.
/// An account whose tracker could not be made, as after a denied Keychain
/// read, is not made again until the next opening. Each key is looked up
/// once per account for the run, at most ``mostAtOnce`` at once, and a key
/// in flight is not asked again. A tracker that cannot look issues up, or
/// cannot tell about the key, as ``IssueTracking/canLookUp(_:)`` says, is
/// not asked. An answer, a title or no such issue, is kept for the run, the
/// latest ``mostKept`` of them, so a run of months keeps no more. A
/// lookup that gets none, as when it fails, leaves the key alone, and the
/// next opening asks again.
///
/// One object serves one store for as long as the app runs, so a lookup
/// that outlives the page that started it still keeps its answer.
@MainActor
@Observable
public final class IssueTitles {
    /// The most lookups that run at once.
    public static let mostAtOnce = 4
    /// The most answers that are kept, many times what a page lists.
    static let mostKept = 500

    /// An issue key in one account.
    private struct Key: Hashable {
        let account: UUID
        let issueKey: String
    }

    /// An account's tracker for one scope.
    private struct Made: Hashable {
        let account: UUID
        let scope: String?
    }

    /// One lookup: the key, and the tracker that asks for it.
    private struct Lookup: Sendable {
        let key: Key
        let tracker: any IssueTracking
    }

    /// The titles the trackers gave, by account and key.
    private var found: [Key: String] = [:]
    /// The keys whose lookup got an answer, with a title or none.
    @ObservationIgnored private var answered: Set<Key> = []
    /// ``answered`` in the order the answers came, so the oldest is forgotten first.
    @ObservationIgnored private var answers: [Key] = []
    /// The keys being looked up.
    @ObservationIgnored private var inFlight: Set<Key> = []
    @ObservationIgnored private let make: (TrackerAccount, String?) throws -> any IssueTracking
    /// The trackers this opening made, by account and scope.
    @ObservationIgnored private var made: [Made: any IssueTracking] = [:]
    /// The accounts whose tracker could not be made in this opening.
    @ObservationIgnored private var failed: Set<UUID> = []
    /// How many lookups run.
    @ObservationIgnored private var running = 0
    /// The lookups waiting for one that runs to end.
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []

    /// Titles looked up in the trackers that `make` makes for an account
    /// and a scope, reading the account's sign-in.
    public init(tracker make: @escaping (TrackerAccount, String?) throws -> any IssueTracking) {
        self.make = make
    }

    /// The title `proposal` shows: its own, from the agent's session, or the
    /// one looked up, or `nil` for none.
    public func title(of proposal: ProposedTime.Proposal) -> String? {
        title(of: Wanted(proposal))
    }

    /// The title `row` shows: its own, from its time entries, or the one
    /// looked up, or `nil` for none, as for the row without an issue.
    public func title(of row: TimeReview.Row) -> String? {
        title(of: Wanted(row))
    }

    /// Starts an opening of Proposed or Time review: forgets the trackers the
    /// last opening made, and the accounts whose tracker it could not make.
    public func beginOpening() {
        made = [:]
        failed = []
    }

    /// Looks up the titles `proposals` lack, in each proposal's project's
    /// account and scope. The task ends when these lookups have.
    @discardableResult
    public func lookUp(_ proposals: [ProposedTime.Proposal]) -> Task<Void, Never> {
        lookUp(proposals.map(Wanted.init))
    }

    /// Looks up the titles `rows` lack, each in the account its worklog went
    /// to, or else its project's, in the project's scope. The task ends when
    /// these lookups have.
    @discardableResult
    public func lookUp(_ rows: [TimeReview.Row]) -> Task<Void, Never> {
        lookUp(rows.map(Wanted.init))
    }

    /// A row's issue, as a lookup needs it.
    struct Wanted {
        let key: String?
        let ownTitle: String?
        let account: TrackerAccount?
        let scope: String?

        /// Whether the row has a title of its own.
        var hasTitle: Bool {
            !(ownTitle ?? "").isEmpty
        }
    }

    /// The title `wanted` shows: its own, or the one looked up, or `nil` for none.
    func title(of wanted: Wanted) -> String? {
        if wanted.hasTitle {
            return wanted.ownTitle
        }
        guard let key = wanted.key, let account = wanted.account else { return nil }
        return found[Key(account: account.id, issueKey: key)]
    }

    /// Looks up the titles `wanted` lacks, as the public `lookUp(_:)` says.
    @discardableResult
    func lookUp(_ wanted: [Wanted]) -> Task<Void, Never> {
        var lookups: [Lookup] = []
        for row in wanted where !row.hasTitle {
            guard let issueKey = row.key, let account = row.account else { continue }
            let key = Key(account: account.id, issueKey: issueKey)
            // Before the tracker is made, so a key answered or running reads no sign-in.
            guard !answered.contains(key), !inFlight.contains(key),
                  let tracker = tracker(for: account, scope: row.scope),
                  tracker.capabilities.contains(.lookUp), tracker.canLookUp(issueKey)
            else { continue }
            inFlight.insert(key)
            lookups.append(Lookup(key: key, tracker: tracker))
        }
        // Not the page's task, which ends with the page: a lookup that
        // started finishes, and its answer is kept for the next opening.
        return Task {
            await withTaskGroup(of: Void.self) { group in
                for lookup in lookups {
                    group.addTask { await self.run(lookup) }
                }
            }
        }
    }

    /// The tracker of `account` for `scope`, made at most once in this
    /// opening, or `nil` when it could not be made in it.
    private func tracker(for account: TrackerAccount, scope: String?) -> (any IssueTracking)? {
        let made = Made(account: account.id, scope: scope)
        if let tracker = self.made[made] {
            return tracker
        }
        guard !failed.contains(account.id) else { return nil }
        do {
            let tracker = try make(account, scope)
            self.made[made] = tracker
            return tracker
        } catch {
            // As after a denied Keychain read: not made again before the next opening.
            failed.insert(account.id)
            return nil
        }
    }

    /// Looks `lookup`'s key up once fewer than ``mostAtOnce`` run, and keeps
    /// the answer.
    private func run(_ lookup: Lookup) async {
        await takeTurn()
        let answer = await SessionIssue(key: lookup.key.issueKey, origin: .agent).lookedUp(in: lookup.tracker)
        endTurn()
        inFlight.remove(lookup.key)
        // No answer, as after a failure: the key stays alone until the next opening asks again.
        guard let answer else { return }
        answered.insert(lookup.key)
        answers.append(lookup.key)
        if answers.count > Self.mostKept {
            let oldest = answers.removeFirst()
            answered.remove(oldest)
            found[oldest] = nil
        }
        if !answer.isNotFound, let title = answer.title {
            found[lookup.key] = title
        }
    }

    /// Waits until fewer than ``mostAtOnce`` lookups run, then counts this one.
    private func takeTurn() async {
        guard running >= Self.mostAtOnce else {
            running += 1
            return
        }
        // The lookup that ends hands its turn over, so the count stays.
        await withCheckedContinuation { waiting.append($0) }
    }

    /// Ends a lookup's turn, and hands it to the first one waiting.
    private func endTurn() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}

extension IssueTitles.Wanted {
    /// The issue of `proposal`, in its project's account and scope. An own
    /// task or a summary has no key to look up.
    init(_ proposal: ProposedTime.Proposal) {
        let project = proposal.project
        let isIssue = if case .issue = proposal.subject {
            true
        } else {
            false
        }
        self.init(
            key: isIssue ? proposal.issueKey : nil, ownTitle: proposal.issueTitle, account: project.trackerAccount,
            scope: project.trackerScope,
        )
    }

    /// The issue of `row`, in the account its worklog went to, or else its
    /// project's, in its project's scope.
    init(_ row: TimeReview.Row) {
        self.init(
            key: row.issue?.key, ownTitle: row.issue?.title, account: row.account,
            scope: row.project.trackerScope,
        )
    }
}
