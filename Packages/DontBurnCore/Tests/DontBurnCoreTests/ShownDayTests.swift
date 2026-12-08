@testable import DontBurnCore
import Foundation
import Testing

// Card #133: the day Today shows, as its day buttons and their keys choose
// it, read in Prague in the week of Monday 7 December 2026, and the meetings
// it shows for that day.

@Test(arguments: [
    (local(12, 7, 9, 5), local(12, 8)), (local(12, 8, 9, 5), local(12, 9)), (local(12, 9, 9, 5), local(12, 10)),
    (local(12, 10, 9, 5), local(12, 11)), (local(12, 11, 9, 5), local(12, 14)), (local(12, 12, 9, 5), local(12, 14)),
    (local(12, 13, 9, 5), local(12, 14)), (local(12, 11, 23, 59), local(12, 14)),
])
func `the plan button and its key show the next weekday, and do nothing while a later day shows`(
    now: Date, next: Date,
) {
    var shown = ShownDay()
    #expect(shown.laterDay(at: now, in: prague) == nil)
    #expect(shown.day(at: now, in: prague) == now)

    let took = shown.press(.planNextWeekday, at: now, in: prague)

    #expect(took)
    #expect(shown.laterDay(at: now, in: prague) == next)
    #expect(shown.day(at: now, in: prague) == next)
    let tookAgain = shown.press(.planNextWeekday, at: now, in: prague)
    #expect(!tookAgain)
    #expect(shown.laterDay(at: now, in: prague) == next)
}

@Test func `the next day, today and the next weekday follow each other in any order on a Friday`() {
    let friday = local(12, 11, 9, 5)
    var shown = ShownDay()
    func press(_ intent: ShownDay.Intent) -> Date? {
        shown.press(intent, at: friday, in: prague)
        return shown.laterDay(at: friday, in: prague)
    }

    #expect(press(.nextDay) == local(12, 12))
    #expect(press(.planNextWeekday) == local(12, 12))
    #expect(press(.today) == nil)
    #expect(press(.planNextWeekday) == local(12, 14))
    #expect(press(.nextDay) == local(12, 15))
    #expect(press(.today) == nil)
    #expect(shown == ShownDay())
    #expect(press(.today) == nil)
    #expect(press(.nextDay) == local(12, 12))
    #expect(press(.nextDay) == local(12, 13))
    #expect(press(.today) == nil)
    #expect(press(.planNextWeekday) == local(12, 14))
}

@Test func `a later day that the clock reaches shows as today, and the next day follows it`() {
    var shown = ShownDay()
    shown.press(.planNextWeekday, at: local(12, 7, 9, 5), in: prague)

    #expect(shown.laterDay(at: local(12, 7, 23, 59), in: prague) == local(12, 8))
    #expect(shown.laterDay(at: local(12, 8), in: prague) == nil)
    #expect(shown.day(at: local(12, 8, 9), in: prague) == local(12, 8, 9))
    let took = shown.press(.planNextWeekday, at: local(12, 8, 9), in: prague)
    #expect(took)
    #expect(shown.laterDay(at: local(12, 8, 9), in: prague) == local(12, 9))
}

@Test func `the next day is the next midnight across a change of the clocks`() {
    var autumn = ShownDay()
    var spring = ShownDay()

    autumn.press(.nextDay, at: local(10, 24, 12), in: prague)
    autumn.press(.nextDay, at: local(10, 24, 12), in: prague)
    spring.press(.nextDay, at: local(3, 28, 12), in: prague)
    spring.press(.nextDay, at: local(3, 28, 12), in: prague)

    #expect(autumn.laterDay(at: local(10, 24, 12), in: prague) == local(10, 26))
    #expect(spring.laterDay(at: local(3, 28, 12), in: prague) == local(3, 30))
}

@Test func `the right arrow key with Shift plans the next weekday, and without it goes a day on`() {
    #expect(ShownDay.Intent(rightArrowWithShift: true) == .planNextWeekday)
    #expect(ShownDay.Intent(rightArrowWithShift: false) == .nextDay)
}

@Test func `the shown day takes today's or the later day's meetings, and none for another day`() {
    let today = MeetingDay(
        local(12, 7, 12), in: prague, events: [calendarEvent("Acme weekly", monday(10), monday(11))],
        choices: bothCounted,
    )
    let wednesday = MeetingDay(
        local(12, 9, 12), in: prague,
        events: [calendarEvent("Globex sync", local(12, 9, 14), local(12, 9, 15), in: globexProjects)],
        choices: bothCounted,
    )
    let none = MeetingDay(local(12, 8), in: prague, events: [], choices: CalendarChoices([]))

    #expect(MeetingDay.shown(on: local(12, 7, 23, 59), today: today, later: wednesday, in: prague) == today)
    #expect(MeetingDay.shown(on: local(12, 9), today: today, later: wednesday, in: prague) == wednesday)
    #expect(MeetingDay.shown(on: local(12, 8, 12), today: today, later: wednesday, in: prague) == none)
    #expect(MeetingDay.shown(on: local(12, 8, 12), today: nil, later: nil, in: prague) == none)
    #expect(MeetingDay.shown(on: local(12, 8, 12), today: nil, later: nil, in: prague).meetings.isEmpty)
}
