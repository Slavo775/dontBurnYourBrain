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

// Card #174: any day, earlier, today or later, with ‹ and ›, ⌘T and the plan
// key, read in Prague on Thursday 10 December 2026 unless a test says otherwise.

/// The days `intents` show, one after each, pressed in turn from today at `now`.
private func walk(_ intents: [ShownDay.Intent], at now: Date) -> [Date] {
    var shown = ShownDay()
    return intents.map { intent in
        shown.press(intent, at: now, in: prague)
        return shown.day(at: now, in: prague)
    }
}

@Test func `the previous and next day step one day from an earlier day, today and a later day`() {
    let now = local(12, 10, 9, 5)
    let back: [ShownDay.Intent] = [.previousDay, .previousDay, .previousDay, .nextDay, .nextDay, .nextDay]
    let forward: [ShownDay.Intent] = [.nextDay, .nextDay, .nextDay, .previousDay, .previousDay, .previousDay]

    #expect(walk(back, at: now) == [local(12, 9), local(12, 8), local(12, 7), local(12, 8), local(12, 9), now])
    #expect(walk(forward, at: now) == [local(12, 11), local(12, 12), local(12, 13), local(12, 12), local(12, 11), now])
    #expect(walk([.previousDay, .today, .nextDay, .today], at: now) == [local(12, 9), now, local(12, 11), now])
}

@Test func `the previous and next day are whole days across a change of the clocks`() {
    // Back over the long Sunday of 25 October and the short Sunday of 29 March,
    // and on over them from a later day.
    let back: [ShownDay.Intent] = [.previousDay, .previousDay, .previousDay, .nextDay, .nextDay]
    let forward: [ShownDay.Intent] = [.nextDay, .nextDay, .nextDay, .previousDay, .previousDay]
    func midnights(_ month: Int, _ days: [Int]) -> [Date] {
        days.map { local(month, $0) }
    }

    #expect(walk(back, at: local(10, 27, 12)) == midnights(10, [26, 25, 24, 25, 26]))
    #expect(walk(back, at: local(3, 31, 12)) == midnights(3, [30, 29, 28, 29, 30]))
    #expect(walk(forward, at: local(10, 23, 12)) == midnights(10, [24, 25, 26, 25, 24]))
    #expect(walk(forward, at: local(3, 27, 12)) == midnights(3, [28, 29, 30, 29, 28]))
    // The long Sunday as an earlier day goes to the midnights on either side of it.
    let sunday = ShownDay(showing: local(10, 25, 23, 30), at: local(10, 27, 12), in: prague)
    #expect(sunday.target(of: .previousDay, at: local(10, 27, 12), in: prague) == local(10, 24))
    #expect(sunday.target(of: .nextDay, at: local(10, 27, 12), in: prague) == local(10, 26))
}

@Test func `today's date, by a step or by its date, is today and stays today after midnight`() {
    let now = local(12, 10, 9, 5)
    var fromYesterday = ShownDay()
    fromYesterday.press(.previousDay, at: now, in: prague)
    fromYesterday.press(.nextDay, at: now, in: prague)
    var fromTomorrow = ShownDay()
    fromTomorrow.press(.nextDay, at: now, in: prague)
    fromTomorrow.press(.previousDay, at: now, in: prague)
    let byDate = [local(12, 10), local(12, 10, 23, 59)].map { ShownDay(showing: $0, at: now, in: prague) }

    for shown in [fromYesterday, fromTomorrow] + byDate {
        #expect(shown == ShownDay())
        #expect(shown.kind(at: now, in: prague) == .today)
        #expect(shown.day(at: local(12, 11, 0, 30), in: prague) == local(12, 11, 0, 30))
        #expect(shown.kind(at: local(12, 11, 0, 30), in: prague) == .today)
    }
}

@Test func `an earlier day stays the day it is as the clock moves on`() {
    let shown = ShownDay(showing: local(12, 8, 15), at: local(12, 10, 9, 5), in: prague)
    for now in [local(12, 10, 9, 5), local(12, 10, 23, 59), local(12, 11), local(12, 14, 9)] {
        #expect(shown.day(at: now, in: prague) == local(12, 8))
        #expect(shown.kind(at: now, in: prague) == .past)
    }
    // Yesterday, chosen before midnight, is two days back after it, and the next day is yesterday then.
    var yesterday = ShownDay()
    yesterday.press(.previousDay, at: local(12, 10, 23, 59), in: prague)
    let afterMidnight = local(12, 11, 0, 1)
    #expect(yesterday.day(at: afterMidnight, in: prague) == local(12, 9))
    yesterday.press(.nextDay, at: afterMidnight, in: prague)
    #expect(yesterday.day(at: afterMidnight, in: prague) == local(12, 10))
    #expect(yesterday.kind(at: afterMidnight, in: prague) == .past)
    yesterday.press(.nextDay, at: afterMidnight, in: prague)
    #expect(yesterday == ShownDay())
}

@Test func `an earlier day is past and read only, while today and a later day can be planned`() {
    for now in [local(12, 10, 9, 5), local(12, 10)] {
        let earlier = ShownDay(showing: local(12, 3, 12), at: now, in: prague)
        let yesterday = ShownDay(showing: local(12, 9, 23, 59), at: now, in: prague)
        let today = ShownDay()
        let later = ShownDay(showing: local(12, 11, 0, 1), at: now, in: prague)

        let days = [earlier, yesterday, today, later]
        #expect(days.map { $0.kind(at: now, in: prague) } == [.past, .past, .today, .later])
        #expect(days.map { $0.canPlan(at: now, in: prague) } == [false, false, true, true])
        #expect(earlier.laterDay(at: now, in: prague) == nil)
        #expect(yesterday.laterDay(at: now, in: prague) == nil)
        #expect(later.laterDay(at: now, in: prague) == local(12, 11))
        #expect(earlier.day(at: now, in: prague) == local(12, 3))
        #expect(yesterday.day(at: now, in: prague) == local(12, 9))
    }
}

@Test func `each key's target is the day it goes to, and the plan key's only while today shows`() {
    let now = local(12, 10, 9, 5)
    let today = ShownDay()
    let earlier = ShownDay(showing: local(12, 7, 12), at: now, in: prague)
    let later = ShownDay(showing: local(12, 12), at: now, in: prague)
    func targets(of shown: ShownDay) -> [Date?] {
        [.previousDay, .nextDay, .today, .planNextWeekday].map { shown.target(of: $0, at: now, in: prague) }
    }

    #expect(targets(of: today) == [local(12, 9), local(12, 11), now, local(12, 11)])
    #expect(targets(of: earlier) == [local(12, 6), local(12, 8), now, nil])
    #expect(targets(of: later) == [local(12, 11), local(12, 13), now, nil])
    // On Friday the plan key goes to Monday, while › goes to Saturday.
    #expect(today.target(of: .planNextWeekday, at: local(12, 11, 9), in: prague) == local(12, 14))
    #expect(today.target(of: .nextDay, at: local(12, 11, 9), in: prague) == local(12, 12))
}

@Test func `the plan key does nothing on an earlier or a later day, and the other keys always act`() {
    let now = local(12, 10, 9, 5)
    for day in [local(12, 9), local(12, 11)] {
        var shown = ShownDay(showing: day, at: now, in: prague)

        let tookPlan = shown.press(.planNextWeekday, at: now, in: prague)

        #expect(!tookPlan)
        #expect(shown.day(at: now, in: prague) == day)
        for intent in [ShownDay.Intent.previousDay, .nextDay, .today] {
            var other = ShownDay(showing: day, at: now, in: prague)
            let took = other.press(intent, at: now, in: prague)
            #expect(took)
        }
    }
}

/// Card #242: a key kept the time the window first drew, so after midnight ⌘← went two days back.
/// Card #250: the buttons' names, which say their target, kept the days around the day before.
@Test(arguments: [
    // Thursday into Friday, whose next weekday is Monday.
    (local(12, 10, 23, 59), local(12, 11, 0, 1), [local(12, 10), local(12, 12), local(12, 14)]),
    // Sunday into Monday, whose next weekday is Tuesday.
    (local(12, 13, 23, 59), local(12, 14, 0, 1), [local(12, 13), local(12, 15), local(12, 15)]),
])
func `after midnight each key steps from the new today, and back to today comes to it`(
    before: Date, after: Date, days: [Date],
) {
    let today = ShownDay(showing: before, at: before, in: prague)
    let intents: [ShownDay.Intent] = [.previousDay, .nextDay, .planNextWeekday]

    for (intent, day) in zip(intents, days) {
        #expect(today.target(of: intent, at: after, in: prague) == day)
        #expect(today.target(of: intent, at: before, in: prague) != day)
        var shown = today
        let took = shown.press(intent, at: after, in: prague)
        #expect(took)
        #expect(shown.day(at: after, in: prague) == day)

        shown.press(.today, at: after, in: prague)
        #expect(shown == ShownDay())
        #expect(shown.day(at: after, in: prague) == after)
    }
}
