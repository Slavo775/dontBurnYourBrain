@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: the numbers of a day plan's summary, counted by hand on a sample
// day. Every number lies inside the working day and counts each moment once.

/// Monday's sample meetings: Acme breakfast from 8:30 to 9:15, Acme weekly
/// from 10 to 11, Globex planning from 10:30 to 11:30, Globex sync from 14 to 14:30.
private let sampleDay = meetingDay([
    calendarEvent("Acme breakfast", monday(8, 30), monday(9, 15)),
    calendarEvent("Acme weekly", monday(10), monday(11)),
    calendarEvent("Globex planning", monday(10, 30), monday(11, 30), in: globexProjects),
    calendarEvent("Globex sync", monday(14), monday(14, 30), in: globexProjects),
])

/// The sample day's plan, made at 8:00, and what was done by 12:00: Acme typed
/// 7:30 to 9:30 by hand and tracked 9:15 to 10:00, Globex sat in its meeting
/// from 10:30 to 11:30, took a break until 11:40 and has worked since. Acme's
/// hour on Sunday is another day's.
private func sampleDesk() throws -> Desk {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9, 15), 45, on: sampleDay)
    try desk.add(desk.acme, monday(12, 30), 60, on: sampleDay)
    try desk.add(desk.globex, monday(15), 45, on: sampleDay)
    try desk.add(desk.personal, monday(16, 30), 60, on: sampleDay)
    try insert(desk.context, desk.acme, monday(7, 30), monday(9, 30), source: .manual)
    try insert(desk.context, desk.acme, monday(9, 15), monday(10))
    try insert(desk.context, desk.globex, monday(10, 30), monday(11, 30), kind: .meeting, source: .calendar)
    try insert(desk.context, desk.globex, monday(11, 30), monday(11, 40), kind: .break)
    try insert(desk.context, desk.acme, local(12, 6, 15), local(12, 6, 16))
    try desk.engine.start(desk.globex, at: monday(11, 40))
    return desk
}

@Test func `the summary of a sample day at noon matches a count by hand`() throws {
    let desk = try sampleDesk()

    let plan = try desk.dayPlan(sampleDay, at: monday(12))
    let summary = try plan.summary(of: nineToFive.interval(on: sampleDay, in: prague))

    // From 9:00 to 17:00.
    #expect(summary.target == mins(480))
    // 9:00–9:15 of the breakfast, 10:00–11:30 of the weekly and the planning together, and 14:00–14:30.
    #expect(summary.meetings == mins(15 + 90 + 30))
    #expect(summary.workspaces.map(\.workspace.name) == ["Acme", "Globex", "Personal"])
    // Acme: the missed 9:15–10:00 and 12:30–13:30. Globex: 15:00–15:45 and the running
    // 11:40–12:25. Personal: 16:30–17:00 of its hour.
    #expect(summary.workspaces.map(\.planned) == [mins(45 + 60), mins(45 + 45), mins(30)])
    // Acme: 9:00–10:00 once, from the typed and the tracked entry. Globex: 11:40–12:00, no meeting, no break.
    #expect(summary.workspaces.map(\.done) == [mins(60), mins(20), 0])
    // From noon: 12:25–12:30 after the running block, 13:30–14:00, 14:30–15:00 and 15:45–16:30.
    #expect(summary.unplanned == mins(5 + 30 + 30 + 45))
}

@Test func `the plan of the sample day at noon: its running block, one missed block and its gaps`() throws {
    let desk = try sampleDesk()

    let plan = try desk.dayPlan(sampleDay, at: monday(12))

    #expect(plan.running == stretch(monday(11, 40), monday(12, 25)))
    #expect(plan.due == nil)
    #expect(blockLines(plan.missed) == ["Acme 9:15+45"])
    #expect(plan.gaps(in: nineToFive.interval(on: sampleDay, in: prague)) == [
        stretch(monday(12, 25), monday(12, 30)), stretch(monday(13, 30), monday(14)),
        stretch(monday(14, 30), monday(15)), stretch(monday(15, 45), monday(16, 30)),
    ])
    #expect(try desk.dayPlan(sampleDay, at: monday(12, 30)).due.map(blockLine) == "Acme 12:30+60")
}

@Test func `overlapping planned blocks of one workspace count their shared time once`() throws {
    let desk = try Desk()
    try desk.stored(desk.globex, monday(15), 45)
    try desk.stored(desk.globex, monday(15, 30), 30)
    try desk.stored(desk.acme, monday(15, 30), 30)

    let summary = try desk.dayPlan(at: morning).summary(of: mondayWorkingDay)

    #expect(summary.workspaces.map(\.planned) == [mins(30), mins(60)])
    // 9:00–10:00, 11:00–14:00, 14:30–15:00 and 16:00–17:00.
    #expect(summary.unplanned == mins(60 + 180 + 30 + 60))
}

@Test func `a started block is planned as running, its work counts as done, and its time left is not free`() throws {
    let desk = try Desk()
    let block = try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.acme, monday(15), 30)
    // Started straight after the Acme weekly, a meeting entry and no done work, the block keeps its 60 minutes.
    try insert(desk.context, desk.acme, monday(10), monday(11), kind: .meeting, source: .calendar)
    try desk.engine.start(planned: block, at: monday(11, 10))

    let summary = try desk.dayPlan(at: monday(11, 40)).summary(of: mondayWorkingDay)

    // The started 11:10–12:10, now running, and 15:00–15:30.
    #expect(summary.workspaces.map(\.planned) == [mins(60 + 30)])
    #expect(summary.workspaces.map(\.done) == [mins(30)])
    // From 12:10, when the started block ends: 12:10–14:00, 14:30–15:00 and 15:30–17:00.
    #expect(summary.unplanned == mins(110 + 30 + 90))
}

@Test func `done time counts only up to now, even for an entry typed ahead of it`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(11), monday(13), source: .manual)

    let summary = try desk.dayPlan(at: monday(12)).summary(of: mondayWorkingDay)

    #expect(summary.workspaces.map(\.done) == [mins(60)])
    #expect(summary.workspaces.map(\.planned) == [0])
}

@Test func `on a day that is over nothing is left unplanned, and done time stops at the working day's edges`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.acme, monday(16), monday(18))
    try insert(desk.context, desk.globex, monday(8), monday(9, 30))

    let summary = try desk.dayPlan(at: tuesday(9)).summary(of: mondayWorkingDay)

    #expect(summary.target == mins(480))
    #expect(summary.unplanned == 0)
    #expect(summary.workspaces.map(\.done) == [mins(60), mins(30)])
}

@Test func `working hours that end before they start have no target and leave nothing to plan`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let backwards = WorkingHours(start: 17 * 60, end: 9 * 60).interval(on: mondayMeetings, in: prague)

    let summary = try desk.dayPlan(at: morning).summary(of: backwards)

    #expect(backwards == stretch(monday(17), monday(17)))
    #expect(summary.target == 0)
    #expect(summary.meetings == 0)
    #expect(summary.workspaces.isEmpty)
    #expect(summary.unplanned == 0)
}

// MARK: - Card #133: the running block's plan column, Planned and the off hours

@Test func `a running block counts in its workspace's plan column only inside the working day`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 60, at: monday(16, 30))

    let late = try desk.dayPlan(at: monday(16, 40)).summary(of: mondayWorkingDay)
    try desk.engine.end(at: monday(16, 45))
    try desk.engine.start(desk.globex, minutes: 60, at: monday(17, 30))
    let after = try desk.dayPlan(at: monday(17, 40)).summary(of: mondayWorkingDay)

    // Acme 16:30–17:00 of its block until 17:30, and 10 minutes done.
    #expect(late.workspaces.map(\.workspace.name) == ["Acme"])
    #expect(late.workspaces.map(\.planned) == [mins(30)])
    #expect(late.workspaces.map(\.done) == [mins(10)])
    // Globex runs after the working day, so it has no row, and Acme's 15 minutes stay done.
    #expect(after.workspaces.map(\.workspace.name) == ["Acme"])
    #expect(after.workspaces.map(\.planned) == [0])
    #expect(after.workspaces.map(\.done) == [mins(15)])
}

@Test func `the planned time counts every moment once, whether a meeting, a block or done work covers it`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(12), 60)
    try insert(desk.context, desk.personal, monday(9), monday(9, 30), source: .manual)
    try desk.engine.start(desk.acme, minutes: 60, at: monday(10, 30))

    let summary = try desk.dayPlan(at: monday(10, 40)).summary(of: mondayWorkingDay)

    // 9:00–9:30 done, 10:00–11:30 the weekly and the running block together,
    // 12:00–13:00 planned and 14:00–14:30 the sync.
    #expect(summary.planned == mins(30 + 90 + 60 + 30))
    // Acme's running 10:30–11:30, Globex's planned hour, Personal's done half hour.
    #expect(summary.workspaces.map(\.planned) == [mins(60), mins(60), 0])
    #expect(summary.workspaces.map(\.done) == [mins(10), 0, mins(30)])
}

@Test func `the target, planned and unplanned time leave out the time off, once, within the working day`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let plan = try desk.dayPlan(at: morning)
    let off = [stretch(monday(8), monday(10)), stretch(monday(9, 30), monday(10, 30)), stretch(monday(16), monday(18))]

    let summary = try plan.summary(of: mondayWorkingDay, leavingOut: off)

    // 9:00–10:30 and 16:00–17:00 off.
    #expect(summary.target == mins(480 - 90 - 60))
    // 10:30–11:00 of the weekly, whose first half is off, Acme's 11:00–12:00 and the sync 14:00–14:30.
    #expect(summary.planned == mins(30 + 60 + 30))
    // 12:00–14:00 and 14:30–16:00: the gaps 9:00–10:00 and 16:00–17:00 are off.
    #expect(summary.unplanned == mins(120 + 90))
    #expect(try plan.summary(of: mondayWorkingDay, leavingOut: []).target == mins(480))
    #expect(try plan.summary(of: mondayWorkingDay, leavingOut: []).planned == mins(60 + 60 + 30))
    #expect(try plan.summary(of: mondayWorkingDay, leavingOut: []).unplanned == mins(60 + 120 + 150))
}

@Test func `a block in the hours left out is not planned time, so the planned time never passes the target`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(9), 60)
    try desk.add(desk.globex, monday(15), 60)
    try desk.add(desk.personal, monday(16, 45), 15)
    let plan = try desk.dayPlan(at: morning)

    let summary = try plan.summary(of: mondayWorkingDay, leavingOut: [stretch(monday(8), monday(12))])
    let lateOff = try plan.summary(of: mondayWorkingDay, leavingOut: [stretch(monday(9), monday(16, 45))])

    // 12:00–17:00 counts: the sync's 30, Globex's 60 and Personal's 15. Acme's 9:00 and the weekly are off.
    #expect(summary.target == mins(300))
    #expect(summary.planned == mins(30 + 60 + 15))
    // Each workspace's own row still counts its whole block, Acme's in the hours off too.
    #expect(summary.workspaces.map(\.planned) == [mins(60), mins(60), mins(15)])
    // Only 16:45–17:00 counts, and Personal fills it.
    #expect(lateOff.target == mins(15))
    #expect(lateOff.planned == mins(15))
    #expect(summary.planned <= summary.target)
    #expect(lateOff.planned <= lateOff.target)
}
