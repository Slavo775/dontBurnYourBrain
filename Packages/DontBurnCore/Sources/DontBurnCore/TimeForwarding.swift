import Foundation
import Observation
import SwiftData

/// How the app that also takes a project's time stands to one day of it,
/// while it sends that time on to the project's own tracker. Nothing of the
/// day is added there from here then, so no hour is there twice.
public enum TimeForward: Equatable, Sendable {
    /// It sends the time to this site, such as `acme.atlassian.net`.
    case sends(site: String)
    /// It sent the project's time when it last answered, and gives no answer now.
    case waits
    /// It has the project's time only from this day on, a later one.
    case startsLater(Date)
}

/// Where the trackers that also take projects' time, see ``TimeCopyPlace``,
/// send it on to, as they last said.
///
/// A project's time is sent there, and not from here, while its time is
/// written to such a tracker and the scope it goes into has it sent to the
/// site of the project's own tracker. What a tracker said last is kept, so
/// while it gives no answer nothing goes from here that it sent before.
@MainActor
@Observable
public final class TimeForwarding {
    /// What was last said of a project's time.
    private struct Known: Codable, Equatable {
        /// The account and the scope that take the time.
        let accountID: UUID
        let scope: String
        /// Where it is sent from there, see ``TrackerScope/sendsTimeTo``.
        let site: String
    }

    /// What was last said, by the project's identifier. None for one whose time is sent nowhere.
    private var known: [UUID: Known] {
        didSet {
            guard known != oldValue else { return }
            // Three plain values always encode.
            keep(known.isEmpty ? nil : try? JSONEncoder().encode(known))
        }
    }

    /// The accounts whose tracker did not answer the last time.
    private var silent: Set<UUID> = []
    /// How many times it asked, and which of them gave what is known, so a late answer never hides a newer one.
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var answered = 0
    @ObservationIgnored private let keep: (Data?) -> Void
    @ObservationIgnored private let writesTime: () -> Bool

    /// Starts with what `kept` holds of an earlier launch, and gives `keep`
    /// each change of it. Anything it can't read counts as nothing.
    /// `writesTime` tells whether time goes to a second tracker at all now.
    public init(kept: Data? = nil, keep: @escaping (Data?) -> Void = { _ in }, writesTime: @escaping () -> Bool) {
        known = kept.flatMap { try? JSONDecoder().decode([UUID: Known].self, from: $0) } ?? [:]
        self.keep = keep
        self.writesTime = writesTime
    }

    /// Asks each tracker that takes a copy of some project's time where it
    /// sends it, through what `tracker` gives for its account. Asks nothing
    /// while no project in `context` has its time copied. A cancelled call learns nothing.
    public func ask(in context: ModelContext, tracker: (TrackerAccount) throws -> any IssueTracking) async throws {
        asked += 1
        let number = asked
        let takers = try Set(context.fetch(FetchDescriptor<TimeCopyPlace>()).map(\.trackerAccountID))
        let accounts = try context.fetch(FetchDescriptor<TrackerAccount>()).filter {
            takers.contains($0.id) && $0.kind.capabilities.contains(.keepAnyTime)
        }
        for (id, account) in accounts.map({ ($0.id, $0) }) where account.modelContext != nil {
            // Whatever the reason, it is no answer.
            let scopes = try? await tracker(account).scopes()
            guard !Task.isCancelled, number >= answered else { return }
            answered = number
            guard let scopes else {
                silent.insert(id)
                continue
            }
            silent.remove(id)
            // Read after the answer, since he may have switched a project on or off meanwhile.
            for place in try context.fetch(FetchDescriptor<TimeCopyPlace>(
                predicate: #Predicate { $0.trackerAccountID == id },
            )) {
                known[place.projectID] = scopes.first { $0.id == place.scope }?.sendsTimeTo.map {
                    Known(accountID: id, scope: place.scope, site: $0)
                }
            }
        }
        let copied = try Set(context.fetch(FetchDescriptor<TimeCopyPlace>()).map(\.projectID))
        known = known.filter { copied.contains($0.key) }
    }

    /// Forgets all that was said, as when the app that said it is removed.
    public func forget() {
        known = [:]
        silent = []
    }

    /// How another tracker stands to the time of `project` on `day`, or
    /// `nil` while it does not send it, so it goes from here.
    public func forward(of project: Project, on day: Date, in context: ModelContext) throws -> TimeForward? {
        guard let account = project.trackerAccount else { return nil }
        return try forward(of: project.id, to: account, on: day, in: context)
    }

    /// How another tracker stands to the time of the project `projectID` on
    /// `day` that would go from here to `account`, or `nil` as ``forward(of:on:in:)`` says.
    func forward(
        of projectID: UUID, to account: TrackerAccount, on day: Date, in context: ModelContext,
    ) throws -> TimeForward? {
        guard writesTime(), let known = known[projectID], known.site == account.timeSite else { return nil }
        let places = try context.fetch(FetchDescriptor<TimeCopyPlace>(predicate: #Predicate {
            $0.projectID == projectID
        }))
        guard let place = places.first(where: { $0.trackerAccountID == known.accountID && $0.scope == known.scope })
        else { return nil }
        guard try day >= place.since || isCopied(day, of: place, in: context) else { return .startsLater(place.since) }
        return silent.contains(known.accountID) ? .waits : .sends(site: known.site)
    }

    /// Whether time of `day` is there all the same, from before he last switched the copying on.
    private func isCopied(_ day: Date, of place: TimeCopyPlace, in context: ModelContext) throws -> Bool {
        let (projectID, accountID) = (place.projectID, place.trackerAccountID)
        return try context.fetchCount(FetchDescriptor<TimeCopy>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.trackerAccountID == accountID && $0.worklogID != nil
        })) > 0
    }
}

extension TrackerAccount {
    /// The site that gets time sent to the account, as ``TrackerScope/sendsTimeTo``
    /// names one: its host in small letters, with a port when it has one.
    /// `nil` for a tracker that keeps no time, or that nobody else reads.
    var timeSite: String? {
        guard kind.capabilities.contains(.keepTime), kind.isShared,
              let address = URLComponents(string: baseAddress), let host = address.host, !host.isEmpty
        else { return nil }
        return (address.port.map { "\(host):\($0)" } ?? host).lowercased()
    }
}

public extension TrackerScope {
    /// The site of the own tracker of `project` when the time in this scope
    /// is sent there, or `nil` when it is not.
    func siteOfTime(of project: Project) -> String? {
        guard let site = project.trackerAccount?.timeSite, site == sendsTimeTo else { return nil }
        return site
    }
}

public extension TimeReview {
    /// What another app's sending leaves of a day's rows, for the footer.
    struct Forwards: Equatable, Sendable {
        /// Whether every row with an issue is such a row.
        public let isAll: Bool
        /// Whether it sends some of them.
        public let sends: Bool
        /// Whether some wait for its answer.
        public let waits: Bool
        /// Whether some are from before it got the project's time.
        public let startsLater: Bool
    }

    /// The day's rows with a ``Row/forward``, or `nil` for none.
    var forwards: Forwards? {
        let withIssue = rows.filter { $0.issue != nil }
        let forwards = withIssue.compactMap(\.forward)
        guard !forwards.isEmpty else { return nil }
        var (sends, startsLater) = (false, false)
        for forward in forwards {
            switch forward {
            case .sends: sends = true
            case .startsLater: startsLater = true
            case .waits: break
            }
        }
        return Forwards(
            isAll: forwards.count == withIssue.count, sends: sends, waits: forwards.contains(.waits),
            startsLater: startsLater,
        )
    }
}

public extension TimeReview.Row {
    /// How another app stands to the row, which it sends instead of this one,
    /// or `nil` for a row of this app's: one without an issue, one linked
    /// through another account, and one of which something was sent from here,
    /// or may have been, which stays this app's to change and remove.
    var forward: TimeForward? {
        guard issue != nil, !sent.mayHoldWorklog, !sentAgents.mayHoldWorklog, isLinkedThroughProjectAccount
        else { return nil }
        return forwarding
    }
}

extension WorklogSender {
    /// Asks the trackers that also take projects' time where they send it, see ``TimeForwarding/ask(in:tracker:)``.
    func askForwarding() async throws {
        try await forwarding?.ask(in: context) { try tracker(for: $0) }
    }

    /// Whether time of the project `projectID` on `day` may be added to
    /// `account` from here: nobody else sends it there, as last asked.
    func mayAdd(timeOf projectID: UUID, on day: Date, to account: TrackerAccount) -> Bool {
        do {
            return try forwarding?.forward(of: projectID, to: account, on: day, in: context) == nil
        } catch {
            // Not known, and an hour must never be there twice.
            return false
        }
    }
}
