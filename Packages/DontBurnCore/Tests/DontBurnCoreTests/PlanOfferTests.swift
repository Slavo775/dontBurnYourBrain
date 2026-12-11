@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #134: where the plan is offered besides "Nothing running": the
// compact panel's footer while a block runs, the expanded panel's "Today",
// the command bar, never a command from outside, and the Dev build's sample
// plan. Read in Prague on Monday 7 December 2026 on the sample workspaces of
// ``Desk``, unless a test says otherwise. Every title is invented.

/// Today's plan at `now`, with `events` in the desk's two calendars.
private func plan(_ desk: Desk, _ events: [CalendarEvent] = [], at now: Date) throws -> DuePlan {
    try DuePlan(dayOff(desk, events, at: now), in: desk.context, calendar: prague)
}

/// What the footer names: `meeting Acme weekly`, `due Acme 10:15+60`,
/// `next Globex 11:30+30`, `next break 30`, or `tracked` when it shows the
/// tracked time.
private func footerLine(_ next: FooterNext?) -> String {
    switch next {
    case let .meeting(meeting): "meeting \(meeting.title)"
    case let .planned(block, isDue: true): "due \(blockLine(block))"
    case let .planned(block, isDue: false): "next \(blockLine(block))"
    case let .plannedBreak(plannedBreak, isDue): "\(isDue ? "due" : "next") break \(plannedBreak.plannedMinutes)"
    case nil: "tracked"
    }
}

/// A row of the expanded panel's "Today": `meeting Acme weekly`, `block Acme`
/// for the running block, `planned Globex 11:30+30`, or `planned break 30`.
private func rowLine(_ row: DayTimeline.Row) -> String {
    switch row {
    case let .planned(block): "planned \(blockLine(block))"
    case let .plannedBreak(plannedBreak): "planned break \(plannedBreak.plannedMinutes)"
    case let .item(item):
        switch item.kind {
        case let .meeting(meeting): "meeting \(meeting.title)"
        case let .entry(entry): "entry \(entry.entry.workspace?.name ?? "")"
        case let .runningBlock(block, _): "block \(block.workspace?.name ?? "")"
        }
    }
}

// MARK: - The footer while a block runs

@Test(arguments: [TimerState.working, .paused, .onBreak])
func `while a block runs the footer names the meeting or planned block that comes first`(state: TimerState) throws {
    let desk = try Desk()
    let early = try desk.stored(desk.globex, monday(9, 30), 30)
    let tie = try desk.stored(desk.globex, monday(10), 30)
    let later = try desk.stored(desk.globex, monday(11, 30), 30)

    func footer(_ planned: TimeBlock?, meetings: MeetingDay? = mondayMeetings, at moment: Date = monday(9)) -> String {
        footerLine(FooterNext(at: moment, while: state, meetings: meetings, planned: planned.map(PlannedItem.block)))
    }

    #expect(footer(early) == "next Globex 9:30+30")
    #expect(footer(later) == "meeting Acme weekly")
    // A meeting wins a tie.
    #expect(footer(tie) == "meeting Acme weekly")
    // A planned block that is due comes before any meeting ahead.
    #expect(footer(later, at: monday(11, 40)) == "due Globex 11:30+30")
    #expect(footer(early, at: monday(9, 45)) == "due Globex 9:30+30")
    #expect(footer(nil) == "meeting Acme weekly")
    #expect(footer(later, meetings: nil) == "next Globex 11:30+30")
    #expect(footer(nil, meetings: nil) == "tracked")
    // The meeting under way is not next: Globex sync at 14:00 is.
    #expect(footer(nil, at: monday(10, 30)) == "meeting Globex sync")
}

@Test(arguments: [TimerState.idle, .idleBreak])
func `with no block running the footer shows the tracked time, whatever is planned`(state: TimerState) throws {
    let desk = try Desk()
    let block = try desk.stored(desk.globex, monday(9, 30), 30)

    #expect(FooterNext(at: monday(9), while: state, meetings: mondayMeetings, planned: .block(block)) == nil)
    #expect(FooterNext(at: monday(9, 45), while: state, meetings: nil, planned: .block(block)) == nil)
}

// MARK: - The expanded panel's "Today"

@Test func `today's rows are the running block, the meetings and the planned blocks ahead, by start then end`() throws {
    let desk = try Desk()
    try desk.add(desk.personal, monday(8, 15), 30)
    try desk.add(desk.globex, monday(11, 30), 30)
    try desk.add(desk.personal, monday(13), 60)
    try desk.add(desk.acme, monday(15), 30)
    // Stored over Globex sync, as a meeting added later leaves one: shorter, so first.
    try desk.stored(desk.acme, monday(14), 15)
    try desk.engine.start(desk.acme, minutes: 60, rhythm: .none, at: monday(9))
    let now = monday(9, 30)
    let timeline = try DayTimeline(
        day: now, entries: [], meetings: mondayMeetings, choices: bothCounted, in: desk.context, now: now,
        calendar: prague,
    )

    let rows = try timeline.rows(ahead: now, planned: plan(desk, at: now).ahead)
    #expect(rows.map(rowLine) == [
        "block Acme",
        "meeting Acme weekly",
        "planned Globex 11:30+30",
        "planned Personal 13:00+60",
        "planned Acme 14:00+15",
        "meeting Globex sync",
        "planned Acme 15:00+30",
    ])
    #expect(Set(rows.map(\.id)).count == rows.count)
}

@Test func `today's rows leave out missed and started blocks, and with no plan are the items ahead alone`() throws {
    let desk = try Desk()
    let missed = try desk.add(desk.personal, monday(8, 15), 30)
    let started = try desk.add(desk.globex, monday(11, 30), 30)
    let now = monday(11, 40)
    try desk.engine.start(planned: started, at: now)
    let timeline = try DayTimeline(
        day: now, entries: [], meetings: mondayMeetings, choices: bothCounted, in: desk.context, now: now,
        calendar: prague,
    )

    let rows = timeline.rows(ahead: now, planned: [missed, started])
    #expect(rows.map(rowLine) == ["block Globex", "meeting Globex sync"])
    #expect(rows.map(\.id) == timeline.ahead(of: now).map(\.id))
    #expect(timeline.rows(ahead: now, planned: []).map(\.id) == timeline.ahead(of: now).map(\.id))
}

// MARK: - The command bar

@Test func `with the field empty the bar offers the block that is due, and nothing before it is due`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 60)
    let due = try plan(desk, at: monday(11, 40))
    let early = try plan(desk, at: monday(11))
    let off = try dayOff(desk, at: monday(11, 40))

    #expect(BarCommand.planResults(for: "", plan: due, dayOff: off) == [BarResult(.startPlanned(acme))])
    #expect(BarCommand.planResults(for: "   ", plan: due, dayOff: off) == [BarResult(.startPlanned(acme))])
    #expect(try BarCommand.planResults(for: "", plan: early, dayOff: dayOff(desk, at: monday(11))).isEmpty)
    #expect(BarCommand.planResults(for: "", plan: nil, dayOff: off).isEmpty)
}

@Test func `next and its beginnings offer the block due, else the next one, and any other text nothing`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 60)
    let globex = try desk.add(desk.globex, monday(15), 45)
    func rows(_ text: String, at now: Date) throws -> [BarResult] {
        try BarCommand.planResults(for: text, plan: plan(desk, at: now), dayOff: dayOff(desk, at: now))
    }

    for text in ["n", "ne", "NEX", "next", "  Next  "] {
        #expect(try rows(text, at: monday(11)) == [BarResult(.startPlanned(acme))], "\(text)")
        #expect(try rows(text, at: monday(11, 40)) == [BarResult(.startPlanned(acme))], "\(text)")
        #expect(try rows(text, at: monday(13)) == [BarResult(.startPlanned(globex))], "\(text)")
        #expect(try rows(text, at: monday(16)).isEmpty, "\(text)")
    }
    for text in ["nextt", "next 1", "next block", "nx", "x", "acme", "start"] {
        #expect(try rows(text, at: monday(11, 40)).isEmpty, "\(text)")
    }
    #expect(BarCommand.planResults(for: "next", plan: nil, dayOff: DayOff()).isEmpty)
}

@Test func `the bar asks once for a block whose workspace is off, and is quiet on a quiet day`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 60)
    let globex = try desk.add(desk.globex, monday(15), 45)
    let events = [outOfOffice(monday(11, 35), monday(13)), outOfOffice(monday(16), monday(17), in: globexProjects)]
    func rows(_ text: String, at now: Date, _ events: [CalendarEvent]) throws -> [BarResult] {
        try BarCommand.planResults(for: text, plan: plan(desk, events, at: now), dayOff: dayOff(desk, events, at: now))
    }

    #expect(try rows("", at: monday(11, 40), events) == [BarResult(.startPlanned(acme), timeOff: .until(monday(13)))])
    #expect(try rows("next", at: monday(11, 40), events)
        == [BarResult(.startPlanned(acme), timeOff: .until(monday(13)))])
    // Off only later today, its start does not ask.
    #expect(try rows("", at: monday(15, 10), events) == [BarResult(.startPlanned(globex))])

    let quiet = [acmeAllDay, globexAllDay]
    #expect(try dayOff(desk, quiet, at: monday(11, 40)).isQuiet)
    #expect(try rows("", at: monday(11, 40), quiet).isEmpty)
    #expect(try rows("next", at: monday(11, 40), quiet) == [BarResult(.startPlanned(acme), timeOff: .allDay)])
}

// MARK: - From outside the app

@Test func `a command from outside never starts a planned block, not even with one due`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11, 30), 60)
    let off = try dayOff(desk, at: monday(11, 40))
    func action(_ text: String) throws(OutsideRefusal) -> BarAction {
        try OutsideCommand.action(
            for: text, in: .idle, workspaces: desk.workspaces, dueBreakMinutes: nil, lastBreakMinutes: 15, dayOff: off,
        )
    }

    #expect(try plan(desk, at: monday(11, 40)).offered === acme)
    for text in ["next", "n", "NEXT", "nex", "next acme"] {
        #expect(throws: OutsideRefusal.noMatch, "\(text)") { try action(text) }
    }
    #expect(!OutsideCommand.isAllowed(.startPlanned(acme)))
    // A workspace's own start still works from outside.
    #expect(try action("acme") == .start(desk.acme, minutes: 60))
}

// MARK: - The Dev build's sample plan

@Test func `the sample plan's argument takes soon, due, meeting and none, and nothing else`() {
    #expect(SamplePlan(launchArgument: "soon") == .soon)
    #expect(SamplePlan(launchArgument: "due") == .due)
    #expect(SamplePlan(launchArgument: "meeting") == .meeting)
    #expect(SamplePlan(launchArgument: "none") == .empty)
    for raw in [nil, "", "None", "SOON", "empty", "soon ", String(repeating: "s", count: 17)] {
        #expect(SamplePlan(launchArgument: raw) == nil, "\(raw ?? "nil")")
    }
}

/// The sample set seeded at `now`, with the timer in `scenario` when given.
private func sampleStore(at now: Date, scenario: TimerScenario? = nil) throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now, calendar: prague)
    try scenario?.apply(to: context, now: now)
    return context
}

/// The planned blocks of `context`, by start.
private func plannedBlocks(_ context: ModelContext) throws -> [TimeBlock] {
    try blocks(context).filter(\.isPlanned)
}

@Test func `soon adds Acme on Web shop and ACM-412 for 30 minutes, at the whole second a minute on`() throws {
    let now = tuesday(16).addingTimeInterval(0.4)
    let context = try sampleStore(at: now)
    let before = try plannedBlocks(context).map(\.id)

    try SamplePlan.soon.apply(to: context, now: now)

    let added = try #require(try plannedBlocks(context).first { !before.contains($0.id) })
    #expect(try plannedBlocks(context).count == before.count + 1)
    #expect(added.workspace?.name == "Acme")
    #expect(added.project?.name == "Web shop")
    #expect(added.issueLink?.key == "ACM-412")
    #expect(added.plannedMinutes == 30)
    #expect(added.plannedStart == tuesday(16, 1).addingTimeInterval(1))
    #expect(added.focusPreset?.name == "25/5")
    #expect(SamplePlan.soon.meetings(at: now).isEmpty)
}

@Test func `started, the sample block runs with its workspace, project, issue and rhythm`() throws {
    let now = tuesday(16)
    let context = try sampleStore(at: now)
    try SamplePlan.due.apply(to: context, now: now)
    let engine = TimerEngine(context: context)
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    let due = try #require(try DayPlan(day, in: context, now: now).due)
    #expect(due.plannedStart == tuesday(15, 50))

    try engine.start(planned: due, at: now)

    let running = try #require(try engine.runningBlock())
    #expect(running === due)
    #expect(running.workspace?.name == "Acme")
    #expect(running.project?.name == "Web shop")
    #expect(running.issueLink?.key == "ACM-412")
    #expect((running.focusMinutes, running.breakMinutes) == (25, 5))
    // The sample has no work before it, so started 10 minutes late it runs only to its planned end at 16:20.
    #expect(try engine.settle(at: now).blockTimeLeft == mins(20))
    // Its 25 minutes of focus outlast the block, so no break fits: the panel shows no "break in".
    #expect(try engine.rhythm(at: now)?.nextBreak == nil)
}

@Test func `meeting puts the block inside a short meeting, so it is announced when that ends`() throws {
    let now = tuesday(16).addingTimeInterval(0.4)
    let context = try sampleStore(at: now)
    try SamplePlan.meeting.apply(to: context, now: now)
    let standup = try #require(SamplePlan.meeting.meetings(at: now).first)
    #expect(SamplePlan.meeting.meetings(at: now).count == 1)
    #expect(standup.title == "Acme standup")
    #expect(standup.calendarID == acmeTeam)
    #expect(standup.start == tuesday(16).addingTimeInterval(1))
    #expect(standup.end == tuesday(16, 1).addingTimeInterval(31))

    let counted = CalendarChoices(SampleData.calendars.map {
        CalendarChoice(calendarID: $0.id, isCounted: true, workspaceID: nil)
    })
    let day = MeetingDay(now, in: prague, events: [standup], choices: counted)
    let due = try DuePlan(DayPlan(day, in: context, now: now), dayOff: DayOff())
    let block = try #require(due.plan.blocks.first { $0.plannedStart == tuesday(16).addingTimeInterval(31) })
    #expect(due.announcements.first { $0.block == block.id }?.date == standup.end)
}

@Test func `none removes every planned block and leaves the running one`() throws {
    let now = tuesday(16)
    let context = try sampleStore(at: now, scenario: .running)
    #expect(try !plannedBlocks(context).isEmpty)

    try SamplePlan.empty.apply(to: context, now: now)

    #expect(try plannedBlocks(context).isEmpty)
    #expect(try TimerEngine(context: context).runningBlock() != nil)
}

// MARK: - Card #153: planned breaks in the footer and in "Today"

@Test(arguments: [TimerState.working, .paused, .onBreak])
func `while a block runs the footer names a planned break coming first, due or next`(state: TimerState) throws {
    let desk = try Desk()
    let early = try desk.storedBreak(monday(9, 30), 30)
    let tie = try desk.storedBreak(monday(10), 30)

    func footer(_ item: TimeBlock, meetings: MeetingDay? = mondayMeetings, at time: Date = monday(9)) -> String {
        footerLine(FooterNext(at: time, while: state, meetings: meetings, planned: .plannedBreak(item)))
    }

    #expect(footer(early) == "next break 30")
    #expect(footer(early, at: monday(9, 45)) == "due break 30")
    // A meeting wins a tie, and a break that is due comes before any meeting ahead.
    #expect(footer(tie) == "meeting Acme weekly")
    #expect(footer(tie, at: monday(10, 5)) == "due break 30")
    #expect(footer(tie, meetings: nil) == "next break 30")
    #expect(FooterNext(at: monday(9, 45), while: .idle, meetings: nil, planned: .plannedBreak(early)) == nil)
}

@Test func `today's rows list the breaks never started and not over, in time order with the rest`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(11, 30), 30)
    let lunch = try desk.addBreak(monday(12), 60)
    let started = try desk.addBreak(monday(13), 15, "Coffee")
    let over = try desk.addBreak(monday(8, 15), 15, "Early")
    try desk.addBreak(monday(15), 30, "Walk")
    _ = try desk.engine.start(plannedBreak: started, at: monday(9))
    let now = monday(9, 30)
    let timeline = try DayTimeline(
        day: now, entries: [], meetings: mondayMeetings, choices: bothCounted, in: desk.context, now: now,
        calendar: prague,
    )
    let due = try plan(desk, at: now)

    #expect(breakLines(due.breaksAhead) == ["Lunch 12:00+60", "Walk 15:00+30"])
    let rows = timeline.rows(ahead: now, planned: due.ahead, breaks: due.plan.breaks)
    #expect(rows.map(rowLine) == [
        "meeting Acme weekly",
        "planned Globex 11:30+30",
        "planned break 60",
        "meeting Globex sync",
        "planned break 30",
    ])
    #expect(Set(rows.map(\.id)).count == rows.count)
    #expect(rows.contains { $0.id == DayTimeline.Row.plannedBreak(lunch).id })
    #expect(!rows.contains { $0.id == DayTimeline.Row.plannedBreak(over).id })
}
