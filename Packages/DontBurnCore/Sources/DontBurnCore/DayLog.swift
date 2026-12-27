import Foundation
import SwiftData

/// The entries of one local day with their totals, as the window's Today and
/// History show them and as the panel's "Today: h:mm tracked" counts them.
///
/// A day runs from midnight to midnight in the calendar's time zone, and
/// never past `now`. An entry that crosses midnight is stored once and shows
/// on each day with its part of the time. A running entry counts up to `now`.
public struct DayLog {
    /// One entry's part of the day.
    public struct Item: Identifiable {
        /// The stored entry. Editing it edits the one entry, whichever day it is shown on.
        public let entry: TimeEntry
        /// Where the part shown starts: the entry's start, or midnight when it began on an earlier day.
        public let start: Date
        /// Where the part shown ends: the entry's end, the next midnight, or `now`.
        public let end: Date
        /// Whether the entry is still running.
        public let isRunning: Bool
        /// Whether the part counts toward the totals. See ``SchemaV16/TimeEntry/countsAsTracked``.
        public let counts: Bool

        /// The stored entry's identifier.
        public var id: PersistentIdentifier {
            entry.persistentModelID
        }

        /// The length of the part shown in whole minutes, rounded down, as
        /// seconds. The totals add these up, so a hand count of the rows
        /// always matches them.
        public var length: TimeInterval {
            (max(0, end.timeIntervalSince(start)) / 60).rounded(.down) * 60
        }
    }

    /// One workspace's tracked time on the day.
    public struct Total: Identifiable, Equatable {
        /// The workspace, archived or not.
        public let workspace: Workspace
        /// The sum of its counted items' ``Item/length``.
        public let tracked: TimeInterval

        /// The workspace's identifier.
        public var id: PersistentIdentifier {
            workspace.persistentModelID
        }
    }

    /// Midnight at the start of the day.
    public let day: Date
    /// The day's entries, earliest first.
    public let items: [Item]
    /// The tracked time per workspace that has an entry on the day: active
    /// ones in their order, then archived ones.
    public let totals: [Total]
    /// The day's tracked time over every workspace: the sum of the counted
    /// items' ``Item/length``, so always whole minutes.
    public let total: TimeInterval

    /// The log of the day that contains `date`, read from `context` as it stands at `now`.
    public init(day date: Date, in context: ModelContext, now: Date, calendar: Calendar) throws {
        let bounds = Self.bounds(of: date, now: now, calendar: calendar)
        let entries = bounds.until > bounds.start
            ? try context.fetch(TimeEntry.overlapping(from: bounds.start, to: bounds.until)) : []
        self.init(bounds, entries: entries, now: now)
    }

    /// The logs of the days that contain `dates`, in that order, each as
    /// ``init(day:in:now:calendar:)`` gives it, with one read of the store for all.
    static func logs(of dates: [Date], in context: ModelContext, now: Date, calendar: Calendar) throws -> [DayLog] {
        let days = dates.map { bounds(of: $0, now: now, calendar: calendar) }
        let begun = days.filter { $0.until > $0.start }
        guard let from = begun.map(\.start).min(), let until = begun.map(\.until).max() else {
            return days.map { DayLog($0, entries: [], now: now) }
        }
        // Each entry's times are read once here, since every day looks at every entry.
        let entries = try context.fetch(TimeEntry.overlapping(from: from, to: until))
            .map { (entry: $0, start: $0.start, end: $0.end ?? .distantFuture) }
        return days.map { day in
            let ofDay = day.until > day.start ? entries.filter { $0.start < day.until && $0.end > day.start } : []
            return DayLog(day, entries: ofDay.map(\.entry), now: now)
        }
    }

    /// The day that contains `date`, from its midnight up to the next one or
    /// `now`, whichever comes first. A day still to come ends before it starts.
    private static func bounds(of date: Date, now: Date, calendar: Calendar) -> (start: Date, until: Date) {
        let start = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        return (start, min(nextDay, now))
    }

    /// The log of the day within `bounds`, whose entries are `entries`, the earliest first.
    private init(_ bounds: (start: Date, until: Date), entries: [TimeEntry], now: Date) {
        day = bounds.start
        items = entries.map { entry in
            Item(
                entry: entry,
                start: max(entry.start, bounds.start),
                end: min(entry.end ?? now, bounds.until),
                isRunning: entry.end == nil,
                counts: entry.countsAsTracked,
            )
        }
        var byWorkspace: [PersistentIdentifier: (Workspace, TimeInterval)] = [:]
        for item in items {
            guard let workspace = item.entry.workspace else { continue }
            let tracked = item.counts ? item.length : 0
            byWorkspace[workspace.persistentModelID, default: (workspace, 0)].1 += tracked
        }
        totals = Self.ordered(byWorkspace.values.map { Total(workspace: $0.0, tracked: $0.1) })
        total = items.reduce(0) { $0 + ($1.counts ? $1.length : 0) }
    }

    /// ``totals``, and a zero for each of `workspaces` without an entry on the
    /// day, in the same order.
    public func totals(including workspaces: [Workspace]) -> [Total] {
        let present = Set(totals.map(\.id))
        let missing = workspaces.filter { !present.contains($0.persistentModelID) }
        return Self.ordered(totals + missing.map { Total(workspace: $0, tracked: 0) })
    }

    private static func ordered(_ totals: [Total]) -> [Total] {
        totals.sorted { $0.workspace.isListed(before: $1.workspace) }
    }

    /// Midnight at the start of the day before `day`.
    public static func day(before day: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: day)) ?? day
    }
}

public extension TimeEntry {
    /// Whether the entry counts toward tracked time.
    ///
    /// Work and meetings always count. A break counts only when its
    /// workspace counts breaks (``SchemaV16/Workspace/breaksCount``).
    var countsAsTracked: Bool {
        !(kind == .break && workspace?.breaksCount == false)
    }
}

extension Workspace {
    /// Whether the workspace's totals are listed before `other`'s: active
    /// workspaces in their order, then archived ones, by name where the order
    /// ties. The one order of the Day view, Week, Month and the panel.
    func isListed(before other: Workspace) -> Bool {
        (isArchived ? 1 : 0, sortOrder, name) < (other.isArchived ? 1 : 0, other.sortOrder, other.name)
    }
}

extension Project {
    /// Whether the project's totals are listed before `other`'s: active
    /// projects in their order, then archived ones, by name where the order
    /// ties. The one order of the Day view, Week and Month.
    func isListed(before other: Project) -> Bool {
        (isArchived ? 1 : 0, sortOrder, name) < (other.isArchived ? 1 : 0, other.sortOrder, other.name)
    }
}
