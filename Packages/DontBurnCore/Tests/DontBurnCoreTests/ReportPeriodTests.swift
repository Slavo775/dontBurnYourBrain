@testable import DontBurnCore
import Foundation
import Testing

// Card #212: the days Report mode adds up: a week, a month, or whole days
// chosen by hand, in Prague.

@Test func `a custom range whose end is before its start is the start's day alone`() {
    let period = ReportPeriod(from: local(11, 18, 14), through: local(11, 16, 9), calendar: prague)

    #expect(period.start == local(11, 18))
    #expect(period.end == local(11, 19))
    #expect(period.lastDay(calendar: prague) == local(11, 18))
    #expect(period.previous(calendar: prague) == nil)
    #expect(period.next(now: friday, calendar: prague) == nil)
}

@Test func `a custom day is midnight to midnight, also on the day the clocks go back`() {
    let period = ReportPeriod(from: local(10, 25, 12), through: local(10, 25, 12), calendar: prague)

    #expect(period.interval.duration == 25 * 3600)
    #expect(period.lastDay(calendar: prague) == local(10, 25))
}

@Test func `switching to Week or Month opens the one of now, and to Custom keeps the days shown`() {
    let lastMonth = reportMonth(of: local(10, 15))

    let custom = lastMonth.switched(to: .custom, now: friday, calendar: prague)

    #expect(custom.kind == .custom)
    #expect(custom.start == local(10, 1) && custom.end == local(11, 1))
    #expect(custom.switched(to: .week, now: friday, calendar: prague) == reportWeek())
    #expect(custom.switched(to: .month, now: friday, calendar: prague) == reportMonth())
    #expect(ReportPeriod.thisWeek(now: friday, calendar: prague) == reportWeek())
}

@Test func `previous and next step a week or a month, and next stops at the one that holds now`() {
    let week = reportWeek()
    let month = reportMonth()

    #expect(week.next(now: friday, calendar: prague) == nil)
    #expect(month.next(now: friday, calendar: prague) == nil)
    #expect(week.previous(calendar: prague)?.start == local(11, 9))
    #expect(month.previous(calendar: prague)?.start == local(10, 1))
    #expect(week.previous(calendar: prague)?.next(now: friday, calendar: prague) == week)
}
