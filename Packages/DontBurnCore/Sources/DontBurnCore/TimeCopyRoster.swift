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
    /// that changed, and nothing more is copied. Its days go up to `now` in
    /// `calendar`. `nil` for none, and once all of it is there or got an issue
    /// of the account.
    ///
    /// ponytail: the store does not keep when the tracker changed, so time
    /// without an issue since then counts too while the copies wait, and
    /// nothing is told once a write got through. A date on the place, a schema
    /// change, would tell the two apart.
    public func firstDayLeftOut(
        of project: Project, in account: TrackerAccount, now: Date, calendar: Calendar,
    ) throws -> Date? {
        let today = calendar.startOfDay(for: now)
        guard project.trackerAccount?.id == account.id,
              let place = try Self.place(of: project, in: account, among: places(of: project)),
              // From today on nothing waits: the last write got through.
              place.waitsSince < today
        else { return nil }
        let (projectID, first) = (project.id, place.waitsSince)
        let entries = try context.fetch(FetchDescriptor<TimeEntry>(
            predicate: #Predicate { $0.project?.id == projectID && $0.start >= first },
        ))
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(
            predicate: #Predicate { $0.projectID == projectID && $0.day >= first },
        ))
        let days = Set((entries.map(\.start) + accepted.map(\.day)).map(calendar.startOfDay(for:)))
        return try days.filter { $0 <= today }.sorted().first { day in
            let log = try DayLog(day: day, in: context, now: now, calendar: calendar)
            return try TimeCopyDay.read(log, to: [place], in: context).flatMap(\.items).contains { item in
                item.seconds >= 60 && item.seconds > item.record?.mostSeconds ?? 0
            }
        }
    }

    /// The days whose time is looked at for `places` with `days`, today
    /// first: each one since the first that waits until `now`, see
    /// ``SchemaV20/TimeCopyPlace/waitsSince``. None before all of them were switched on.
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
    /// `account`, from the day of `now` in `calendar` on. A place it had there
    /// before gives way, and what was written there stays. One in other tasks,
    /// whose account is gone, is kept for when they are connected again.
    public func start(
        _ project: Project, in scope: String, isPrivate: Bool = false, of account: TrackerAccount, at now: Date,
        calendar: Calendar,
    ) throws {
        try places(of: project).filter { $0.trackerAccountID == account.id || Self.tookCopies($0, in: account) }
            .forEach(context.delete)
        context.insert(TimeCopyPlace(
            projectID: project.id, trackerAccountID: account.id, scope: scope, isPrivate: isPrivate,
            since: calendar.startOfDay(for: now),
        ))
        try context.save()
    }

    /// Has all time that also goes to a second tracker looked at again, as
    /// after "Write time by itself" was off, when no change was noted.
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

    /// Keeps of which tasks the copies and the places in `account` are, which
    /// goes now, so they are found again once it is connected. The caller saves.
    func leave(_ account: TrackerAccount) throws {
        let (accountID, leftID) = (account.id, Self.leftID(account))
        try name(copiesOf: accountID, as: leftID)
        for place in try context.fetch(FetchDescriptor<TimeCopyPlace>(
            predicate: #Predicate { $0.trackerAccountID == accountID },
        )) {
            place.trackerAccountID = leftID
        }
    }

    /// Gives `account`, new now, the copies that were made in the same tasks
    /// while another account stood for them, so what is there of a day is
    /// brought up to date and not written a second time. The caller saves.
    ///
    /// The places stay as they were left: no time goes there again before he
    /// switches it on, see ``tookCopies(_:in:)``.
    func takeUp(for account: TrackerAccount) throws {
        try name(copiesOf: Self.leftID(account), as: account.id)
    }

    /// Whether `place` is one in the tasks of `account` from before it was
    /// connected again. Nothing more goes to it, but what is there is still
    /// taken back once `account` is the project's own tracker.
    static func tookCopies(_ place: TimeCopyPlace, in account: TrackerAccount) -> Bool {
        place.trackerAccountID == leftID(account)
    }

    private func name(copiesOf accountID: UUID, as newID: UUID) throws {
        for copy in try context.fetch(FetchDescriptor<TimeCopy>(
            predicate: #Predicate { $0.trackerAccountID == accountID },
        )) {
            copy.trackerAccountID = newID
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
