@testable import DontBurnCore
import Foundation
import Testing

// Card #133: the day "Plan tomorrow" goes to, and the name Today's title
// gives the shown day, in Prague, where the clocks go forward on Sunday 29
// March 2026 and back on Sunday 25 October 2026.

/// The weekday of `date` in Prague, 1 for Sunday.
private func weekday(_ date: Date) -> Int {
    prague.component(.weekday, from: date)
}

@Test(arguments: [
    (local(12, 7, 9), local(12, 8)), (local(12, 10, 23, 59), local(12, 11)), (local(12, 11, 9), local(12, 14)),
    (local(12, 12), local(12, 14)), (local(12, 13, 23, 30), local(12, 14)),
])
func `the next weekday is the next day from Monday to Thursday, and Monday from Friday to Sunday`(
    from: Date, next: Date,
) {
    #expect(DayPlan.nextWeekday(after: from, in: prague) == next)
}

@Test func `the next weekday starts at its midnight across a change of the clocks`() {
    // From Friday 23 October over the long Sunday, and from Friday 27 March over the short one.
    let afterAutumn = DayPlan.nextWeekday(after: local(10, 23, 12), in: prague)
    let afterSpring = DayPlan.nextWeekday(after: local(3, 27, 12), in: prague)

    #expect(afterAutumn == local(10, 26))
    #expect(weekday(afterAutumn) == 2)
    #expect(afterSpring == local(3, 30))
    #expect(weekday(afterSpring) == 2)
}

@Test func `yesterday, today, tomorrow and any other day each have their name`() {
    let now = local(12, 8, 9, 5)

    #expect(DayPlan.name(of: local(12, 8, 23, 59), now: now, in: prague) == .today)
    #expect(DayPlan.name(of: local(12, 8), now: now, in: prague) == .today)
    #expect(DayPlan.name(of: local(12, 7, 12), now: now, in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(12, 7), now: now, in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(12, 6, 23, 59), now: now, in: prague) == .weekday)
    #expect(DayPlan.name(of: local(12, 9), now: now, in: prague) == .tomorrow)
    #expect(DayPlan.name(of: local(12, 9, 23, 59), now: now, in: prague) == .tomorrow)
    #expect(DayPlan.name(of: local(12, 10), now: now, in: prague) == .weekday)
    #expect(DayPlan.name(of: local(12, 14), now: now, in: prague) == .weekday)
}

@Test func `tomorrow is the whole next day when the clocks change on it or today`() {
    // Saturday before the long Sunday of 25 hours, and that Sunday itself.
    #expect(DayPlan.name(of: local(10, 25, 23, 30), now: local(10, 24, 23, 30), in: prague) == .tomorrow)
    #expect(DayPlan.name(of: local(10, 26), now: local(10, 24, 23, 30), in: prague) == .weekday)
    #expect(DayPlan.name(of: local(10, 26, 23, 59), now: local(10, 25, 1, 30), in: prague) == .tomorrow)
    #expect(DayPlan.name(of: local(10, 27), now: local(10, 25, 23, 59), in: prague) == .weekday)
    // Saturday before the short Sunday of 23 hours.
    #expect(DayPlan.name(of: local(3, 29, 23, 30), now: local(3, 28, 12), in: prague) == .tomorrow)
    #expect(DayPlan.name(of: local(3, 30), now: local(3, 28, 12), in: prague) == .weekday)
}

@Test func `yesterday is the whole day before today when the clocks change on it or today`() {
    // Card #174. The long Sunday of 25 hours as yesterday, and as today.
    #expect(DayPlan.name(of: local(10, 25), now: local(10, 26, 9), in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(10, 25, 23, 59), now: local(10, 26, 0, 30), in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(10, 24, 23, 59), now: local(10, 26, 9), in: prague) == .weekday)
    #expect(DayPlan.name(of: local(10, 24), now: local(10, 25, 23, 30), in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(10, 23, 23, 59), now: local(10, 25, 23, 30), in: prague) == .weekday)
    // The short Sunday of 23 hours as yesterday, and as today.
    #expect(DayPlan.name(of: local(3, 29), now: local(3, 30, 9), in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(3, 29, 23, 30), now: local(3, 30), in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(3, 28, 23, 59), now: local(3, 30, 9), in: prague) == .weekday)
    #expect(DayPlan.name(of: local(3, 28, 12), now: local(3, 29, 23, 30), in: prague) == .yesterday)
    #expect(DayPlan.name(of: local(3, 27, 23, 59), now: local(3, 29, 23, 30), in: prague) == .weekday)
}

@Test(arguments: [
    (local(12, 7), PlanDayName.tomorrow), (local(12, 8, 23, 59), .tomorrow), (local(12, 9, 12), .tomorrow),
    (local(12, 10, 23, 59), .tomorrow), (local(12, 11), .weekday), (local(12, 12, 12), .weekday),
    (local(12, 13, 23, 59), .weekday),
])
func `the plan button names tomorrow from Monday to Thursday, and the weekday from Friday to Sunday`(
    now: Date, name: PlanDayName,
) {
    var mondayFirst = prague
    mondayFirst.firstWeekday = 2

    #expect(DayPlan.nextWeekdayName(after: now, in: prague) == name)
    #expect(DayPlan.nextWeekdayName(after: now, in: mondayFirst) == name)
}

@Test func `on Sunday the button names Monday, although the day it opens is titled tomorrow`() {
    let sunday = local(12, 13, 9, 5)
    let next = DayPlan.nextWeekday(after: sunday, in: prague)

    #expect(next == local(12, 14))
    #expect(DayPlan.nextWeekdayName(after: sunday, in: prague) == .weekday)
    #expect(DayPlan.name(of: next, now: sunday, in: prague) == .tomorrow)
    // From Monday to Thursday the button and the title agree.
    let thursday = local(12, 10, 9, 5)
    #expect(DayPlan.nextWeekdayName(after: thursday, in: prague) == .tomorrow)
    #expect(DayPlan.name(of: DayPlan.nextWeekday(after: thursday, in: prague), now: thursday, in: prague) == .tomorrow)
}
