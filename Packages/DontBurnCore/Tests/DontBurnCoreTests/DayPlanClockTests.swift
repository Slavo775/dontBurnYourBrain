@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #132: the working hours and the plan on the days Prague's clocks
// change (29 March 2026 has 23 hours, 25 October 2026 has 25), and a plan for
// today and tomorrow read again after a restart, from a store on disk.

/// Sunday 29 March 2026, when the clocks go forward from 2:00 to 3:00, with no meetings.
private let shortDay = meetingDay([], on: local(3, 29, 12))

/// Sunday 25 October 2026, when the clocks go back from 3:00 to 2:00, with no meetings.
private let longDay = meetingDay([], on: local(10, 25, 12))

/// Saturday evening before the clocks go forward: when the tests below plan.
private let saturday = local(3, 28, 20)

// MARK: - Working hours

@Test func `working hours from midnight to midnight last 23 hours when the clocks go forward, 25 when back`() {
    #expect(wholeDay.interval(on: shortDay, in: prague) == stretch(local(3, 29), local(3, 30)))
    #expect(wholeDay.interval(on: shortDay, in: prague).duration == 23 * 3600)
    #expect(wholeDay.interval(on: longDay, in: prague) == stretch(local(10, 25), local(10, 26)))
    #expect(wholeDay.interval(on: longDay, in: prague).duration == 25 * 3600)
}

@Test func `working hours from 9 to 17 last 8 hours, the target, even on the days the clocks change`() {
    for day in [shortDay, longDay, mondayMeetings] {
        #expect(nineToFive.interval(on: day, in: prague).duration == 8 * 3600)
    }
    #expect(nineToFive.interval(on: shortDay, in: prague) == stretch(local(3, 29, 9), local(3, 29, 17)))
    #expect(nineToFive.interval(on: longDay, in: prague) == stretch(local(10, 25, 9), local(10, 25, 17)))
}

@Test func `working hours that hold the change of the clocks last an hour less or an hour more`() {
    let night = WorkingHours(start: 60, end: 4 * 60)

    #expect(night.interval(on: shortDay, in: prague).duration == 2 * 3600)
    #expect(night.interval(on: longDay, in: prague).duration == 4 * 3600)
    // 2:30 is not on the clock that night, so the working day starts when the clock shows 3:00.
    #expect(WorkingHours(start: 150, end: 17 * 60).interval(on: shortDay, in: prague).start == local(3, 29, 3))
}

@Test func `working hours of zero or less start at midnight, and of a day or more end at the next midnight`() {
    #expect(WorkingHours(start: -30, end: 30 * 60).interval(on: mondayMeetings, in: prague) == mondayMeetings.bounds)
    #expect(WorkingHours(start: 0, end: 24 * 60).interval(on: longDay, in: prague) == longDay.bounds)
    #expect(WorkingHours(start: 12 * 60, end: 12 * 60).interval(on: mondayMeetings, in: prague).duration == 0)
}

// MARK: - The plan when the clocks change

@Test func `a block over the change of the clocks lasts its minutes in real time, and is due by them`() throws {
    let desk = try Desk()

    // From 1:30 for an hour ends at 3:30 on the clock: 2:00 becomes 3:00.
    let block = try desk.add(desk.acme, local(3, 29, 1, 30), 60, on: shortDay, now: saturday)

    #expect(block.isDue(at: local(3, 29, 3, 29)))
    #expect(!block.isMissed(at: local(3, 29, 3, 29)))
    #expect(block.isMissed(at: local(3, 29, 3, 30)))
    #expect(try desk.dayPlan(shortDay, at: local(3, 29, 3, 15)).due === block)
    #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(local(3, 29, 1, 30), local(3, 29, 3, 30))))) {
        try desk.add(desk.globex, local(3, 29, 3, 15), 30, on: shortDay, now: saturday)
    }
    try desk.add(desk.globex, local(3, 29, 3, 30), 30, on: shortDay, now: saturday)
}

@Test func `a block may fill the whole 25-hour day, but not 24 hours of the 23-hour day`() throws {
    let desk = try Desk()

    #expect(throws: DayPlanError.outsideDay) {
        try desk.add(desk.acme, local(3, 29), 24 * 60, on: shortDay, now: saturday)
    }
    try desk.add(desk.acme, local(3, 29), 23 * 60, on: shortDay, now: saturday)
    #expect(throws: DayPlanError.outsideDay) {
        try desk.add(desk.globex, local(10, 25), 25 * 60 + 1, on: longDay, now: saturday)
    }
    try desk.add(desk.globex, local(10, 25), 25 * 60, on: longDay, now: saturday)

    #expect(try blocks(desk.context).map(\.plannedInterval) == [shortDay.bounds, longDay.bounds])
}

@Test func `on the 23-hour day the gaps and the summary count real time`() throws {
    let desk = try Desk()
    // From 1:00 for two hours ends at 4:00 on the clock.
    try desk.add(desk.acme, local(3, 29, 1), 120, on: shortDay, now: saturday)
    let workingDay = wholeDay.interval(on: shortDay, in: prague)

    let plan = try desk.dayPlan(shortDay, at: saturday)
    let summary = try plan.summary(of: workingDay)

    #expect(plan.gaps(in: workingDay) == [
        stretch(local(3, 29), local(3, 29, 1)), stretch(local(3, 29, 4), local(3, 30)),
    ])
    #expect(summary.target == 23 * 3600)
    #expect(summary.workspaces.map(\.planned) == [2 * 3600])
    #expect(summary.unplanned == 21 * 3600)
}

@Test func `on the 25-hour day the gaps and the summary count real time`() throws {
    let desk = try Desk()
    // From 1:00 for three hours ends at 3:00 on the clock.
    try desk.add(desk.acme, local(10, 25, 1), 180, on: longDay, now: saturday)
    let workingDay = wholeDay.interval(on: longDay, in: prague)

    let plan = try desk.dayPlan(longDay, at: saturday)
    let summary = try plan.summary(of: workingDay)

    #expect(plan.gaps(in: workingDay) == [
        stretch(local(10, 25), local(10, 25, 1)), stretch(local(10, 25, 3), local(10, 26)),
    ])
    #expect(summary.target == 25 * 3600)
    #expect(summary.workspaces.map(\.planned) == [3 * 3600])
    #expect(summary.unplanned == 22 * 3600)
}

// MARK: - A restart

/// Tuesday, with no meetings.
private let freeTuesday = meetingDay([], on: tuesday(12))

/// Plans Acme from 9:00 for 30 minutes and Globex from 11:00 for 45 on
/// Monday, and Acme from 9:00 for an hour on Tuesday, in a new store in `folder`.
private func planTodayAndTomorrow(in folder: URL) throws {
    let context = try ModelContext(ModelStore.onDisk(in: folder))
    let acme = Workspace(name: "Acme", color: .teal)
    let globex = Workspace(name: "Globex", color: .indigo, sortOrder: 1)
    context.insert(acme)
    context.insert(globex)
    try context.save()
    let planner = DayPlanner(context: context)
    try planner.add(acme, at: monday(9), minutes: 30, on: mondayMeetings, now: morning)
    try planner.add(globex, at: monday(11), minutes: 45, on: mondayMeetings, now: morning)
    try planner.add(acme, at: tuesday(9), minutes: 60, on: freeTuesday, now: morning)
}

@Test func `after a restart the plans for today and tomorrow read the same, and their rules still hold`() throws {
    try withTemporaryFolder { folder in
        try planTodayAndTomorrow(in: folder.url)

        let context = try ModelContext(ModelStore.onDisk(in: folder.url))
        let now = monday(11, 15)
        let today = try DayPlan(mondayMeetings, in: context, now: now)
        let tomorrow = try DayPlan(freeTuesday, in: context, now: now)

        #expect(blockLines(today.blocks) == ["Acme 9:00+30", "Globex 11:00+45"])
        #expect(blockLines(today.missed) == ["Acme 9:00+30"])
        #expect(today.due.map(blockLine) == "Globex 11:00+45")
        #expect(blockLines(tomorrow.blocks) == ["Acme 9:00+60"])
        #expect(tomorrow.due == nil)
        #expect(tomorrow.missed.isEmpty)
        let acme = try #require(tomorrow.blocks.first?.workspace)
        #expect(throws: DayPlanError.inTheWay(.plannedBlock(stretch(tuesday(9), tuesday(10))))) {
            try DayPlanner(context: context).add(acme, at: tuesday(9, 30), minutes: 30, on: freeTuesday, now: now)
        }
        let engine = TimerEngine(context: context)
        try engine.start(planned: #require(today.due), at: now)
        // Started late with no work before, it runs only to its planned end.
        #expect(try engine.settle(at: monday(11, 30)).plannedEnd == monday(11, 45))
        #expect(try blockLines(DayPlan(freeTuesday, in: context, now: now).blocks) == ["Acme 9:00+60"])
        try expectHistoryKeepsRules(context)
    }
}
