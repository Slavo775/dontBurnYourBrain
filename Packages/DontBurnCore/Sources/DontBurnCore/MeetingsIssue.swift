import Foundation
import SwiftData

// Where a calendar's meetings are logged: "Log meetings to" under each
// calendar in Settings, Calendars, and the new-month prompt. The choice lives
// on this Mac only, and an entry keeps the issue it got when it was added.

/// How a calendar names the issue its meetings are logged to.
public enum MeetingsIssueMode: String, CaseIterable, Sendable {
    /// No issue of its own: a meeting is logged as before, with the block's
    /// issue inside a block of the calendar's workspace, and with none otherwise.
    case askEachTime
    /// One issue for good, such as `ACM-100` "Meetings".
    case oneIssue
    /// An issue for each month, picked once a month, which never carries into the next.
    case perMonth
}

/// One month of one year, as a calendar counts it, such as December 2026.
public struct YearMonth: Hashable, Comparable, Sendable {
    /// The year, such as 2026.
    public let year: Int
    /// The month, 1 for January to 12 for December.
    public let month: Int

    /// The month `month` of `year`.
    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    /// The month that holds `date` in `calendar`, whose time zone counts.
    public init(_ date: Date, in calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month], from: date)
        self.init(year: parts.year ?? 0, month: parts.month ?? 0)
    }

    /// The month's first moment in `calendar`, such as for its name.
    public func start(in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month)) ?? .distantPast
    }

    /// Whether `first` comes before `second`.
    public static func < (first: Self, second: Self) -> Bool {
        (first.year, first.month) < (second.year, second.month)
    }
}

/// The issue a calendar's meetings are logged to: its project, and its key.
public struct MeetingsIssue: Hashable, Sendable {
    /// The ``SchemaV14/Project/id`` of the issue's project, or `nil` for
    /// none, so a meeting is logged as if no issue were set.
    public let projectID: UUID?
    /// The issue's key, such as `ACM-100`.
    public let key: String
    /// The issue as he picked it, with its title and address, which a meeting
    /// entry takes when the project's entries know no title for ``key``, or
    /// `nil` for one read back by its key alone.
    public let picked: Issue?

    /// The issue `key` of the project `projectID`.
    public init(projectID: UUID?, key: String) {
        self.projectID = projectID
        self.key = key
        picked = nil
    }

    /// The issue `picked`, which he picked in the project `projectID`.
    public init(projectID: UUID?, picked: Issue) {
        self.projectID = projectID
        key = picked.key
        self.picked = picked
    }
}

/// One counted calendar's "Log meetings to": its mode, its one issue and the
/// issue of each month.
struct CalendarMeetings: Hashable, Sendable {
    let mode: MeetingsIssueMode
    let issue: MeetingsIssue?
    var months: [YearMonth: MeetingsIssue] = [:]

    /// The meetings part of `choice`, with no month yet.
    init(_ choice: CalendarChoice) {
        mode = choice.meetingsMode
        issue = choice.meetingsIssueKey.flatMap { key in
            key.isEmpty ? nil : MeetingsIssue(projectID: choice.meetingsProjectID, key: key)
        }
    }
}

/// What a click that logs a meeting does first.
public enum MeetingLogStep: Hashable, Sendable {
    /// Logs the meeting at once with this issue, or by the rules without a
    /// calendar issue with `nil`. See ``TimerEngine/take(_:in:issue:note:at:)``.
    case log(MeetingsIssue?)
    /// Asks for the issue of the meeting's month first.
    case ask(MeetingsMonthPrompt)
}

/// The new-month prompt: a calendar logs its meetings to an issue per month,
/// and the meeting's month has none yet. "The meetings issue ACM-100 is set
/// for November. Choose the issue for December."
///
/// A pick keeps the month's issue and logs the meeting with it, see
/// ``CalendarConnection/pick(_:on:then:)``. Closing it keeps and logs
/// nothing, so the meeting stays offered.
public struct MeetingsMonthPrompt: Hashable, Sendable {
    /// A month that has an issue.
    public struct Nearest: Hashable, Sendable {
        /// The month.
        public let month: YearMonth
        /// Its issue.
        public let issue: MeetingsIssue
    }

    /// The ``EventCalendar/id`` of the meeting's calendar.
    public let calendarID: String
    /// The workspace the calendar belongs to, whose projects the prompt offers.
    public let workspaceID: UUID
    /// The meeting's month, which has no issue.
    public let month: YearMonth
    /// The month nearest to ``month`` that has an issue: the latest earlier
    /// one, else the earliest later one, or `nil` when no month has one.
    public let nearest: Nearest?
}

public extension CalendarChoices {
    /// How the counted calendar `calendarID`, which belongs to a workspace,
    /// names its meetings' issue, or Ask each time for any other.
    func meetingsMode(ofCalendar calendarID: String) -> MeetingsIssueMode {
        meetings[calendarID]?.mode ?? .askEachTime
    }

    /// The issue the meetings of `month` of the counted calendar
    /// `calendarID` are logged to: its one issue, or that month's, as its
    /// mode says. `nil` for Ask each time, while none is set, or for a
    /// calendar that is not counted or has no workspace.
    func meetingsIssue(ofCalendar calendarID: String, in month: YearMonth) -> MeetingsIssue? {
        guard let meetings = meetings[calendarID] else { return nil }
        return switch meetings.mode {
        case .askEachTime: nil
        case .oneIssue: meetings.issue
        case .perMonth: meetings.months[month]
        }
    }

    /// What a click that logs `meeting` in the workspace `workspaceID` does
    /// first, as its calendar's "Log meetings to" says. The meeting's month
    /// is the month of its start in `calendar`, so a meeting from 23:30 on
    /// 30 November to 0:30 counts in November, whenever it is logged.
    ///
    /// It logs with the calendar's issue for that month, or asks for the
    /// month's issue when the calendar's mode is An issue per month and the
    /// month has none. It logs with no issue for Ask each time, while no
    /// issue is set, and in another workspace than the calendar's, whose
    /// issue it never takes.
    func step(logging meeting: CalendarEvent, in workspaceID: UUID?, calendar: Calendar) -> MeetingLogStep {
        let id = meeting.calendarID
        let month = YearMonth(meeting.start, in: calendar)
        guard let own = self.workspaceID(ofCalendar: id), own == workspaceID else { return .log(nil) }
        guard let meetings = meetings[id], meetings.mode == .perMonth, meetings.months[month] == nil else {
            return .log(meetingsIssue(ofCalendar: id, in: month))
        }
        let earlier = meetings.months.keys.filter { $0 < month }.max()
        let nearest = (earlier ?? meetings.months.keys.filter { $0 > month }.min()).flatMap { month in
            meetings.months[month].map { MeetingsMonthPrompt.Nearest(month: month, issue: $0) }
        }
        return .ask(MeetingsMonthPrompt(calendarID: id, workspaceID: own, month: month, nearest: nearest))
    }
}

public extension CalendarConnection {
    /// Keeps `mode` for the meetings of the calendar `calendarID`. Its one
    /// issue and its months stay, for a switch back. When the save fails,
    /// nothing changes.
    func setMeetingsMode(_ mode: MeetingsIssueMode, calendarID: String) throws {
        try change(calendarID) { $0.meetingsMode = mode }
    }

    /// Keeps `issue`, or none with `nil`, where the meetings of the calendar
    /// `calendarID` go, as its stored mode says: its one issue, or the issue
    /// of the month that holds `now` in `calendar`, so earlier months are set
    /// through the prompt only. With Ask each time it keeps nothing. When the
    /// save fails, nothing changes.
    func setMeetingsIssue(_ issue: MeetingsIssue?, calendarID: String, at now: Date, calendar: Calendar) throws {
        let choice = try context.fetch(FetchDescriptor<CalendarChoice>(
            predicate: #Predicate { $0.calendarID == calendarID },
        )).first
        switch choice?.meetingsMode ?? .askEachTime {
        case .askEachTime:
            return
        case .oneIssue:
            try change(calendarID) { choice in
                choice.meetingsProjectID = issue?.projectID
                choice.meetingsIssueKey = issue?.key
            }
        case .perMonth:
            try setMeetingsIssue(issue, calendarID: calendarID, month: YearMonth(now, in: calendar))
        }
    }

    /// What a click that logs `meeting` in the workspace `workspaceID` does,
    /// see ``CalendarChoices/step(logging:in:calendar:)``: it logs it at
    /// once through `log`, with the issue its calendar names or none, and
    /// returns `nil`, or it logs nothing and returns the new-month prompt to
    /// show first.
    func log(
        _ meeting: CalendarEvent, in workspaceID: UUID?, calendar: Calendar, by log: (MeetingsIssue?) -> Void,
    ) -> MeetingsMonthPrompt? {
        switch choices.step(logging: meeting, in: workspaceID, calendar: calendar) {
        case let .log(issue):
            log(issue)
            return nil
        case let .ask(prompt):
            return prompt
        }
    }

    /// His pick on `prompt`: keeps `issue` as the issue of the prompt's month,
    /// so the month's other meetings ask no more, then logs the meeting with
    /// it through `log`. Closing the prompt calls nothing, so nothing is kept
    /// or logged. When keeping fails, it throws and logs nothing.
    func pick(_ issue: MeetingsIssue, on prompt: MeetingsMonthPrompt, then log: (MeetingsIssue?) -> Void) throws {
        try setMeetingsIssue(issue, calendarID: prompt.calendarID, month: prompt.month)
        log(issue)
    }

    /// Keeps `issue` as the issue of `month` for the meetings of the calendar
    /// `calendarID`, in every row of that month or a new one, or with `nil`
    /// removes the month's rows, and saves. When the save fails, nothing changes.
    internal func setMeetingsIssue(_ issue: MeetingsIssue?, calendarID: String, month: YearMonth) throws {
        let (year, number) = (month.year, month.month)
        let rows = try context.fetch(FetchDescriptor<MeetingsMonth>(
            predicate: #Predicate { $0.calendarID == calendarID && $0.year == year && $0.month == number },
        ))
        if let issue {
            if rows.isEmpty {
                context.insert(MeetingsMonth(calendarID: calendarID, month: month, issue: issue))
            }
            for row in rows {
                row.projectID = issue.projectID
                row.issueKey = issue.key
            }
        } else {
            rows.forEach(context.delete)
        }
        try saveOrRollBack()
    }
}

/// A meeting's issue as an entry in its workspace names it: the project,
/// and the issue with the account it is linked from.
public struct MeetingsLink {
    /// The issue's project, in the meeting's workspace.
    public let project: Project
    /// The issue, with the title and address the project's entries know.
    public let issue: Issue
    let account: TrackerAccount?
}

extension TimerEngine {
    /// `issue` as a meeting entry in `workspace` names it, with the title and
    /// address the project's entries know for its key, else those it was
    /// picked with, see ``MeetingsIssue/picked``, or `nil` when there is none,
    /// or its project is gone, belongs to another workspace, is not time
    /// tracked or cannot link it. The meeting is then logged as if the
    /// calendar named no issue.
    func meetingsLink(_ issue: MeetingsIssue?, in workspace: Workspace?) throws -> MeetingsLink? {
        guard let issue, let projectID = issue.projectID, let workspace else { return nil }
        let project = try context.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })).first
        // `try?` turns the refusal into "no calendar issue", which is all a refusal means here.
        guard let project, (try? project.checkAssignable(to: workspace)) != nil else { return nil }
        let known = project.titledIssue(key: issue.key) ?? issue.picked
            ?? Issue(trackerKind: nil, key: issue.key, title: "")
        guard let linked = known.linkable(for: project) else { return nil }
        return MeetingsLink(project: project, issue: linked.issue, account: linked.account)
    }

    /// Gives `entry` the calendar's issue of `link`, with its project and the
    /// project's workspace.
    func give(_ entry: TimeEntry, _ link: MeetingsLink) throws {
        entry.workspace = link.project.workspace
        entry.project = link.project
        try entry.link(link.issue, from: link.account)
    }
}
