import Foundation
import SwiftData

/// Tracked time, and the part of it spent in breaks.
///
/// What counts follows ``SchemaV16/TimeEntry/countsAsTracked``: work and
/// meetings always, a break only when its workspace counts breaks. A break
/// that does not count is in neither number.
public struct Tally: Equatable, Sendable {
    /// The counted time, as the day view's totals count it.
    public internal(set) var tracked: TimeInterval = 0
    /// The part of ``tracked`` spent in breaks.
    public internal(set) var breaks: TimeInterval = 0

    /// The part of ``tracked`` spent in work and meetings.
    public var work: TimeInterval {
        tracked - breaks
    }

    /// Adds `item`'s ``DayLog/Item/length`` when it counts.
    mutating func add(_ item: DayLog.Item) {
        guard item.counts else { return }
        tracked += item.length
        if item.entry.kind == .break {
            breaks += item.length
        }
    }
}

/// The totals of a week or a month, built from one ``DayLog`` per day, so they
/// always equal the sum of the day views.
///
/// Each day's entries are clipped to that day and to `now` as the day view
/// clips them, and their whole minutes are added up.
public struct RangeTotals {
    /// One issue's time, its entries grouped by the issue's key.
    public struct IssueTotal: Identifiable {
        /// The issue's key, such as `ACM-412`, or an own task's identifier,
        /// which is never shown. Read ``words`` to show it.
        public let key: String
        /// The title its latest entry with one names, or empty, or an own
        /// task's current title: the title of ``words``.
        public let title: String
        /// How the issue reads, see ``Issue/words(in:)``, as its latest
        /// entry with a title names it: an own task with its current
        /// reference and title, and every other issue by its key and title.
        public let words: IssueWords
        /// Whether it is an own task, which stays in the app: History marks
        /// it "own", where a tracker's issue is to send or logged.
        public let isOwnTask: Bool
        /// Its counted time.
        public let time: Tally

        /// The issue's key.
        public var id: String {
            key
        }
    }

    /// One project's time, with its issues.
    public struct ProjectTotal: Identifiable {
        /// The project, archived or not.
        public let project: Project
        /// Its counted time.
        public let time: Tally
        /// The issues its entries in the range name, by key. Entries without
        /// an issue are in ``time`` alone.
        public let issues: [IssueTotal]

        /// The project's identifier.
        public var id: PersistentIdentifier {
            project.persistentModelID
        }
    }

    /// One workspace's time, with its projects.
    public struct WorkspaceTotal: Identifiable {
        /// The workspace, archived or not.
        public let workspace: Workspace
        /// Its counted time, entries without a project included.
        public let time: Tally
        /// Its projects with an entry in the range, in their order. Entries
        /// without a project are in ``time`` alone.
        public let projects: [ProjectTotal]
        /// The issues its entries without a project name, by key.
        public let issues: [IssueTotal]

        /// The workspace's identifier.
        public var id: PersistentIdentifier {
            workspace.persistentModelID
        }
    }

    /// One bar of the chart: a day of a week, or the days of one week inside a month.
    public struct Bar: Identifiable {
        /// The bar's days, earliest first.
        public let days: [DayLog]
        /// The time per workspace with an entry on these days.
        public let totals: [WorkspaceTotal]
        /// The time of these days over every workspace.
        public let total: Tally

        /// Midnight at the start of the first day.
        public var start: Date {
            days.first?.day ?? .distantPast
        }

        /// The first day, which tells the bars apart.
        public var id: Date {
            start
        }
    }

    /// The week or the month.
    public let range: HistoryRange
    /// The bars, earliest first, together holding every day of the range once.
    public let bars: [Bar]
    /// The time per workspace with an entry in the range: active ones in
    /// their order, then archived ones.
    public let totals: [WorkspaceTotal]
    /// The range's time over every workspace: the sum of the day views' totals.
    public let total: Tally

    /// Whether no day of the range has an entry.
    public var isEmpty: Bool {
        bars.allSatisfy { $0.days.allSatisfy(\.items.isEmpty) }
    }

    /// The totals of `range`, read from `context` as it stands at `now`.
    public init(_ range: HistoryRange, in context: ModelContext, now: Date, calendar: Calendar) throws {
        self.range = range
        let days = range.bars(calendar: calendar)
        var logs = try DayLog.logs(of: days.flatMap(\.self), in: context, now: now, calendar: calendar)[...]
        bars = days.map { days in
            let ofBar = Array(logs.prefix(days.count))
            logs = logs.dropFirst(days.count)
            let (totals, total) = Self.tally(ofBar)
            return Bar(days: ofBar, totals: totals, total: total)
        }
        (totals, total) = Self.tally(bars.flatMap(\.days))
    }

    /// The time per workspace, project and issue, and over all, of every item in `logs`.
    ///
    /// The one rule behind every total: Week and Month use it per bar and per range, the Day view over one day.
    public static func tally(_ logs: [DayLog]) -> (totals: [WorkspaceTotal], total: Tally) {
        var total = Tally()
        var workspaces: [PersistentIdentifier: (workspace: Workspace, time: Tally)] = [:]
        var projects: [PersistentIdentifier: [PersistentIdentifier: (project: Project, time: Tally)]] = [:]
        // By workspace, then by project or none, then by the issue's key.
        var issues: [PersistentIdentifier: [PersistentIdentifier?: [String: IssueTally]]] = [:]
        for item in logs.flatMap(\.items) {
            total.add(item)
            guard let workspace = item.entry.workspace else { continue }
            let key = workspace.persistentModelID
            workspaces[key, default: (workspace, Tally())].time.add(item)
            let project = item.entry.project
            if let project {
                projects[key, default: [:]][project.persistentModelID, default: (project, Tally())].time.add(item)
            }
            if let link = item.entry.issueLink {
                let projectKey = project?.persistentModelID
                issues[key, default: [:]][projectKey, default: [:]][link.key, default: IssueTally()]
                    .add(item, words: link.issue.words(in: project), isOwnTask: link.trackerKind == .ownTasks)
            }
        }
        let totals = workspaces.values
            .sorted { $0.workspace.isListed(before: $1.workspace) }
            .map { workspace, time in
                let issues = issues[workspace.persistentModelID] ?? [:]
                return WorkspaceTotal(
                    workspace: workspace,
                    time: time,
                    projects: (projects[workspace.persistentModelID] ?? [:]).values
                        .sorted { $0.project.isListed(before: $1.project) }
                        .map { total in
                            ProjectTotal(
                                project: total.project, time: total.time,
                                issues: IssueTally.totals(issues[total.project.persistentModelID]),
                            )
                        },
                    issues: IssueTally.totals(issues[nil]),
                )
            }
        return (totals, total)
    }
}

/// One issue's time and words while ``RangeTotals/tally(_:)`` adds it up.
private struct IssueTally {
    var words: IssueWords?
    var isOwnTask = false
    var time = Tally()

    /// Adds `item`, whose entry names the issue as `words` read, an own task
    /// when `isOwnTask`. Items come earliest first, so the latest words with
    /// a title stay.
    mutating func add(_ item: DayLog.Item, words: IssueWords, isOwnTask: Bool) {
        time.add(item)
        self.isOwnTask = self.isOwnTask || isOwnTask
        if self.words == nil || !words.title.isEmpty {
            self.words = words
        }
    }

    /// The totals of `tallies`, in the order their shown keys, or titles
    /// without one, sort in Finder: by key for every issue but an own task.
    static func totals(_ tallies: [String: IssueTally]?) -> [RangeTotals.IssueTotal] {
        (tallies ?? [:])
            .map { key, tally in
                let words = tally.words ?? IssueWords(key: key, title: "")
                return RangeTotals.IssueTotal(
                    key: key, title: words.title, words: words, isOwnTask: tally.isOwnTask, time: tally.time,
                )
            }
            .sorted { ($0.words.key ?? $0.words.title).localizedStandardCompare($1.words.key ?? $1.words.title)
                == .orderedAscending
            }
    }
}
