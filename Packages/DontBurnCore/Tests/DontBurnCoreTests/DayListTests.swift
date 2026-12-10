@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #175: Today's list shows the day its timeline shows, as rows: the
// meetings, the time off for part of a day, the entries, the running block,
// the planned blocks and breaks, and the free time, in the timeline's order.
// Read on the Dev build's sample set at ``listMoment``, with Globex out of
// office in the morning and the lunch plan, unless a test says otherwise.

@Test(arguments: [0, 1, -1])
func `today, tomorrow and yesterday list the timeline's items in the timeline's order`(days: Int) throws {
    let shown = try SampleDay().shown(days)

    #expect(rowLines(of: shown.list) == shown.timeline)
}

@Test func `today lists every kind of row, the plan and what happened among each other in time order`() throws {
    let list = try SampleDay().shown(0).list

    // Globex planning starts at 10:00 and the break entry at 10:00:30, so the meeting comes first.
    #expect(rowLines(of: list) == [
        "9:00–13:00 off Globex",
        "9:10:30–10:00:30 entry Acme work",
        "9:30–10:00 meeting Acme weekly not tracked",
        "10:00–11:00 meeting Globex planning not counted",
        "10:00:30–10:10:30 entry Acme break",
        "10:10:30–10:40:30 entry Acme work",
        "10:30–11:30 meeting Acme design review not tracked",
        "10:40:30–11:10:30 entry Globex meeting",
        "11:34:30–13:34:30 running Acme",
        "12:00:30–13:00:30 break Lunch",
        "13:34:30–16:00 free",
        "16:00–17:00 planned Globex",
        "17:00–17:30 free",
        "17:30–18:15 planned Personal",
        "18:15–0:00 free",
    ])
    #expect(list.canPlan)
    #expect(list.empty == nil)
}

@Test func `tomorrow lists its meetings and the free time around them, and yesterday what happened`() throws {
    let day = try SampleDay()
    let tomorrow = try day.shown(1).list
    let yesterday = try day.shown(-1).list

    #expect(rowLines(of: tomorrow) == [
        "0:00–9:30 free",
        "9:30–10:00 meeting Acme weekly",
        "10:00–11:00 meeting Globex planning",
        "10:30–11:30 meeting Acme design review",
        "11:30–0:00 free",
    ])
    #expect(tomorrow.canPlan)
    #expect(!yesterday.canPlan)
    #expect(!yesterday.rows.isEmpty)
    #expect(yesterday.rows.allSatisfy { !$0.isFree })
}

@Test(arguments: [0, -1])
func `with no calendar the list has no meetings and no time off, and every other row stays`(days: Int) throws {
    let counted = try SampleDay().shown(days).list
    let none = try SampleDay(calendar: false).shown(days).list

    func fromCalendar(_ row: DayList.Row) -> Bool {
        switch row.kind {
        case let .item(item): if case .meeting = item.kind {
                true
            } else {
                false
            }
        case .offHours: true
        default: false
        }
    }

    #expect(counted.rows.contains(where: fromCalendar))
    #expect(!none.rows.contains(where: fromCalendar))
    let rest = counted.rows.filter { !fromCalendar($0) }.map { ListSpan($0.kind, $0.start, $0.end).line }
    #expect(rowLines(of: none) == rest)
}

@Test func `with no calendar a later day with nothing planned is one free row, and says nothing is planned`() throws {
    let list = try SampleDay(calendar: false).shown(1).list

    #expect(rowLines(of: list) == ["0:00–0:00 free"])
    #expect(list.empty == .nothingPlanned)
}

@Test func `the desk's Monday lists each kind of row in time order, the same as its timeline`() throws {
    let (desk, events) = try busyMonday()
    let day = try DeskDay(desk, events)
    let planning = try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: monday(12))

    let list = DayList(day.timeline, planning: planning)

    #expect(rowLines(of: list) == [
        "9:00–9:30 entry Acme work",
        "10:00–11:00 meeting Acme weekly not tracked",
        "12:00–13:00 free",
        "13:00–13:30 break Lunch",
        "13:30–15:00 free",
        "15:00–16:00 planned Acme",
        "16:00–0:00 free",
        "16:30–17:00 off Globex",
    ])
    #expect(rowLines(of: list) == timelineLines(day.timeline, planning: planning))
}

@Test func `a meeting and the entry it became start and end together, and the meeting comes first`() throws {
    let (desk, events) = try busyMonday()
    let meeting = try #require(desk.day(events).meetings.first)
    try desk.engine.take(meeting, in: desk.acme.id, at: monday(12))
    let day = try DeskDay(desk, events)
    let planning = try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: monday(12))

    let list = DayList(day.timeline, planning: planning)

    #expect(rowLines(of: list).prefix(3) == [
        "9:00–9:30 entry Acme work", "10:00–11:00 meeting Acme weekly", "10:00–11:00 entry Acme meeting",
    ])
    #expect(rowLines(of: list) == timelineLines(day.timeline, planning: planning))
}

@Test func `a planned block across midnight shows its part of each day`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(23, 30), 60)

    #expect(try rowLines(of: plannedList(desk, at: monday(22))) == ["22:00–23:30 free", "23:30–0:00 planned Acme"])
    #expect(try rowLines(of: plannedList(desk, on: tuesday(12), at: monday(22))) == [
        "0:00–0:30 planned Acme", "0:30–0:00 free",
    ])
}

@Test func `rows that start together keep the timeline's order, items and time off before the plan`() throws {
    // The sample's history plan: on Thursday 8 January 2026, Globex planned 13:30 for 90 minutes and ran 13:30–15:30.
    let history = try SampleDay(now: local(1, 15, 9, 41, second: 30), timeOff: nil, plan: .history, calendar: false)
    let past = try history.shown(-7)
    // A block left at a meeting's start, as a meeting moved later leaves one.
    let desk = try Desk()
    try desk.stored(desk.acme, monday(10), 30)
    let events = [calendarEvent("Acme weekly", monday(10), monday(11))]
    let day = try DeskDay(desk, events, at: monday(8))
    let planning = try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: monday(8))
    let list = DayList(day.timeline, planning: planning)

    #expect(rowLines(of: past.list) == past.timeline)
    #expect(rowLines(of: past.list)[3 ... 4] == ["13:30–15:30 entry Globex work", "13:30–15:00 planned Globex"])
    #expect(rowLines(of: list) == timelineLines(day.timeline, planning: planning))
    #expect(rowLines(of: list)[1 ... 2] == ["10:00–11:00 meeting Acme weekly", "10:00–10:30 planned Acme"])
}

@Test func `after an insert splits a block the list holds the timeline's rows, after its undo the old ones`() throws {
    // The list's form adds through `insert`: Globex 11:45 for 30 minutes inside Acme's block from 11 to 13.
    let desk = try Desk()
    let events = [calendarEvent("Acme weekly", monday(10), monday(11))]
    try desk.planner.add(desk.acme, at: monday(11), minutes: 120, on: desk.day(events), now: monday(8))
    let before = try rowLines(of: plannedList(desk, events, at: monday(8)))
    let draft = PlanDraft(
        isBreak: false, start: monday(11, 45), minutes: 30, workspace: desk.globex, project: nil, issue: nil,
        rhythm: .workspaceDefault, name: "",
    )
    let insertion = try desk.planner.insert(draft, on: desk.day(events), now: monday(8))
    let day = try DeskDay(desk, events, at: monday(8))
    let planning = try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: monday(8))
    let list = DayList(day.timeline, planning: planning)

    #expect(rowLines(of: list) == timelineLines(day.timeline, planning: planning))
    #expect(rowLines(of: list).filter { $0.contains("planned") } == [
        "11:00–11:45 planned Acme", "11:45–12:15 planned Globex", "12:15–13:00 planned Acme",
    ])
    // The row the list chooses after Add is the new item's.
    let chosen = try #require(list.rows.firstIndex { $0.id == DayList.rowID(of: insertion.item) })
    #expect(rowLines(of: list)[chosen] == "11:45–12:15 planned Globex")

    try desk.planner.undo(insertion, now: monday(8))
    #expect(try rowLines(of: plannedList(desk, events, at: monday(8))) == before)
}
