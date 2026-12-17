@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #210: the time on a task, as its row shows it, and its intervals, as
// its detail lists them, with the detail's keys and chosen interval.

/// The time on `task` in `desk` at `now` with `calendar`.
private func time(
    of task: OwnTask, in desk: TaskDesk, now: Date = at(120), calendar: Calendar = prague,
) throws -> OwnTaskTime {
    try OwnTaskTime.of(task, in: desk.context, now: now, calendar: calendar)
}

private let minute: TimeInterval = 60

// MARK: - The time on a task

@Test(arguments: [(prague, 60.0), (sundayFirst, 90.0)])
func `this week starts on the calendar's first weekday, and the total counts every week`(
    calendar: Calendar, weekMinutes: Double,
) throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, local(1, 11, 10), local(1, 11, 10, 30))
    try desk.entry(on: footer, local(1, 12, 10), local(1, 12, 11))
    try desk.entry(on: footer, local(1, 2, 10), local(1, 2, 12))

    let shown = try time(of: footer, in: desk, calendar: calendar)

    #expect(shown.thisWeek == weekMinutes * minute)
    #expect(shown.total == 210 * minute)
    #expect(shown.lastWorked == local(1, 12, 11))
}

@Test func `an entry that starts before the week counts toward this week from the week's start`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, local(1, 11, 23, 30), local(1, 12, 0, 30))

    let shown = try time(of: footer, in: desk)

    #expect(shown.thisWeek == 30 * minute)
    #expect(shown.total == 60 * minute)
}

@Test func `a running entry counts up to the moment the time is read, in whole minutes`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, at(0), nil)
    let now = at(30).addingTimeInterval(50)

    let shown = try time(of: footer, in: desk, now: now)

    #expect(shown.thisWeek == 30 * minute)
    #expect(shown.total == 30 * minute)
    #expect(shown.lastWorked == now)
}

@Test func `a break that does not count adds no hours but is still the last time worked`() throws {
    let desk = try TaskDesk()
    desk.issues.desk.acme.breaksCount = false
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.entry(on: footer, at(-60), at(0))
    try desk.entry(on: footer, at(0), at(10), kind: .break)

    let shown = try time(of: footer, in: desk)

    #expect(shown.total == 60 * minute)
    #expect(shown.thisWeek == 60 * minute)
    #expect(shown.lastWorked == at(10))
}

@Test func `a task with no time has none this week, none in all and was never worked on`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)

    let shown = try time(of: footer, in: desk)

    #expect(shown == OwnTaskTime([], now: at(120), calendar: prague))
    #expect(shown.thisWeek == 0 && shown.total == 0 && shown.lastWorked == nil)
}

@Test func `another task's time, and a typed key that equals the task's identifier, are not the task's`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.issues.mobileApp)
    let header = try desk.task("Fix the header", in: desk.issues.mobileApp)
    try desk.entry(on: footer, at(-30), at(0))
    try desk.entry(on: header, at(-90), at(-30))
    let typed = try insert(desk.context, desk.issues.desk.acme, at(-150), at(-90), project: desk.issues.mobileApp)
    try typed.link(fitting: DontBurnCore.Issue(trackerKind: nil, key: footer.id.uuidString, title: "Typed"))
    try desk.context.save()

    let row = try #require(try desk.list().rows.first { $0.task === footer })

    #expect(typed.issueLink?.trackerKind == nil)
    #expect(row.time.total == 30 * minute)
    #expect(try time(of: footer, in: desk).total == 30 * minute)
}

// MARK: - The intervals of a task

@Test func `a task's intervals are every entry linked to it, by timer or by hand, newest first`() throws {
    let desk = try TaskDesk()
    desk.issues.desk.acme.breaksCount = false
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let other = try desk.task("Fix the header", in: desk.webShop)
    let byHand = try desk.entry(on: footer, at(-120), at(-90), source: .manual)
    let byTimer = try desk.entry(on: footer, at(-60), at(-30))
    let rest = try desk.entry(on: footer, at(-30), at(-20), kind: .break)
    let running = try desk.entry(on: footer, at(-10), nil)
    try desk.entry(on: other, at(-90), at(-60))

    let intervals = try desk.intervals(of: footer, now: at(5))

    #expect(intervals.items.map(\.entry) == [running, rest, byTimer, byHand])
    #expect(intervals.items.map(\.isRunning) == [true, false, false, false])
    #expect(intervals.items.first?.end == at(5))
    #expect(intervals.items.map(\.counts) == [true, false, true, true])
    #expect(intervals.time.total == 75 * minute)
    #expect(intervals.task === footer)
}

@Test func `the detail takes intervals only while the task's project tracks time and uses own tasks`() throws {
    let desk = try TaskDesk()
    desk.issues.reading.usesOwnTasks = true
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let notes = try desk.task("Read the notes", in: desk.issues.reading)

    #expect(try desk.intervals(of: footer).takesIntervals)
    #expect(try !desk.intervals(of: notes).takesIntervals)
    #expect(try desk.intervals(of: notes).action(.add, on: nil) == nil)

    desk.webShop.usesOwnTasks = false
    #expect(try !desk.intervals(of: footer).takesIntervals)
}

@Test func `in the detail, Return edits the chosen interval, Delete asks to delete it, and New interval adds one`(
) throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let entry = try desk.entry(on: footer, at(-60), at(-30))
    let intervals = try desk.intervals(of: footer)

    guard case let .edit(edited) = intervals.action(.open, on: entry.persistentModelID),
          case let .delete(deleted) = intervals.action(.remove, on: entry.persistentModelID),
          case .add = intervals.action(.add, on: nil)
    else {
        Issue.record("a key of the detail did nothing")
        return
    }
    #expect(edited === entry)
    #expect(deleted === entry)
    #expect(intervals.action(.open, on: nil) == nil)
    #expect(intervals.action(.remove, on: nil) == nil)
}

@Test func `an interval of the running block can be opened but not deleted`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    try desk.issues.engine.start(
        desk.issues.desk.acme, minutes: 60, project: desk.webShop, issue: footer.issue, at: at(0),
    )

    let intervals = try desk.intervals(of: footer, now: at(30))
    let running = try #require(intervals.items.first)

    #expect(running.isRunning)
    #expect(intervals.action(.remove, on: running.id) == nil)
    guard case .edit = intervals.action(.open, on: running.id) else {
        Issue.record("Return did not open the running interval")
        return
    }
}

@Test func `after an interval is deleted the next is chosen, else the one before, and an added one is chosen`() throws {
    let desk = try TaskDesk()
    let footer = try desk.task("Fix the footer", in: desk.webShop)
    let oldest = try desk.entry(on: footer, at(-90), at(-60))
    let middle = try desk.entry(on: footer, at(-60), at(-30))
    let newest = try desk.entry(on: footer, at(-30), at(0))
    let intervals = try desk.intervals(of: footer)

    #expect(intervals.chosen(afterRemoving: newest.persistentModelID) == middle.persistentModelID)
    #expect(intervals.chosen(afterRemoving: middle.persistentModelID) == oldest.persistentModelID)
    #expect(intervals.chosen(afterRemoving: oldest.persistentModelID) == middle.persistentModelID)
    #expect(intervals.chosen(afterRemoving: nil) == nil)
    #expect(OwnTaskIntervals.chosen(afterAdding: newest) == newest.persistentModelID)
}
