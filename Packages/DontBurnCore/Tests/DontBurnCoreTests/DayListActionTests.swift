@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #175: what Return, Space, a click, Delete and VoiceOver's actions do
// with a row of Today's list, which row is chosen after, when it offers "Add
// as meeting", and when a day says it is empty. On the desk's Monday at
// 12:00 of ``busyMonday()`` unless a test says otherwise.

// MARK: - What the keys, a click and VoiceOver do

@Test func `return, Space and a click edit an entry, and Delete asks to delete it`() throws {
    let (desk, events) = try busyMonday()

    #expect(try intentLines(plannedList(desk, events), on: "9:00–9:30 entry Acme work") == [
        "edit Acme 9:00", "none", "delete Acme 9:00",
    ])
}

@Test func `a running entry with no block opens its Edit, and Delete does nothing, as only its note changes`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.globex, monday(11), nil)

    #expect(try intentLines(plannedList(desk), on: "11:00–12:00 entry Globex work") == [
        "edit Globex 11:00", "none", "none",
    ])
}

@Test func `return opens a planned block's or break's form, and Delete removes it at once`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events)

    #expect(try intentLines(list, on: "15:00–16:00 planned Acme") == ["open block Acme", "none", "remove block Acme"])
    #expect(try intentLines(list, on: "13:00–13:30 break Lunch") == ["open break Lunch", "none", "remove break Lunch"])
}

@Test func `return on free time opens a block from its first quarter hour, and VoiceOver adds a break there`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events, at: monday(12, 5))

    // Free from now, 12:05, so its new items start at the next quarter hour, with no length drawn.
    #expect(try intentLines(list, on: "12:05–13:00 free") == [
        "add block 12:15–13:00", "add break 12:15–13:00", "none",
    ])
    #expect(try intentLines(list, on: "13:30–15:00 free") == [
        "add block 13:30–15:00", "add break 13:30–15:00", "none",
    ])
}

@Test func `meetings, time off and the running block are read only, and an unknown row does nothing`() throws {
    let (desk, events) = try busyMonday()
    try desk.engine.start(desk.globex, minutes: 30, at: monday(11, 50))
    let list = try plannedList(desk, events)

    for line in [
        "10:00–11:00 meeting Acme weekly not tracked", "16:30–17:00 off Globex", "11:50–12:20 running Globex",
    ] {
        #expect(try intentLines(list, on: line) == ["none", "none", "none"], "\(line)")
    }
    #expect(list.action(.open, on: nil) == nil)
    #expect(list.action(.remove, on: "planned \(UUID())") == nil)
}

@Test func `a past day's plan is read only, missed or not, and its entries can still be edited`() throws {
    let desk = try Desk()
    let late = try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(15), 45)
    try desk.engine.start(planned: late, at: monday(11, 15))
    _ = try desk.engine.settle(at: monday(12, 30))

    let list = try pastList(desk)

    #expect(rowLines(of: list) == [
        "11:00–12:00 planned Acme",
        "11:15–12:15 entry Acme work",
        "15:00–15:45 planned Globex missed",
    ])
    #expect(!list.canPlan)
    #expect(try intentLines(list, on: "11:00–12:00 planned Acme") == ["none", "none", "none"])
    #expect(try intentLines(list, on: "15:00–15:45 planned Globex missed") == ["none", "none", "none"])
    #expect(try intentLines(list, on: "11:15–12:15 entry Acme work") == [
        "edit Acme 11:15", "none", "delete Acme 11:15",
    ])
}

// MARK: - Add as meeting

@Test func `add as meeting is offered on a meeting not tracked today, never on a past day or another row`() throws {
    let (desk, events) = try busyMonday()
    let today = try plannedList(desk, events)
    let past = try pastList(desk, events, at: monday(12))
    let meeting = try listRow(today, "10:00–11:00 meeting Acme weekly not tracked")

    #expect(today.meetingToAdd(on: meeting)?.title == "Acme weekly")
    #expect(try past.meetingToAdd(on: listRow(past, "10:00–11:00 meeting Acme weekly not tracked")) == nil)
    let others = ["9:00–9:30 entry Acme work", "15:00–16:00 planned Acme", "16:30–17:00 off Globex", "12:00–13:00 free"]
    for line in others {
        #expect(try today.meetingToAdd(on: listRow(today, line)) == nil, "\(line)")
    }
}

@Test func `a meeting already taken as an entry is offered no more`() throws {
    let (desk, events) = try busyMonday()
    let meeting = try #require(desk.day(events).meetings.first)
    try desk.engine.take(meeting, in: desk.acme.id, at: monday(12))
    let list = try plannedList(desk, events)

    #expect(try list.meetingToAdd(on: listRow(list, "10:00–11:00 meeting Acme weekly")) == nil)
}

// MARK: - The chosen row

@Test func `after a removal nothing is chosen, and after any other action the same row stays chosen`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events)
    let block = try listRow(list, "15:00–16:00 planned Acme").id
    let entry = try listRow(list, "9:00–9:30 entry Acme work").id
    let free = try listRow(list, "13:30–15:00 free").id

    let presses = [(DayList.Intent.remove, block), (.open, block), (.open, entry), (.remove, entry), (.open, free)]
    for (intent, id) in presses {
        let action = try #require(list.action(intent, on: id))
        let removes = if case .remove = action {
            true
        } else {
            false
        }
        #expect(DayList.chosen(after: action, on: id) == (removes ? nil : id))
    }
}

@Test func `a planned item's row id is the id its row has, so the form can choose what it added`() throws {
    let (desk, events) = try busyMonday()
    let list = try plannedList(desk, events)
    let block = try #require(blocks(desk.context).first)
    let plannedBreak = try #require(desk.storedBreaks().first)

    #expect(try DayList.rowID(of: .block(block)) == listRow(list, "15:00–16:00 planned Acme").id)
    #expect(try DayList.rowID(of: .plannedBreak(plannedBreak)) == listRow(list, "13:00–13:30 break Lunch").id)
    #expect(DayList.rowID(of: .block(block)) != DayList.rowID(of: .plannedBreak(plannedBreak)))
}

// MARK: - Empty days

@Test func `an empty later day and an empty today say nothing is planned, an empty past day nothing tracked`() throws {
    let desk = try Desk()
    let today = try plannedList(desk, at: monday(12, 10))
    let later = try plannedList(desk, on: tuesday(12), at: monday(12))
    let past = try pastList(desk)

    #expect(rowLines(of: today) == ["12:10–0:00 free"])
    #expect(today.empty == .nothingPlanned)
    #expect(rowLines(of: later) == ["0:00–0:00 free"])
    #expect(later.empty == .nothingPlanned)
    #expect(rowLines(of: past).isEmpty)
    #expect(past.empty == .nothingTracked)
}

@Test func `a day with a meeting, time off, a planned break or an entry is not empty`() throws {
    let desk = try Desk()
    let meeting = [calendarEvent("Acme weekly", monday(10), monday(11))]
    let away = [outOfOffice(monday(13), monday(14), in: globexProjects)]

    #expect(try plannedList(desk, meeting, at: monday(8)).empty == nil)
    #expect(try pastList(desk, meeting).empty == nil)
    let offOnly = try plannedList(desk, away, at: monday(8))
    #expect(rowLines(of: offOnly).filter { !$0.hasSuffix(" free") } == ["13:00–14:00 off Globex"])
    #expect(offOnly.empty == nil)
    #expect(try pastList(desk, away).empty == nil)
    try desk.storedBreak(monday(13), 30)
    #expect(try plannedList(desk, at: monday(8)).empty == nil)
    try insert(desk.context, desk.acme, monday(9), monday(9, 30))
    #expect(try pastList(desk).empty == nil)
}

// MARK: - L on a row, card #179

@Test func `l asks to log only an entry's row, and nothing on another row or with no row chosen`() throws {
    let (desk, events) = try busyMonday()
    try desk.engine.start(desk.globex, minutes: 30, at: monday(11, 50))
    let list = try plannedList(desk, events)

    let entry = try list.entryToLog(on: listRow(list, "9:00–9:30 entry Acme work").id)
    #expect(entry?.start == monday(9))
    for line in rowLines(of: list) where line != "9:00–9:30 entry Acme work" {
        #expect(try list.entryToLog(on: listRow(list, line).id) == nil, "\(line)")
    }
    #expect(list.entryToLog(on: nil) == nil)
    #expect(list.entryToLog(on: "no such row") == nil)

    let past = try pastList(desk, events)
    #expect(try past.entryToLog(on: listRow(past, "9:00–9:30 entry Acme work").id)?.start == monday(9))
    #expect(try past.entryToLog(on: listRow(past, "15:00–16:00 planned Acme missed").id) == nil)
}
