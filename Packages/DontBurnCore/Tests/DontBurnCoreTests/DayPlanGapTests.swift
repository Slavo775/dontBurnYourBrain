@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: the gaps a day's plan leaves, a day of back-to-back meetings,
// and plans for tomorrow and later days by the same rules.

// MARK: - Gaps

@Test func `the gaps of a working day lie between its meetings and planned blocks, in order`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(15), 45)

    #expect(mondayWorkingDay == stretch(monday(9), monday(17)))
    #expect(try desk.dayPlan(at: morning).gaps(in: mondayWorkingDay) == [
        stretch(monday(9), monday(10)), stretch(monday(12), monday(14)),
        stretch(monday(14, 30), monday(15)), stretch(monday(15, 45), monday(17)),
    ])
}

@Test func `the gaps start at now, so time that passed or a meeting under way is no gap`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let afternoon = [stretch(monday(12), monday(14)), stretch(monday(14, 30), monday(17))]

    #expect(try desk.dayPlan(at: monday(12, 30)).gaps(in: mondayWorkingDay) == [
        stretch(monday(12, 30), monday(14)), stretch(monday(14, 30), monday(17)),
    ])
    #expect(try desk.dayPlan(at: monday(10, 15)).gaps(in: mondayWorkingDay) == afternoon)
    #expect(try desk.dayPlan(at: monday(17)).gaps(in: mondayWorkingDay) == [])
    #expect(try desk.dayPlan(at: tuesday(9)).gaps(in: mondayWorkingDay) == [])
}

@Test func `the running block takes its time out of the gaps`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.personal, at: monday(12))

    #expect(try desk.dayPlan(at: monday(12, 5)).gaps(in: mondayWorkingDay) == [
        stretch(monday(12, 25), monday(14)), stretch(monday(14, 30), monday(17)),
    ])
}

@Test func `a planned block outside the working day can be added, and only its part inside counts`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(7), 60, now: local(12, 6, 20))
    try desk.add(desk.globex, monday(16, 30), 60)

    let plan = try desk.dayPlan(at: morning)
    let summary = try plan.summary(of: mondayWorkingDay)

    #expect(plan.gaps(in: mondayWorkingDay).last == stretch(monday(14, 30), monday(16, 30)))
    #expect(summary.workspaces.map(\.workspace.name) == ["Globex"])
    #expect(summary.workspaces.map(\.planned) == [mins(30)])
}

@Test func `a working day wider than the day is clipped to it, and one in another day has no gaps`() throws {
    let desk = try Desk()
    let plan = try desk.dayPlan(at: local(12, 6, 12))

    #expect(plan.gaps(in: stretch(local(12, 6, 20), tuesday(6))) == [
        stretch(monday(0), monday(10)), stretch(monday(11), monday(14)), stretch(monday(14, 30), tuesday(0)),
    ])
    #expect(plan.gaps(in: stretch(tuesday(9), tuesday(17))) == [])
    #expect(plan.gaps(in: stretch(local(12, 6, 9), local(12, 6, 17))) == [])
}

// MARK: - Back-to-back meetings

/// Monday with three meetings back to back from 9 to 12.
private let packed = meetingDay([
    calendarEvent("Acme weekly", monday(9), monday(10)),
    calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects),
    calendarEvent("Acme design review", monday(11), monday(12)),
])

@Test func `on a day of back-to-back meetings no block fits between them, and each refusal names its own`() throws {
    let desk = try Desk()
    let refusals = [
        (monday(9, 30), stretch(monday(9), monday(10))),
        (monday(10), stretch(monday(10), monday(11))),
        (monday(11, 45), stretch(monday(11), monday(12))),
        (monday(8, 45), stretch(monday(9), monday(10))),
    ]

    for (start, meeting) in refusals {
        #expect(throws: DayPlanError.inTheWay(.meeting(meeting))) { try desk.add(desk.acme, start, 30, on: packed) }
    }
    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(monday(9), monday(10))))) {
        try desk.add(desk.acme, monday(8, 30), 240, on: packed)
    }
    #expect(try blocks(desk.context).isEmpty)
}

@Test func `on a day of back-to-back meetings a block fits right before and right after them`() throws {
    let desk = try Desk()

    try desk.add(desk.acme, monday(8), 60, on: packed)
    try desk.add(desk.globex, monday(12), 45, on: packed)

    let plan = try desk.dayPlan(packed, at: morning)
    let summary = try plan.summary(of: nineToFive.interval(on: packed, in: prague))
    #expect(plan.gaps(in: nineToFive.interval(on: packed, in: prague)) == [stretch(monday(12, 45), monday(17))])
    #expect(summary.meetings == mins(180))
    #expect(summary.workspaces.map(\.planned) == [mins(45)])
    #expect(summary.unplanned == mins(255))
}

// MARK: - Tomorrow and later days

/// Tuesday, with Acme retro from 10 to 11.
private let tuesdayMeetings = meetingDay([calendarEvent("Acme retro", tuesday(10), tuesday(11))], on: tuesday(12))

@Test func `tomorrow is planned by the same rules, and nothing of it is due or missed today`() throws {
    let desk = try Desk()
    let now = monday(16)
    let block = try desk.add(desk.acme, tuesday(9), 60, on: tuesdayMeetings, now: now)

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(tuesday(10), tuesday(11))))) {
        try desk.add(desk.globex, tuesday(10, 30), 45, on: tuesdayMeetings, now: now)
    }
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(tuesday(9), tuesday(10))))) {
        try desk.add(desk.globex, tuesday(8, 30), 45, on: tuesdayMeetings, now: now)
    }
    #expect(throws: DayPlanError.outsideDay) {
        try desk.add(desk.globex, monday(16, 30), 30, on: tuesdayMeetings, now: now)
    }
    try desk.planner.move(block, to: tuesday(11), on: tuesdayMeetings, now: now)
    try desk.planner.changeLength(of: block, to: 90, on: tuesdayMeetings, now: now)

    let tomorrow = try desk.dayPlan(tuesdayMeetings, at: now)
    #expect(try desk.dayPlan(at: now).blocks.isEmpty)
    #expect(blockLines(tomorrow.blocks) == ["Acme 11:00+90"])
    #expect(tomorrow.due == nil)
    #expect(tomorrow.missed.isEmpty)
    #expect(try desk.dayPlan(tuesdayMeetings, at: tuesday(11)).due === block)
}

@Test func `a day a week ahead is planned by the same rules too`() throws {
    let desk = try Desk()
    let weekly = calendarEvent("Acme weekly", local(12, 14, 10), local(12, 14, 11))
    let nextMonday = meetingDay([weekly], on: local(12, 14, 12))

    try desk.add(desk.personal, local(12, 14, 9), 25, on: nextMonday)

    #expect(throws: DayPlanError.inTheWay(.meeting(stretch(local(12, 14, 10), local(12, 14, 11))))) {
        try desk.add(desk.acme, local(12, 14, 10), 60, on: nextMonday)
    }
    #expect(try blockLines(desk.dayPlan(nextMonday, at: morning).blocks) == ["Personal 9:00+25"])
    #expect(try desk.dayPlan(at: morning).blocks.isEmpty)
}

@Test func `tomorrow's summary has no done time, and what is left is its working day but plan and meetings`() throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, at: monday(15))
    try desk.add(desk.acme, tuesday(9), 60, on: tuesdayMeetings, now: monday(15, 30))

    let summary = try desk.dayPlan(tuesdayMeetings, at: monday(15, 30))
        .summary(of: nineToFive.interval(on: tuesdayMeetings, in: prague))

    #expect(summary.target == mins(480))
    #expect(summary.meetings == mins(60))
    #expect(summary.workspaces.map(\.planned) == [mins(60)])
    #expect(summary.workspaces.map(\.done) == [0])
    #expect(summary.unplanned == mins(360))
}

@Test func `a stored block that crosses midnight is on both days' plans, each counting its own part`() throws {
    let desk = try Desk()
    try desk.stored(desk.acme, monday(23), 30)
    try desk.stored(desk.globex, monday(23, 30), 60)
    let free = meetingDay([], on: tuesday(12))

    let mondayPlan = try desk.dayPlan(at: morning)
    let tuesdayPlan = try desk.dayPlan(free, at: morning)

    #expect(blockLines(mondayPlan.blocks) == ["Acme 23:00+30", "Globex 23:30+60"])
    #expect(blockLines(tuesdayPlan.blocks) == ["Globex 23:30+60"])
    #expect(tuesdayPlan.gaps(in: wholeDay.interval(on: free, in: prague)) == [stretch(tuesday(0, 30), local(12, 9))])
    let mondaySummary = try mondayPlan.summary(of: wholeDay.interval(on: mondayMeetings, in: prague))
    #expect(mondaySummary.workspaces.map(\.planned) == [mins(30), mins(30)])
    let tuesdaySummary = try tuesdayPlan.summary(of: wholeDay.interval(on: free, in: prague))
    #expect(tuesdaySummary.workspaces.map(\.planned) == [mins(30)])
}
