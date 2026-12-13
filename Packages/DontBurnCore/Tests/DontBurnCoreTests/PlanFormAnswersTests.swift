@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #153, the owner's second answers: which hours a block's note names,
// the length a new break opens with, planning in a workspace's time off, and
// a break once taken. Read in Prague on Monday 7 December 2026 on the sample
// workspaces of ``Desk`` (Acme 60 minutes, Globex 45, Personal 25), with the
// day's hours at 9:00 to 17:00 for a workspace without its own.

/// A whole hour from `start`.
private func hour(_ start: Date) -> DateInterval {
    DateInterval(start: start, duration: 3600)
}

/// A click on free time from `start` to the end of Monday, as a block or a break.
private func click(_ start: Date, isBreak: Bool = false) -> NewPlanItem {
    NewPlanItem(start: start, minutes: nil, end: tuesday(0), isBreak: isBreak)
}

// MARK: - The note names the hours that apply

@Test func `the note names a workspace's own hours, or the day's for one without, and never a break`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    let day = try desk.planningDay([], at: monday(6))

    // "Outside Acme's hours (7:00 to 9:00)".
    #expect(day.outsideHours(hour(monday(10)), of: desk.acme) == .ownHours(name: "Acme", stretch(monday(7), monday(9))))
    // "Outside your working hours (9:00 to 17:00)".
    #expect(day.outsideHours(hour(monday(19)), of: desk.personal) == .dayHours(stretch(monday(9), monday(17))))
    #expect(day.outsideHours(hour(monday(10)), of: desk.globex) == nil)
    #expect(day.outsideHours(of: day.draft(for: click(monday(19), isBreak: true))) == nil)
    // The same hour as a block opens on Acme, first when no hours hold 19:00, and gets Acme's note.
    let evening = day.draft(for: click(monday(19)))
    #expect(evening.workspace?.name == "Acme")
    #expect(day.outsideHours(of: evening) == .ownHours(name: "Acme", stretch(monday(7), monday(9))))
    #expect([day.hours(for: desk.acme), day.hours(for: desk.personal), day.hours(for: nil)]
        == [clockHours(7, 9), nineToFive, nineToFive])
}

@Test func `the day's own note follows the hours of Settings, and a block across a workspace's end gets it`() throws {
    let desk = try Desk()
    let early = clockHours(8, 16)
    let day = try desk.planningDay([], hours: early, at: monday(6))

    #expect(day.outsideHours(stretch(monday(15, 30), monday(16, 30)), of: desk.globex)
        == .dayHours(stretch(monday(8), monday(16))))
    #expect(day.outsideHours(stretch(monday(15), monday(16)), of: desk.globex) == nil)
}

@Test func `the summary counts against every workspace's hours together, and the rest is outside hours`() throws {
    let desk = try Desk()
    try desk.giveSampleHours()
    let plain = desk.day()
    try desk.add(desk.acme, monday(10), 60, on: plain, now: monday(6))
    try desk.add(desk.acme, monday(19), 60, on: plain, now: monday(6))
    try desk.add(desk.personal, monday(20), 25, on: plain, now: monday(6))

    let summary = try desk.planningDay([], at: monday(6)).summary()

    // Acme 7:00–9:00, Globex and Personal 9:00–17:00: one working day from 7:00 to 17:00.
    #expect(summary.target == mins(600))
    // Acme 10:00–11:00 lies outside Acme's own hours, yet inside the working day, so it counts.
    #expect(summary.planned == mins(60))
    #expect(summary.workspaces.map(\.workspace.name) == ["Acme"])
    #expect(summary.workspaces.map(\.planned) == [mins(60)])
    // Acme 19:00–20:00 and Personal 20:00–20:25.
    #expect(summary.outsideHours == mins(85))
    #expect(summary.unplanned == mins(540))
}

// MARK: - A new break's length

@Test func `a new break opens at the last Break for length, or at 30 minutes, cut to the free time`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([], at: monday(6))
    func opened(until end: Date, last: Int?) -> Int {
        day.draft(for: NewPlanItem(start: monday(11), minutes: nil, end: end, isBreak: true), lastBreakMinutes: last)
            .minutes
    }

    #expect(PlanningDay.newBreakMinutes == 30)
    #expect(opened(until: monday(14), last: nil) == 30)
    #expect(opened(until: monday(14), last: 15) == 15)
    #expect(opened(until: monday(14), last: 60) == 60)
    #expect(opened(until: monday(11, 20), last: nil) == 20)
    #expect(opened(until: monday(11, 45), last: 60) == 45)
    // A drawn length stays, whatever the last one was.
    let drawn = NewPlanItem(start: monday(11), minutes: 90, end: monday(14), isBreak: true)
    #expect(day.draft(for: drawn, lastBreakMinutes: 15).minutes == 90)
    // With no workspace the form opens as a break, at the break's length.
    let empty = try ModelContext(ModelStore.inMemory())
    let none = try PlanningDay(desk.day(), workingHours: nineToFive, in: empty, now: monday(6))
    #expect(none.draft(for: click(monday(11)), lastBreakMinutes: 15).minutes == 15)
}

@Test func `a block's default stays the workspace's, whatever the last break length`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([], at: monday(6))

    func opened(_ isBreak: Bool, of workspace: Workspace?, until end: Date, last: Int?) -> Int {
        day.defaultMinutes(isBreak: isBreak, of: workspace, from: monday(11), until: end, lastBreakMinutes: last)
    }

    #expect(opened(false, of: desk.globex, until: monday(14), last: 15) == 45)
    // With no workspace, the app's default block length cut to the free time.
    #expect(opened(false, of: nil, until: monday(11, 30), last: 5) == 30)
    #expect(opened(true, of: desk.acme, until: monday(14), last: 5) == 5)
    #expect(day.draft(for: click(monday(11)), lastBreakMinutes: 15).minutes == 60)
}

@Test func `switching the kind keeps a drawn length, and gives one not drawn the new kind's default`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([], at: monday(6))
    let clicked = NewPlanItem(start: monday(11), minutes: nil, end: monday(14))
    let block = day.draft(for: clicked, lastBreakMinutes: 15)

    #expect(block.minutes == 60)
    #expect(day.minutes(choosing: true, in: block, for: clicked, lastBreakMinutes: 15) == 15)
    #expect(day.minutes(choosing: true, in: block, for: clicked, lastBreakMinutes: nil) == 30)
    var pause = block
    pause.isBreak = true
    pause.minutes = 15
    #expect(day.minutes(choosing: false, in: pause, for: clicked, lastBreakMinutes: 15) == 60)
    // Back to a block of the workspace chosen in the form: Globex's 45.
    pause.workspace = desk.globex
    #expect(day.minutes(choosing: false, in: pause, for: clicked, lastBreakMinutes: 15) == 45)
    // Cut to the free time either way.
    let short = NewPlanItem(start: monday(11), minutes: nil, end: monday(11, 20))
    #expect(day.minutes(choosing: true, in: day.draft(for: short), for: short, lastBreakMinutes: 60) == 20)

    let drawn = NewPlanItem(start: monday(11), minutes: 90, end: monday(14))
    var stretched = day.draft(for: drawn)
    #expect(day.minutes(choosing: true, in: stretched, for: drawn, lastBreakMinutes: 15) == 90)
    stretched.isBreak = true
    #expect(day.minutes(choosing: false, in: stretched, for: drawn, lastBreakMinutes: 15) == 90)
}

// Card #172: where the end of the free time, or a block's next time off,
// cuts the new kind's default under 15 minutes, the switch keeps the length.

/// `draft` as the form's Kind switches it, to a break when `isBreak`,
/// otherwise to a block, with the length
/// ``PlanningDay/minutes(choosing:in:for:lastBreakMinutes:)`` gives it for `item`.
private func switched(
    _ draft: PlanDraft, toBreak isBreak: Bool, for item: NewPlanItem, on day: PlanningDay, last: Int? = nil,
) -> PlanDraft {
    var switched = draft
    switched.minutes = day.minutes(choosing: isBreak, in: draft, for: item, lastBreakMinutes: last)
    switched.isBreak = isBreak
    return switched
}

@Test func `switching the kind after Start moved past the free time keeps the length both ways, never 0`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([], at: monday(6))
    // Free time from 11:00 to 12:00 clicked, an Acme block of 60, then Start moved to 12:30.
    let clicked = NewPlanItem(start: monday(11), minutes: nil, end: monday(12))
    var block = day.draft(for: clicked)
    #expect(block.minutes == 60)
    block.start = monday(12, 30)

    let pause = switched(block, toBreak: true, for: clicked, on: day)
    #expect(pause.minutes == 60)
    #expect(switched(pause, toBreak: false, for: clicked, on: day).minutes == 60)
    #expect(([nil, 5, 15, 60] as [Int?]).map { switched(block, toBreak: true, for: clicked, on: day, last: $0).minutes }
        == [60, 60, 60, 60])
    // A block with no workspace, cut to the free time alone.
    var bare = pause
    bare.workspace = nil
    bare.minutes = 20
    #expect(switched(bare, toBreak: false, for: clicked, on: day).minutes == 20)
    // Start right at the free time's end leaves no room either.
    block.start = monday(12)
    #expect(switched(block, toBreak: true, for: clicked, on: day).minutes == 60)
}

@Test func `with under 15 minutes left the switch keeps the length, and with 15 it gives the cut default`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([], at: monday(6))
    let clicked = NewPlanItem(start: monday(11), minutes: nil, end: monday(12))
    var block = day.draft(for: clicked)
    block.start = monday(11, 46)
    var pause = block
    pause.isBreak = true
    pause.minutes = 30

    #expect(switched(block, toBreak: true, for: clicked, on: day).minutes == 60)
    #expect(switched(block, toBreak: true, for: clicked, on: day, last: 15).minutes == 60)
    #expect(switched(pause, toBreak: false, for: clicked, on: day).minutes == 30)
    block.start = monday(11, 45)
    pause.start = monday(11, 45)
    #expect(switched(block, toBreak: true, for: clicked, on: day).minutes == 15)
    #expect(switched(pause, toBreak: false, for: clicked, on: day).minutes == 15)
}

@Test func `a last break of 5 minutes still gives 5 where it fits, and the length is kept where not`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([], at: monday(6))
    let clicked = NewPlanItem(start: monday(11), minutes: nil, end: monday(12))
    var block = day.draft(for: clicked)

    #expect(switched(block, toBreak: true, for: clicked, on: day, last: 5).minutes == 5)
    block.start = monday(11, 50)
    #expect(switched(block, toBreak: true, for: clicked, on: day, last: 5).minutes == 5)
    block.start = monday(11, 56)
    #expect(switched(block, toBreak: true, for: clicked, on: day, last: 5).minutes == 60)
}

@Test func `a block its workspace's next time off cuts under 15 minutes keeps the length on the switch`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([outOfOffice(monday(13), monday(15))], at: monday(6))
    let clicked = click(monday(11))
    var pause = day.draft(for: clicked)
    pause.isBreak = true
    pause.minutes = 20
    pause.workspace = desk.acme
    pause.start = monday(12, 50)

    // Acme is off from 13:00, which leaves it 10 minutes.
    #expect(switched(pause, toBreak: false, for: clicked, on: day).minutes == 20)
    pause.start = monday(12, 30)
    #expect(switched(pause, toBreak: false, for: clicked, on: day).minutes == 30)
    pause.start = monday(12, 50)
    pause.workspace = desk.globex
    #expect(switched(pause, toBreak: false, for: clicked, on: day).minutes == 45)
}

// MARK: - Time off

@Test func `a workspace off at a time can be planned there, and the form opens on the next one not off`() throws {
    let desk = try Desk()
    let acmeAfternoon = outOfOffice(monday(13), monday(15), key: "acme")
    let day = try desk.planningDay([acmeAfternoon], at: monday(6))

    #expect(day.isOff(desk.acme, at: monday(13, 30)))
    #expect(!day.isOff(desk.acme, at: monday(15)))
    #expect(!day.isOff(desk.acme, at: monday(12, 59)))
    #expect(!day.isOff(desk.globex, at: monday(13, 30)))
    #expect(day.draft(for: click(monday(13, 30))).workspace?.name == "Globex")
    #expect(day.draft(for: click(monday(12))).workspace?.name == "Acme")

    // Planned on Acme anyway: nothing refuses it.
    var draft = day.draft(for: click(monday(13, 30)))
    draft.workspace = desk.acme
    draft.minutes = 60
    try desk.planner.add(draft, on: day.plan.day, now: monday(6))
    #expect(try blockLines(desk.planningDay([acmeAfternoon], at: monday(6)).plan.blocks) == ["Acme 13:30+60"])
}

@Test func `the off note names a block's workspace while it is off at its start, never a break's`() throws {
    let desk = try Desk()
    let day = try desk.planningDay([outOfOffice(monday(13), monday(15))], at: monday(6))
    var draft = day.draft(for: click(monday(13, 30)))
    draft.workspace = desk.acme

    #expect(day.offWorkspace(of: draft) === desk.acme)
    draft.isBreak = true
    #expect(day.offWorkspace(of: draft) == nil)
    draft.isBreak = false
    draft.workspace = nil
    #expect(day.offWorkspace(of: draft) == nil)
    draft.workspace = desk.globex
    #expect(day.offWorkspace(of: draft) == nil)
    // From 12:30 it runs into Acme's time off, yet only its start counts.
    draft.workspace = desk.acme
    draft.start = monday(12, 30)
    #expect(day.offWorkspace(of: draft) == nil)
}

@Test func `on a day off for everyone every workspace is off, and the form opens on the first`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(monday(12), in: prague, for: nil)
    let day = try desk.planningDay([], at: monday(6))

    #expect(day.workspaces.map(\.name) == ["Acme", "Globex", "Personal"])
    #expect(day.workspaces.allSatisfy { day.isOff($0, at: monday(11)) })
    #expect(day.draft(for: click(monday(11))).workspace?.name == "Acme")
    let draft = day.draft(for: click(monday(11)))
    try desk.planner.add(draft, on: day.plan.day, now: monday(6))
    #expect(try blockLines(desk.planningDay([], at: monday(6)).plan.blocks) == ["Acme 11:00+60"])
}

// MARK: - A break once taken

@Test func `a taken break still covers its time, blocks what overlaps it, and counts in Planned and Breaks`() throws {
    let desk = try Desk()
    let lunch = try desk.addBreak(monday(12), 60)
    let before = try desk.planningDay(at: monday(12, 5)).summary()
    _ = try TimerEngine(context: desk.context).start(plannedBreak: lunch, at: monday(12, 5))

    let day = try desk.planningDay(at: monday(12, 10))
    let summary = try day.summary()

    #expect(lunch.isStarted)
    #expect(breakLines(day.plan.breaks) == ["Lunch 12:00+60 started"])
    #expect(summary.breaks == mins(60))
    // Acme weekly 10:00–11:00, the lunch break and Globex sync 14:00–14:30, as before it was taken.
    #expect(summary.planned == mins(60 + 60 + 30))
    #expect(summary.planned == before.planned)
    #expect(summary.unplanned == before.unplanned)
    #expect(day.openings.first?.interval.start == monday(13))
    #expect(throws: DayPlanError.inTheWay(.plannedBreak(stretch(monday(12), monday(13))))) {
        try desk.add(desk.acme, monday(12, 30), 60, now: monday(12, 10))
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBreak(stretch(monday(12), monday(13))))) {
        try desk.addBreak(monday(12, 45), 30, "Walk", now: monday(12, 10))
    }
}
