import Foundation
import SwiftData

/// The time on own tasks, measured and from AI apart, and together.
///
/// Tracked is the time of the entries linked to a task that count as
/// tracked, see ``SchemaV16/TimeEntry/countsAsTracked``: by the timer, by
/// hand and from the calendar. AI is the time he accepted onto the task from
/// a proposal, see ``SchemaV17/AcceptedProposal``.
public struct TaskTally: Equatable, Sendable {
    /// The measured time, as seconds.
    public internal(set) var tracked: TimeInterval = 0
    /// The time accepted from AI, as seconds.
    public internal(set) var fromAI: TimeInterval = 0

    /// Both together, as seconds.
    public var total: TimeInterval {
        tracked + fromAI
    }

    /// No time.
    init() {}

    /// The time of `parts`.
    init(_ parts: some Sequence<OwnTaskPart>) {
        for part in parts {
            add(part)
        }
    }

    /// Adds `part`'s length to the number of its source.
    mutating func add(_ part: OwnTaskPart) {
        if part.source == .fromAI {
            fromAI += part.length
        } else {
            tracked += part.length
        }
    }

    /// Adds `time`, the agents' or measured.
    mutating func add(_ time: TimeInterval, isAgents: Bool) {
        if isAgents {
            fromAI += time
        } else {
            tracked += time
        }
    }

    /// Adds `other`'s numbers.
    mutating func add(_ other: TaskTally) {
        tracked += other.tracked
        fromAI += other.fromAI
    }
}

/// One piece of time on an own task, the unit every sum of a task's time
/// adds up: an entry's part of one local day, or the AI time accepted onto
/// the task for one day.
///
/// An entry is cut at each midnight in the calendar's time zone and at
/// `now`, as ``DayLog`` cuts it, so a task's numbers equal History's for the
/// same entries. A running entry counts up to `now`. An entry that does not
/// count as tracked, such as a break in a workspace whose breaks do not
/// count, has no part. AI time belongs to the day it was accepted for, with
/// its start and no end.
public struct OwnTaskPart: Sendable {
    /// Where the time came from, with the word the CSV file writes for it.
    public enum Source: String, Sendable {
        /// An entry of the timer.
        case timer
        /// An entry typed in by hand.
        case byHand = "by hand"
        /// An entry taken from a calendar event.
        case calendar
        /// Time accepted from an AI proposal.
        case fromAI = "AI"
    }

    /// Midnight at the start of its day.
    public let day: Date
    /// Where it starts: the entry's start, or midnight when the entry began
    /// on an earlier day, or the AI time's start.
    public let start: Date
    /// Where it ends: the entry's end, the next midnight or `now`. `nil` for
    /// AI time, which has a length but no end.
    public let end: Date?
    /// Whether it is the part of a running entry that reaches `now`.
    public let isRunning: Bool
    /// Its whole minutes, rounded down, as seconds.
    public let length: TimeInterval
    /// Where it came from.
    public let source: Source
    /// The entry's note, or empty for AI time.
    public let note: String

    /// The parts of `entries` and `accepted`, all on one task, at `now` in
    /// `calendar`, earliest first. With an `interval`, only the parts of its
    /// days, an entry cut at its edges too.
    static func parts(
        of entries: [TimeEntry], _ accepted: [AcceptedProposal], in interval: DateInterval? = nil, now: Date,
        calendar: Calendar,
    ) -> [OwnTaskPart] {
        let entryParts = entries.filter(\.countsAsTracked).flatMap { entry in
            parts(
                of: entry, from: max(entry.start, interval?.start ?? .distantPast),
                until: min(entry.end ?? now, now, interval?.end ?? .distantFuture), now: now, calendar: calendar,
            )
        }
        let days = interval.map { $0.start ..< $0.end }
        let acceptedParts = accepted
            .filter { days?.contains($0.day) ?? true }
            .map { accepted in
                OwnTaskPart(
                    day: accepted.day, start: accepted.start, end: nil, isRunning: false,
                    length: TimeInterval(max(0, accepted.minutes) * 60), source: .fromAI, note: "",
                )
            }
        return (entryParts + acceptedParts).sorted { $0.start < $1.start }
    }

    /// `entry`'s parts from `from` until `until`, one per day they touch.
    private static func parts(
        of entry: TimeEntry, from: Date, until: Date, now: Date, calendar: Calendar,
    ) -> [OwnTaskPart] {
        let source: Source = switch entry.source {
        case .timer: .timer
        case .manual: .byHand
        case .calendar: .calendar
        }
        var parts: [OwnTaskPart] = []
        var day = calendar.startOfDay(for: from)
        while day < until {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            let (start, end) = (max(from, day), min(until, next))
            if start < end {
                parts.append(OwnTaskPart(
                    day: day, start: start, end: end, isRunning: entry.end == nil && end == now,
                    length: (end.timeIntervalSince(start) / 60).rounded(.down) * 60, source: source,
                    note: entry.note,
                ))
            }
            day = next
        }
        return parts
    }

    /// The latest moment worked of `entries` and `accepted`: an entry's end,
    /// or `now` for a running one, also of an entry that does not count, and
    /// the AI time's start and its minutes. `nil` for none.
    static func lastWorked(_ entries: [TimeEntry], _ accepted: [AcceptedProposal], now: Date) -> Date? {
        (entries.map { $0.end ?? now } + accepted.map { $0.start.addingTimeInterval(TimeInterval($0.minutes * 60)) })
            .max()
    }
}

/// The time on one own task as its detail shows it: in all, this week and
/// today, then by day and by week, each Tracked, AI and in total.
public struct OwnTaskSummary {
    /// One day's or one week's time.
    public struct Line: Identifiable {
        /// Midnight at the start of the day or of the week's first day.
        public let start: Date
        /// The time in it.
        public let time: TaskTally

        /// The start, which tells the lines apart.
        public var id: Date {
            start
        }
    }

    /// The time of all time.
    public let total: TaskTally
    /// The time of the week of `now`, from the calendar's first weekday.
    public let thisWeek: TaskTally
    /// The time of the day of `now`.
    public let today: TaskTally
    /// The days with time, newest first.
    public let days: [Line]
    /// The weeks with time, newest first, from the calendar's first weekday.
    public let weeks: [Line]

    /// The summary of `parts` at `now`, with days and weeks in `calendar`.
    init(_ parts: [OwnTaskPart], now: Date, calendar: Calendar) {
        let today = calendar.startOfDay(for: now)
        let week = calendar.dateInterval(of: .weekOfYear, for: now) ?? DateInterval(start: today, duration: 0)
        total = TaskTally(parts)
        thisWeek = TaskTally(parts.filter { week.start <= $0.day && $0.day < week.end })
        self.today = TaskTally(parts.filter { $0.day == today })
        days = Self.lines(parts) { $0.day }
        weeks = Self.lines(parts) { calendar.dateInterval(of: .weekOfYear, for: $0.day)?.start ?? $0.day }
    }

    /// `parts` added up per `start` they give, newest first.
    private static func lines(_ parts: [OwnTaskPart], by start: (OwnTaskPart) -> Date) -> [Line] {
        Dictionary(grouping: parts, by: start)
            .map { Line(start: $0.key, time: TaskTally($0.value)) }
            .sorted { $0.start > $1.start }
    }
}

extension OwnTaskList {
    /// The entries linked to an own task, by the task's identifier.
    static func entriesByTask(in context: ModelContext) throws -> [UUID: [TimeEntry]] {
        let kind: String? = TrackerKind.ownTasks.rawValue
        let links = try context.fetch(FetchDescriptor<IssueLink>(predicate: #Predicate { $0.trackerKindRaw == kind }))
        var entries: [UUID: [TimeEntry]] = [:]
        for link in links {
            guard let entry = link.entry, let id = UUID(uuidString: link.key) else { continue }
            entries[id, default: []].append(entry)
        }
        return entries
    }

    /// The AI time accepted onto own tasks, by the task's identifier, with
    /// `key` the one task's identifier alone, or every task's without one.
    ///
    /// Two records of one day, project and task, which only two devices make
    /// before sync merges them, read as ``ProposedTime/Proposal/accept(onto:in:)``
    /// reads them: the first.
    static func acceptedByTask(in context: ModelContext, key: String? = nil) throws -> [UUID: [AcceptedProposal]] {
        let all = if let key {
            try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate { $0.issueKey == key }))
        } else {
            try context.fetch(FetchDescriptor<AcceptedProposal>())
        }
        var seen = Set<String>()
        var accepted: [UUID: [AcceptedProposal]] = [:]
        for record in all {
            guard let id = UUID(uuidString: record.issueKey) else { continue }
            // ponytail: the first of several, as accept(onto:in:) reads them. Merge them when sync arrives.
            guard seen.insert("\(record.day.timeIntervalSince1970) \(record.projectID) \(record.issueKey)").inserted
            else { continue }
            accepted[id, default: []].append(record)
        }
        return accepted
    }
}
