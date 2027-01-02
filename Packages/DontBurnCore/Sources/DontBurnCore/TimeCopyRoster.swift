import CryptoKit
import Foundation
import SwiftData

/// Which projects' time is also written to a second tracker, beside their
/// own, and where. Every operation saves the context. The app asks where to
/// through ``TimeCopyChoice``.
public struct TimeCopyRoster {
    private let context: ModelContext

    /// A roster working on the places in `context`.
    public init(context: ModelContext) {
        self.context = context
    }

    /// The account of `accounts` that the time of `project` can also go to:
    /// one that keeps time on any work and is not the project's own. `nil`
    /// for none, and while the project's time is not tracked.
    public static func account(for project: Project, among accounts: [TrackerAccount]) -> TrackerAccount? {
        guard project.isTimeTracked else { return nil }
        return accounts.first {
            $0.kind.capabilities.contains(.keepAnyTime) && $0.id != project.trackerAccount?.id
        }
    }

    /// Where the time of `project` also goes in `account`, of all the
    /// `places`, or `nil` while it does not.
    public static func place(
        of project: Project, in account: TrackerAccount, among places: [TimeCopyPlace],
    ) -> TimeCopyPlace? {
        places.first { $0.projectID == project.id && $0.trackerAccountID == account.id }
    }

    /// What of `copies` says why it is not at `place` as it is here, the
    /// time he changed there by hand too. Not of a day before he switched it
    /// on there, which is left as it is.
    public static func failures(at place: TimeCopyPlace, among copies: [TimeCopy]) -> [TimeCopy] {
        copies.filter {
            $0.failure != nil && $0.projectID == place.projectID && $0.trackerAccountID == place.trackerAccountID
                && $0.day >= place.since
        }
    }

    /// Whether the titles of `project`, likely a company's, may show to
    /// others at `place`, which was not private when he chose it.
    public static func mayShowTitles(of project: Project, at place: TimeCopyPlace) -> Bool {
        !place.isPrivate && project.trackerAccount?.kind.isLikelyCompanys == true
    }

    /// The first day with time of `project` that never got to `account`,
    /// which is the project's own tracker by now: it waited to be copied when
    /// that changed, and nothing more is copied. `nil` for none, and once all
    /// of it is there, got an issue of the account or is gone.
    ///
    /// It looks at the time worked from the day he switched the copying on
    /// until the tracker changed, see ``SchemaV21/TimeCopyPlace/becameOwnAt``.
    /// When that was before the app kept it, it looks at the days that waited,
    /// up to `now` in `calendar`, and tells nothing once a write got through.
    ///
    /// ponytail: it reads each of those days from the store, about a
    /// millisecond a day. Read them all at once when years of them hold up the form.
    public func firstDayLeftOut(
        of project: Project, in account: TrackerAccount, now: Date, calendar: Calendar,
    ) throws -> Date? {
        guard project.isTimeTracked, project.trackerAccount?.id == account.id,
              let place = try Self.place(of: project, in: account, among: places(of: project)),
              // From today on nothing waits: the last write got through.
              place.becameOwnAt != nil || place.waitsSince < calendar.startOfDay(for: now)
        else { return nil }
        let (first, until) = place.becameOwnAt.map { (place.since, $0) } ?? (place.waitsSince, now)
        let projectID = project.id
        let entries = try context.fetch(TimeEntry.overlapping(from: first, to: until))
            .filter { $0.project?.id == projectID }
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(
            predicate: #Predicate { $0.projectID == projectID && $0.day >= first },
        ))
        // One over midnight is on both days.
        let times = entries.flatMap { [$0.start, $0.end ?? $0.start] } + accepted.map(\.day)
        let days = Set(times.map(calendar.startOfDay(for:))).filter { $0 >= first && $0 < until }
        return try days.sorted().first { day in
            let log = try DayLog(day: day, in: context, now: until, calendar: calendar)
            let items = try TimeCopyDay(log, of: project, in: account, at: nil, until: until, context).items
            // What was copied of a day kept at another midnight is not found.
            return try items.contains { $0.seconds >= 60 && $0.beyondRecord > 0 }
                && !TimeReview.isKeptAtOtherMidnight(day, in: context, calendar: calendar)
        }
    }

    /// The days whose time is looked at for `places` with `days`, today
    /// first: each one since the first that waits until `now`, see
    /// ``SchemaV21/TimeCopyPlace/waitsSince``. None before all of them were switched on.
    static func daysToCopy(
        with days: [Date], to places: [TimeCopyPlace], now: Date, calendar: Calendar,
    ) -> [Date] {
        guard let first = places.map(\.since).min(), let oldest = places.map(\.waitsSince).min() else { return [] }
        let waiting = sequence(first: calendar.startOfDay(for: max(oldest, first))) {
            calendar.date(byAdding: .day, value: 1, to: $0)
        }.prefix { $0 <= now }
        return Set(days.filter { $0 >= first }).union(waiting).sorted(by: >)
    }

    /// Has the time of `project` also go to `scope`, private or not, of
    /// `account`, from the day of `now` in `calendar` on. A place it had
    /// before gives way, and what was written there stays.
    public func start(
        _ project: Project, in scope: String, isPrivate: Bool = false, of account: TrackerAccount, at now: Date,
        calendar: Calendar,
    ) throws {
        try places(of: project).forEach(context.delete)
        context.insert(TimeCopyPlace(
            projectID: project.id, trackerAccountID: account.id, scope: scope, isPrivate: isPrivate,
            since: calendar.startOfDay(for: now),
        ))
        try context.save()
    }

    /// Has all time that also goes to a second tracker looked at again. See
    /// ``WorklogSender/lookAgain()``.
    public func lookAgain() throws {
        for place in try context.fetch(FetchDescriptor<TimeCopyPlace>()) {
            place.waitsSince = place.since
        }
        try context.save()
    }

    /// Has no more time of `project` go anywhere but to its own tracker. What was written stays.
    public func stop(_ project: Project) throws {
        try places(of: project).forEach(context.delete)
        try context.save()
    }

    /// Keeps of which tasks the copies in `account`, what was sent to its
    /// issues and the agents' time he accepted onto them are, which goes now,
    /// so ``takeUp(for:)`` finds them. No time goes there any more. The caller saves.
    func leave(_ account: TrackerAccount) throws {
        let accountID = account.id
        try context.fetch(FetchDescriptor<TimeCopyPlace>(
            predicate: #Predicate { $0.trackerAccountID == accountID },
        )).forEach(context.delete)
        try name(whatIsOf: accountID, as: Self.leftID(account))
    }

    /// Gives `account`, new now, the copies that were made in the same tasks
    /// while another account stood for them, what was sent to them and the
    /// agents' time he accepted onto them, so what is there of a day is
    /// brought up to date and not written a second time. The caller saves.
    func takeUp(for account: TrackerAccount) throws {
        try name(whatIsOf: Self.leftID(account), as: account.id)
    }

    private func name(whatIsOf accountID: UUID, as newID: UUID) throws {
        for copy in try context.fetch(FetchDescriptor<TimeCopy>(
            predicate: #Predicate { $0.trackerAccountID == accountID },
        )) {
            copy.trackerAccountID = newID
        }
        for push in try context.fetch(FetchDescriptor<WorklogPush>(
            predicate: #Predicate { $0.trackerAccountID == accountID },
        )) {
            push.trackerAccountID = newID
        }
        for accepted in try context.fetch(FetchDescriptor<AcceptedProposal>(
            predicate: #Predicate { $0.trackerAccountID == accountID },
        )) {
            accepted.trackerAccountID = newID
        }
    }

    /// What stands for an account that is gone: always the same for the same address.
    private static func leftID(_ account: TrackerAccount) -> UUID {
        SHA256.hash(data: Data(account.baseAddress.utf8)).withUnsafeBytes {
            UUID(uuid: $0.loadUnaligned(as: uuid_t.self))
        }
    }

    private func places(of project: Project) throws -> [TimeCopyPlace] {
        let projectID = project.id
        return try context.fetch(FetchDescriptor<TimeCopyPlace>(predicate: #Predicate { $0.projectID == projectID }))
    }
}
