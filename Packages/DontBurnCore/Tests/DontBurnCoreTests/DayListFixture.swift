@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #175: Today's list, see ``DayList``, on the Dev build's sample set
// and on a desk's Monday 7 December 2026 in Prague. Every title is invented.

/// Thursday 15 January 2026 at 12:10:30 in Prague, the Dev build's sample moment.
let listMoment = local(1, 15, 12, 10, second: 30)

/// The sample set at `now`, seeded as the Dev build seeds it with
/// `-DontBurnSampleData YES -DontBurnTimerState running`, `timeOff` as
/// `-DontBurnSampleTimeOff` and `plan` as `-DontBurnSamplePlan`, with its
/// calendars counted in Acme and Globex, or no calendar at all, as with
/// `-DontBurnCalendarAccess refused`.
struct SampleDay {
    let context: ModelContext
    let now: Date
    let timeOff: SampleTimeOff?
    let choices: CalendarChoices
    let hasCalendar: Bool

    init(
        now: Date = listMoment, timeOff: SampleTimeOff? = .halfDay, plan: SamplePlan = .lunch,
        calendar hasCalendar: Bool = true,
    ) throws {
        let context = try ModelContext(ModelStore.inMemory())
        try SampleData.seed(into: context, now: now, calendar: prague)
        try SampleData.seedHistory(into: context, now: now, calendar: prague)
        try SampleData.seedReview(into: context, now: now, calendar: prague)
        try SampleData.seedWorklogs(into: context, now: now, calendar: prague)
        try TimerScenario.running.apply(to: context, now: now)
        if let timeOff {
            try SampleData.seedTimeOff(timeOff, into: context, now: now, calendar: prague)
        }
        try plan.apply(to: context, now: now)
        try plan.seedHistory(into: context, now: now, calendar: prague)
        let workspaces = try Dictionary(
            context.fetch(FetchDescriptor<Workspace>()).map { ($0.name, $0.id) },
            uniquingKeysWith: { first, _ in first },
        )
        self.context = context
        self.now = now
        self.timeOff = timeOff
        self.hasCalendar = hasCalendar
        choices = counting((acmeTeam, workspaces["Acme"]), (globexProjects, workspaces["Globex"]))
    }

    /// The meetings and Out of office entries of the day that holds `day`,
    /// or none without a calendar.
    func meetings(on day: Date) -> MeetingDay {
        guard hasCalendar else { return MeetingDay(day, in: prague, events: [], choices: CalendarChoices([])) }
        let away = timeOff.map { SampleData.outOfOffice($0, on: now, in: prague) } ?? []
        return MeetingDay(day, in: prague, events: SampleData.meetings(on: day, in: prague) + away, choices: choices)
    }

    /// The day `days` from today as Today reads it: its list, and its rows
    /// in the order its timeline lays them out.
    func shown(_ days: Int) throws -> (list: DayList, timeline: [String]) {
        let day = try #require(prague.date(byAdding: .day, value: days, to: now))
        let meetings = meetings(on: day)
        let log = try DayLog(day: day, in: context, now: now, calendar: prague)
        let timeline = try DayTimeline(
            day: day, entries: log.items, meetings: meetings, choices: meetings.choices, in: context, now: now,
            calendar: prague,
        )
        if days < 0 {
            let past = try PastPlan(meetings, log: log, workingHours: .standard, in: context, now: now)
            return (DayList(timeline, past: past), timelineLines(timeline, past: past))
        }
        let planning = try PlanningDay(meetings, workingHours: .standard, in: context, now: now)
        return (DayList(timeline, planning: planning), timelineLines(timeline, planning: planning))
    }
}

/// `date` on Prague's clock, with its seconds when it has any, such as `10:00:30`.
func listClock(_ date: Date) -> String {
    let parts = prague.dateComponents([.hour, .minute, .second], from: date)
    let seconds = parts.second.map { $0 == 0 ? "" : String(format: ":%02ld", $0) } ?? ""
    return String(format: "%ld:%02ld", parts.hour ?? 0, parts.minute ?? 0) + seconds
}

/// One row of the list or one item of the timeline: what it is and where it lies.
struct ListSpan {
    let kind: DayList.Kind
    let start: Date
    let end: Date

    /// What it is, such as `10:00–11:00 meeting Globex planning not counted`,
    /// `12:00:30–13:00:30 break Lunch` or `13:30–0:00 free`.
    var line: String {
        let what = switch kind {
        case let .item(item):
            switch item.kind {
            case let .meeting(meeting):
                "meeting \(meeting.title)" + (item.isNotTracked ? " not tracked" : "")
                    + (item.isCounted ? "" : " not counted")
            case let .entry(entry): "entry \(entry.entry.workspace?.name ?? "-") \(entry.entry.kind.rawValue)"
            case let .runningBlock(block, _): "running \(block.workspace?.name ?? "-")"
            }
        case let .planned(.block(block)): "planned \(block.workspace?.name ?? "-")"
        case let .planned(.plannedBreak(plannedBreak)): "break \(plannedBreak.note)"
        case let .pastPlanned(block):
            "planned \(block.block.workspace?.name ?? "-")" + (block.isMissed ? " missed" : "")
        case let .offHours(off): "off \(off.workspace?.name ?? "every")"
        case .free: "free"
        }
        return "\(listClock(start))–\(listClock(end)) \(what)"
    }

    init(_ kind: DayList.Kind, _ start: Date, _ end: Date) {
        self.kind = kind
        self.start = start
        self.end = end
    }

    /// `kind` at `interval` clipped to `day`, as the timeline draws a planned item.
    init(_ kind: DayList.Kind, clipping interval: DateInterval, to day: DateInterval) {
        let start = min(max(interval.start, day.start), day.end)
        self.init(kind, start, max(start, min(interval.end, day.end)))
    }
}

/// Each row of `list`, as ``ListSpan/line`` says it.
func rowLines(of list: DayList) -> [String] {
    list.rows.map { ListSpan($0.kind, $0.start, $0.end).line }
}

/// `spans` in the order Today's timeline gives them lanes and VoiceOver
/// reads them, as `TodayTimeline.places(ofUnsorted:)` sorts them: by start,
/// and for a tie in the order they are drawn in.
private func inTimelineOrder(_ spans: [ListSpan]) -> [String] {
    spans.enumerated()
        .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
        .map(\.element.line)
}

/// The items of `timeline` and its time off, drawn first, in that order.
private func drawnFirst(_ timeline: DayTimeline) -> [ListSpan] {
    timeline.items.map { ListSpan(.item($0), $0.start, $0.end) }
        + timeline.offHours.map { ListSpan(.offHours($0), $0.start, $0.end) }
}

/// Today's or a later day's timeline as `TodayPlan` draws it: its items, its
/// time off, then the plan's blocks, breaks and openings.
func timelineLines(_ timeline: DayTimeline, planning: PlanningDay) -> [String] {
    let planned = planning.plan.blocks.map(PlannedItem.block) + planning.plan.breaks.map(PlannedItem.plannedBreak)
    return inTimelineOrder(
        drawnFirst(timeline)
            + planned.map { ListSpan(.planned($0), clipping: $0.plannedInterval, to: timeline.bounds) }
            + planning.openings.map { ListSpan(.free($0), $0.interval.start, $0.interval.end) },
    )
}

/// A past day's timeline as `HistoryPlanView` draws it: its items, its time
/// off, then its plan behind them.
func timelineLines(_ timeline: DayTimeline, past: PastPlan) -> [String] {
    inTimelineOrder(
        drawnFirst(timeline)
            + past.blocks.map { ListSpan(.pastPlanned($0), clipping: $0.interval, to: timeline.bounds) },
    )
}

/// A day of a desk as Today reads it.
struct DeskDay {
    let timeline: DayTimeline
    let meetings: MeetingDay
    let log: DayLog

    /// The day that holds `date`, Monday unless said, on `desk` at `now`,
    /// 12:00 on Monday unless said, with `events` in the desk's calendars and
    /// the working day from 9:00 to 17:00.
    init(_ desk: Desk, _ events: [CalendarEvent] = [], on date: Date = monday(12), at now: Date = monday(12)) throws {
        meetings = desk.day(events, on: date)
        log = try DayLog(day: date, in: desk.context, now: now, calendar: prague)
        timeline = try DayTimeline(
            day: date, entries: log.items, meetings: meetings, choices: desk.calendars, in: desk.context, now: now,
            calendar: prague, workingHours: nineToFive,
        )
    }
}

/// The list of the day that holds `date` on `desk` at `now`, as Today shows
/// today and a later day, with `events` in the desk's calendars.
func plannedList(
    _ desk: Desk, _ events: [CalendarEvent] = [], on date: Date = monday(12), at now: Date = monday(12),
) throws -> DayList {
    let day = try DeskDay(desk, events, on: date, at: now)
    let planning = try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: now)
    return DayList(day.timeline, planning: planning)
}

/// The list of the day that holds `date` on `desk` at `now`, Tuesday 9:00
/// unless said, as Today shows an earlier day, with `events` in the desk's calendars.
func pastList(
    _ desk: Desk, _ events: [CalendarEvent] = [], on date: Date = monday(12), at now: Date = tuesday(9),
) throws -> DayList {
    let day = try DeskDay(desk, events, on: date, at: now)
    let past = try PastPlan(day.meetings, log: day.log, workingHours: nineToFive, in: desk.context, now: now)
    return DayList(day.timeline, past: past)
}

/// The one row of `list` that `line` names, as ``ListSpan/line`` says it.
func listRow(_ list: DayList, _ line: String) throws -> DayList.Row {
    let found = list.rows.filter { ListSpan($0.kind, $0.start, $0.end).line == line }
    try #require(found.count == 1, "\(rowLines(of: list))")
    return try #require(found.first)
}

/// What `action` does, such as `edit Acme 9:00`, `remove break Lunch`,
/// `add break 12:15–13:00` or `count meeting Acme weekly`, or `none`.
func actionLine(_ action: DayList.Action?) -> String {
    func planned(_ item: PlannedItem) -> String {
        switch item {
        case let .block(block): "block \(block.workspace?.name ?? "-")"
        case let .plannedBreak(plannedBreak): "break \(plannedBreak.note)"
        }
    }
    return switch action {
    case let .edit(entry): "edit \(entry.workspace?.name ?? "-") \(listClock(entry.start))"
    case let .delete(entry): "delete \(entry.workspace?.name ?? "-") \(listClock(entry.start))"
    case let .open(item): "open \(planned(item))"
    case let .remove(item): "remove \(planned(item))"
    case let .add(item):
        "add \(item.isBreak ? "break" : "block") \(listClock(item.start))–\(listClock(item.end))"
            + (item.minutes.map { " \($0) minutes" } ?? "")
    case let .meeting(step, offer): "\(step) meeting \(offer.meeting.title)"
    case nil: "none"
    }
}

/// What each intent does on the row of `list` that `line` names: Return,
/// Space or a click, VoiceOver's "Add break…", and Delete.
func intentLines(_ list: DayList, on line: String) throws -> [String] {
    let id = try listRow(list, line).id
    return [DayList.Intent.open, .addBreak, .remove].map { actionLine(list.action($0, on: id)) }
}

/// Monday on a desk: Acme worked 9:00–9:30, Acme weekly runs from 10 to 11
/// with nothing tracked, a break "Lunch" is planned 13:00–13:30, Acme's block
/// 15:00–16:00, and Globex is out of office 16:30–17:00.
func busyMonday() throws -> (desk: Desk, events: [CalendarEvent]) {
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(9), monday(9, 30))
    try desk.storedBreak(monday(13), 30)
    try desk.stored(desk.acme, monday(15), 60)
    let events = [
        calendarEvent("Acme weekly", monday(10), monday(11)),
        outOfOffice(monday(16, 30), monday(17), in: globexProjects),
    ]
    return (desk, events)
}
