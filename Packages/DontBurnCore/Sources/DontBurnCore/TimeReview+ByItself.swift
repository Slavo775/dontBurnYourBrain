import Foundation
import SwiftData

// Time that goes to its tracker by itself. The owner switches it on, and it
// is only for a tracker that nobody else reads. ``WorklogSender`` writes it.

extension TimeReview {
    /// How many days the app looks back for what is still to write, today included.
    static let writtenDays = 14

    /// Whether the app itself brings the time of `day` to `account`'s
    /// tracker: from the day `since` on, the one the owner switched that on,
    /// or `nil` while it is off, and only to a tracker that keeps time and
    /// that nobody else reads. Where others read it, only his click sends.
    static func goesByItself(_ account: TrackerAccount?, on day: Date, since: Date?) -> Bool {
        guard let since, let account else { return false }
        return day >= since && !account.kind.isShared && account.kind.capabilities.contains(.keepTime)
    }

    /// Whether a row of `day` goes by itself: each of its `parts` does, to
    /// where it is, or else to the tracker of `project`. One that is still
    /// held where nobody else reads it never takes the other along to where
    /// others do.
    static func goesByItself(_ parts: [Sent], of project: Project, on day: Date, since: Date?) -> Bool {
        !parts.isEmpty && parts.allSatisfy {
            goesByItself($0.account ?? project.trackerAccount, on: day, since: since)
        }
    }

    /// Whether something is kept at a midnight of another time zone whose
    /// day shares hours with `day`, as before the Mac's time zone changed.
    ///
    /// What was sent, what he changed and what he accepted are then found on
    /// no day, so the app would write the time of those hours a second time.
    /// It leaves such a day to him.
    static func isKeptAtOtherMidnight(_ day: Date, in context: ModelContext, calendar: Calendar) throws -> Bool {
        // A day that began less than a day before this one, or during it.
        let from = day.addingTimeInterval(-24 * 60 * 60)
        guard let until = calendar.date(byAdding: .day, value: 1, to: day) else { return false }
        let pushes = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.day > from && $0.day < until && $0.day != day
        }))
        let changes = try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate {
            $0.day > from && $0.day < until && $0.day != day
        }))
        let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate {
            $0.day > from && $0.day < until && $0.day != day
        }))
        let copies = try context.fetch(FetchDescriptor<TimeCopy>(predicate: #Predicate {
            $0.day > from && $0.day < until && $0.day != day
        }))
        return (pushes.map(\.day) + changes.map(\.day) + accepted.map(\.day) + copies.map(\.day))
            .contains { calendar.startOfDay(for: $0) != $0 }
    }

    /// The days the app looks at for what is still to write, today first: at
    /// most ``writtenDays``, those of `now` included.
    private static func daysLookedAt(now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0 ..< writtenDays).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
    }

    /// Whether the app looks at `day` for what is still to write, whatever
    /// changed. What an older day still owes, as after weeks without the
    /// tracker, waits for a change of that day or for his click.
    static func isLookedAt(_ day: Date, now: Date, calendar: Calendar) -> Bool {
        daysLookedAt(now: now, calendar: calendar).last.map { day >= $0 } ?? false
    }

    /// The days whose time the app brings to its tracker at `now`: from
    /// `since` on, at most ``writtenDays`` back, and each day of `changed`
    /// from `since` on, however long ago. None in the future. Today comes
    /// first, so what keeps the app from writing shows there.
    public static func daysToWrite(since: Date, changed: Set<Date>, now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        let recent = daysLookedAt(now: now, calendar: calendar)
        return changed.map { calendar.startOfDay(for: $0) }.reduce(into: Set(recent)) { $0.insert($1) }
            .filter { $0 >= since && $0 <= today }
            .sorted(by: >)
    }

    /// The days whose rows a save of `models` may change, or `nil` when it
    /// changes none: an entry's, up to `now` while it runs, those of its
    /// issue, and those of what he changed in a row or accepted. None, but
    /// not `nil`, for a project, a tracker account or a place a project's
    /// time is copied to, which may change any day's.
    public static func days(changedBy models: [any PersistentModel], now: Date, calendar: Calendar) -> Set<Date>? {
        var days: Set<Date> = []
        var changes = false
        for model in models {
            let stretch: (Date, Date)? = switch model {
            case let entry as TimeEntry: (entry.start, entry.end ?? now)
            case let link as IssueLink: link.entry.map { ($0.start, $0.end ?? now) }
            case let change as ReviewChange: (change.day, change.day)
            case let accepted as AcceptedProposal: (accepted.day, accepted.day)
            default: nil
            }
            changes = changes || stretch != nil || model is Project || model is TrackerAccount
                || model is TimeCopyPlace
            guard let (start, end) = stretch else { continue }
            var day = calendar.startOfDay(for: start)
            // An entry is hours long, so this ends soon. One that is damaged does not hold it up.
            while day <= max(start, end), days.count < 1000 {
                days.insert(day)
                day = calendar.date(byAdding: .day, value: 1, to: day) ?? .distantFuture
            }
        }
        return changes ? days : nil
    }
}

public extension TimeReview.Row {
    /// Whether what is still to do for the row is the app's to do by itself,
    /// so nothing of it waits for him. Once a try failed, or he changed the
    /// time in the tracker by hand, the row waits for him too, and so does
    /// one of a day so long ago that the app no longer looks at it.
    var isLeftToApp: Bool {
        goesByItself && isLookedAt && failure == nil
    }

    /// Whether something of the row is still to do, and waits for his click.
    var waitsForHim: Bool {
        pendingAction != nil && !isLeftToApp
    }
}

extension TimeReview.Row {
    /// Whether no time is left of the row, so only what was sent of it is there.
    var isGone: Bool {
        entries.isEmpty && proposed == nil
    }

    /// What the row was read from, besides what was sent of it. He can delete
    /// an entry while a tracker answers.
    var models: [any PersistentModel] {
        [project] + entries
    }
}
