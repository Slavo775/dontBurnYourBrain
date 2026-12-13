@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #197: the day's list inserts into a planned block as the timeline
// does. Which rows offer "Insert here…", the key I and VoiceOver's
// "Insert…", the new item each opens, and the row chosen after Add and
// after its undo, done or refused. On the desk's Monday of ``busyMonday()``
// at noon and on the Dev build's sample set with the lunch plan at
// ``listMoment``, as in ``DayListTests``, unless a test says otherwise.

/// The lines of the rows of `list` that offer Insert at `now`.
private func insertLines(_ list: DayList, now: Date) -> [String] {
    list.rows.filter { list.blockTakingInsert(on: $0, now: now) != nil }
        .map { ListSpan($0.kind, $0.start, $0.end).line }
}

/// Expects every row of `list` to offer Insert at `now` exactly where the
/// timeline's rule, ``PlanChoice/takesInsert(_:now:)``, takes one into its
/// planned item, each with its own block, and to open what the timeline
/// opens on that block.
@MainActor
private func expectTimelineRule(_ list: DayList, now: Date, sourceLocation: SourceLocation = #_sourceLocation) {
    for row in list.rows {
        let line = ListSpan(row.kind, row.start, row.end).line
        let takes = if case let .planned(item) = row.kind {
            PlanChoice.takesInsert(item, now: now)
        } else {
            false
        }
        let block = list.blockTakingInsert(on: row, now: now)
        #expect((block != nil) == takes, "\(line)", sourceLocation: sourceLocation)
        if let block {
            #expect(DayList.rowID(of: .block(block)) == row.id, "\(line)", sourceLocation: sourceLocation)
            #expect(list.insert(on: row.id, now: now) == PlanChoice().insert(into: block, now: now), "\(line)",
                    sourceLocation: sourceLocation)
        } else {
            #expect(list.insert(on: row.id, now: now) == nil, "\(line)", sourceLocation: sourceLocation)
        }
    }
}

/// The desk's Monday of ``busyMonday()``, with Personal's block from 11:00
/// to 11:30, missed at noon, and Globex running from 11:50 to 12:20.
private func busierMonday() throws -> (desk: Desk, events: [CalendarEvent]) {
    let (desk, events) = try busyMonday()
    try desk.stored(desk.personal, monday(11), 30)
    try desk.engine.start(desk.globex, minutes: 30, at: monday(11, 50))
    return (desk, events)
}

/// The plan of the desk's Monday at `now`, with `events`, as the list's form reads it.
private func planningDay(_ desk: Desk, _ events: [CalendarEvent], at now: Date) throws -> PlanningDay {
    let day = try DeskDay(desk, events, at: now)
    return try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: now)
}

/// The desk's Monday at `now` as Today shows it: its list's rows and its
/// timeline's, in the order each lays them out.
private func shownMonday(
    _ desk: Desk, _ events: [CalendarEvent], at now: Date,
) throws -> (list: DayList, timeline: [String]) {
    let day = try DeskDay(desk, events, at: now)
    let planning = try PlanningDay(day.meetings, workingHours: nineToFive, in: desk.context, now: now)
    return (DayList(day.timeline, planning: planning), timelineLines(day.timeline, planning: planning))
}

private extension SampleDay {
    /// Today's plan, as the list's form reads it.
    func planningToday() throws -> PlanningDay {
        try PlanningDay(meetings(on: now), workingHours: .standard, in: context, now: now)
    }
}

// MARK: - Which rows offer Insert

@MainActor
@Test func `only a planned block not yet missed offers Insert, by the timeline's rule, on every kind of row`() throws {
    let (desk, events) = try busierMonday()
    let list = try plannedList(desk, events)

    // Every kind of row is there: an entry, a meeting, a missed block, the running block, a planned break,
    // free time, a planned block and time off.
    let kinds = Set(rowLines(of: list).map { String($0.split(separator: " ")[1]) })
    #expect(kinds == ["entry", "meeting", "planned", "running", "free", "break", "off"])
    #expect(rowLines(of: list).contains("11:00–11:30 planned Personal"))
    #expect(insertLines(list, now: monday(12)) == ["15:00–16:00 planned Acme"])
    expectTimelineRule(list, now: monday(12))
}

@MainActor
@Test func `a due block offers Insert to its last minute, and a missed one none from its end`() throws {
    let (desk, events) = try busyMonday()

    for now in [monday(15), monday(15, 20), monday(15, 59)] {
        let list = try plannedList(desk, events, at: now)
        #expect(insertLines(list, now: now).contains("15:00–16:00 planned Acme"), "\(listClock(now))")
        expectTimelineRule(list, now: now)
    }
    let missed = try plannedList(desk, events, at: monday(16))
    #expect(try missed.blockTakingInsert(on: listRow(missed, "15:00–16:00 planned Acme"), now: monday(16)) == nil)
    #expect(insertLines(missed, now: monday(16)).isEmpty)
    expectTimelineRule(missed, now: monday(16))
}

@MainActor
@Test func `the sample's today offers Insert on its two planned blocks, and on no other row`() throws {
    let day = try SampleDay()
    let list = try day.shown(0).list

    #expect(insertLines(list, now: day.now) == ["16:00–17:00 planned Globex", "17:30–18:15 planned Personal"])
    #expect(try list.blockTakingInsert(on: listRow(list, "12:00:30–13:00:30 break Lunch"), now: day.now) == nil)
    #expect(try list.blockTakingInsert(on: listRow(list, "11:34:30–13:34:30 running Acme"), now: day.now) == nil)
    expectTimelineRule(list, now: day.now)
    // With no calendar the same blocks offer it, and nothing else changes.
    let none = try SampleDay(calendar: false).shown(0).list
    #expect(insertLines(none, now: day.now) == insertLines(list, now: day.now))
    expectTimelineRule(none, now: day.now)
}

@MainActor
@Test func `a later day's planned block offers Insert from its start`() throws {
    let desk = try Desk()
    let block = try desk.stored(desk.globex, tuesday(10), 60)
    let list = try plannedList(desk, on: tuesday(12), at: monday(12))

    #expect(insertLines(list, now: monday(12)) == ["10:00–11:00 planned Globex"])
    let id = try listRow(list, "10:00–11:00 planned Globex").id
    #expect(list.insert(on: id, now: monday(12))
        == NewPlanItem(start: tuesday(10), minutes: nil, end: tuesday(11), blockWorkspaceID: desk.globex.id))
    #expect(list.insert(on: id, now: monday(12)) == PlanChoice().insert(into: block, now: monday(12)))
    expectTimelineRule(list, now: monday(12))
}

@Test func `a past day's planned rows offer no Insert, missed or not, whatever the time`() throws {
    let desk = try Desk()
    let late = try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(15), 45)
    try desk.engine.start(planned: late, at: monday(11, 15))
    _ = try desk.engine.settle(at: monday(12, 30))

    let list = try pastList(desk)

    #expect(rowLines(of: list).filter { $0.contains("planned") } == [
        "11:00–12:00 planned Acme", "15:00–15:45 planned Globex missed",
    ])
    // A clock before the blocks' end changes nothing: a past day's plan is read only.
    for now in [tuesday(9), monday(8)] {
        #expect(insertLines(list, now: now).isEmpty)
        for row in list.rows {
            #expect(list.insert(on: row.id, now: now) == nil)
        }
    }
}

@Test(arguments: [DayReadPart.plan, .timeline])
func `a day of entries alone offers no Insert on any row`(failing: DayReadPart) throws {
    let day = try SampleDay()
    let list = try #require(day.read(0, failing: failing).list)

    #expect(!list.rows.isEmpty)
    #expect(insertLines(list, now: day.now).isEmpty)
    for row in list.rows {
        #expect(list.insert(on: row.id, now: day.now) == nil)
    }
}

// MARK: - The item an insert opens

@MainActor
@Test func `the list opens the timeline's item: at the block's start, for a due one at the next quarter hour`() throws {
    let (desk, events) = try busyMonday()
    let block = try #require(blocks(desk.context).first { $0.plannedStart == monday(15) })
    let expected: [(Date, Date)] = [
        (monday(12), monday(15)),
        (monday(15, 20), monday(15, 30)),
        // In its last quarter hour, at the next minute.
        (monday(15, 50).addingTimeInterval(30), monday(15, 51)),
    ]

    for (now, start) in expected {
        let list = try plannedList(desk, events, at: now)
        let item = try #require(list.insert(on: listRow(list, "15:00–16:00 planned Acme").id, now: now))
        #expect(item == NewPlanItem(start: start, minutes: nil, end: monday(16), blockWorkspaceID: desk.acme.id))
        #expect(!item.isBreak)
        #expect(item == NewPlanItem(inserting: block, now: now))
        #expect(item == PlanChoice().insert(into: block, now: now))
        // The same draft as the timeline's, on another workspace than Acme's.
        let planning = try planningDay(desk, events, at: now)
        #expect(planning.draft(for: item).workspace?.id != desk.acme.id)
    }
}

@MainActor
@Test func `with no minute left in a due block the list opens nothing, as the timeline`() throws {
    let (desk, events) = try busyMonday()
    let block = try #require(blocks(desk.context).first { $0.plannedStart == monday(15) })
    let now = monday(15, 59).addingTimeInterval(30)
    let list = try plannedList(desk, events, at: now)

    #expect(try list.insert(on: listRow(list, "15:00–16:00 planned Acme").id, now: now) == nil)
    #expect(NewPlanItem(inserting: block, now: now) == nil)
    #expect(PlanChoice().insert(into: block, now: now) == nil)
}

@Test func `the list opens nothing with no row chosen, for an unknown row, or on a row that takes no insert`() throws {
    let (desk, events) = try busierMonday()
    let list = try plannedList(desk, events)

    #expect(list.insert(on: nil, now: monday(12)) == nil)
    #expect(list.insert(on: "planned \(UUID())", now: monday(12)) == nil)
    let others = [
        "9:00–9:30 entry Acme work", "10:00–11:00 meeting Acme weekly not tracked", "11:00–11:30 planned Personal",
        "11:50–12:20 running Globex", "13:00–13:30 break Lunch", "13:30–15:00 free", "16:30–17:00 off Globex",
    ]
    for line in others {
        #expect(try list.insert(on: listRow(list, line).id, now: monday(12)) == nil, "\(line)")
    }
}

@MainActor
@Test func `an insert's item is the timeline's at any moment, and only the timeline's chooses the block`() throws {
    let (desk, _) = try busyMonday()
    let block = try #require(blocks(desk.context).first { $0.plannedStart == monday(15) })
    let choice = PlanChoice()
    let moments: [Date?] = [nil, monday(14, 50), monday(15, 7), monday(15, 52), monday(16)]

    for now in [monday(12), monday(15, 20)] {
        for moment in moments {
            let item = NewPlanItem(inserting: block, at: moment, now: now)
            #expect(item == choice.insert(into: block, at: moment, now: now))
        }
    }
    #expect(choice.item == .block(block.id))
    let untouched = PlanChoice()
    _ = NewPlanItem(inserting: block, now: monday(12))
    #expect(untouched.item == nil)
}

// MARK: - The chosen row after Add and after its undo

@Test func `while the form of an insert is open the planned row stays chosen`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events)
    let id = try listRow(list, "15:00–16:00 planned Acme").id
    let item = try #require(list.insert(on: id, now: monday(12)))

    #expect(DayList.chosen(after: .add(item), on: id) == id)
    #expect(actionLine(.add(item)) == "add block 15:00–16:00")
}

@Test func `on the sample's day the list's insert splits the block as the timeline does, and undo mends it`() throws {
    let day = try SampleDay()
    let before = try day.shown(0)
    let id = try listRow(before.list, "16:00–17:00 planned Globex").id
    let item = try #require(before.list.insert(on: id, now: day.now))
    let planning = try day.planningToday()
    var draft = planning.draft(for: item)
    let workspace = try #require(draft.workspace?.name)
    draft.start = local(1, 15, 16, 15)
    draft.minutes = 30

    let insertion = try DayPlanner(context: day.context).insert(draft, on: planning.plan.day, now: day.now)
    let after = try day.shown(0)

    #expect(rowLines(of: after.list) == after.timeline)
    #expect(rowLines(of: after.list).filter { $0.contains(" planned ") } == [
        "16:00–16:15 planned Globex", "16:15–16:45 planned \(workspace)", "16:45–17:00 planned Globex",
        "17:30–18:15 planned Personal",
    ])
    let chosen = DayList.chosen(afterAdding: insertion)
    #expect(try listRow(after.list, "16:15–16:45 planned \(workspace)").id == chosen)
    // Each split part takes an insert of its own.
    #expect(insertLines(after.list, now: day.now).count == 4)

    let undo = Result { try DayPlanner(context: day.context).undo(insertion, now: day.now) }
    #expect(DayList.chosen(afterUndo: undo, from: chosen) == nil)
    #expect(try rowLines(of: day.shown(0).list) == rowLines(of: before.list))
}

@Test func `a break inserted from the list is chosen by its own row, and its undo chooses nothing`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events)
    let id = try listRow(list, "15:00–16:00 planned Acme").id
    let planning = try planningDay(desk, events, at: monday(12))
    var draft = try planning.draft(for: #require(list.insert(on: id, now: monday(12))))
    draft.isBreak = true
    draft.workspace = nil
    draft.name = "Walk"
    draft.start = monday(15, 15)
    draft.minutes = 15

    let insertion = try desk.planner.insert(draft, on: planning.plan.day, now: monday(12))
    let after = try shownMonday(desk, events, at: monday(12))

    #expect(rowLines(of: after.list) == after.timeline)
    let chosen = DayList.chosen(afterAdding: insertion)
    #expect(try listRow(after.list, "15:15–15:30 break Walk").id == chosen)
    #expect(try listRow(after.list, "15:00–15:15 planned Acme").id != chosen)
    #expect(try listRow(after.list, "15:30–16:00 planned Acme").id != chosen)

    let undo = Result { try desk.planner.undo(insertion, now: monday(12)) }
    #expect(DayList.chosen(afterUndo: undo, from: chosen) == nil)
    #expect(try rowLines(of: plannedList(desk, events)) == rowLines(of: list))
}

@Test func `a refused undo keeps the chosen row, and the plan as it was changed`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events)
    let planning = try planningDay(desk, events, at: monday(12))
    let id = try listRow(list, "15:00–16:00 planned Acme").id
    var draft = try planning.draft(for: #require(list.insert(on: id, now: monday(12))))
    draft.start = monday(15, 15)
    draft.minutes = 30
    let insertion = try desk.planner.insert(draft, on: planning.plan.day, now: monday(12))
    let chosen = DayList.chosen(afterAdding: insertion)
    let added = try #require(blocks(desk.context).first { $0.plannedStart == monday(15, 15) })
    try desk.planner.changeLength(of: added, to: 15, on: planning.plan.day, now: monday(12))
    let changed = try rowLines(of: plannedList(desk, events))

    let undo = Result { try desk.planner.undo(insertion, now: monday(12)) }

    #expect(throws: DayPlanError.insertChanged) { try undo.get() }
    #expect(DayList.chosen(afterUndo: undo, from: chosen) == chosen)
    #expect(DayList.chosen(afterUndo: undo, from: nil) == nil)
    let after = try plannedList(desk, events)
    #expect(rowLines(of: after) == changed)
    #expect(after.rows.contains { $0.id == chosen })
}
