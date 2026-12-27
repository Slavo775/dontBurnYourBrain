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

    private func places(of project: Project) throws -> [TimeCopyPlace] {
        let projectID = project.id
        return try context.fetch(FetchDescriptor<TimeCopyPlace>(predicate: #Predicate { $0.projectID == projectID }))
    }
}
