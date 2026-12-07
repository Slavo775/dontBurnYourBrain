@testable import DontBurnCore
import Foundation
import Testing

// Card #126: a meeting that crosses midnight, the days the clocks change in
// Prague (29 March 2026 has 23 hours, 25 October 2026 has 25), and a day with
// no calendar, which is free from its first midnight to its last.

// MARK: - Midnight

@Test func `a meeting that crosses midnight belongs to both days, whole, and makes each busy only within it`() {
    let release = calendarEvent("Globex release", monday(23), local(12, 8, 1), in: globexProjects)
    let first = meetingDay([release])
    let second = meetingDay([release], on: local(12, 8, 12))

    #expect(first.meetings == [release])
    #expect(first.busy == [stretch(local(12, 7, 23), local(12, 8))])
    #expect(first.freeGaps(from: first.bounds.start, to: first.bounds.end) == [stretch(local(12, 7), local(12, 7, 23))])
    #expect(first.freeUntil(local(12, 7, 22), from: first.bounds.start, to: first.bounds.end) == local(12, 7, 23))
    #expect(first.freeUntil(local(12, 7, 23, 30), from: first.bounds.start, to: first.bounds.end) == nil)

    #expect(second.meetings == [release])
    #expect(second.busy == [stretch(local(12, 8), local(12, 8, 1))])
    let secondGaps = second.freeGaps(from: second.bounds.start, to: second.bounds.end)
    #expect(secondGaps == [stretch(local(12, 8, 1), local(12, 9))])
    #expect(second.freeUntil(local(12, 8, 0, 30), from: second.bounds.start, to: second.bounds.end) == nil)
    #expect(second.freeUntil(local(12, 8, 1), from: second.bounds.start, to: second.bounds.end) == local(12, 9))
}

@Test func `a meeting longer than the day makes the whole day busy`() {
    let day = meetingDay([calendarEvent("Acme hackathon", local(12, 6, 22), local(12, 8, 2))])

    #expect(day.busy == [day.bounds])
    #expect(day.freeGaps(from: day.bounds.start, to: day.bounds.end) == [])
    #expect(day.freeUntil(monday(12), from: day.bounds.start, to: day.bounds.end) == nil)
}

// MARK: - The clocks changing

@Test func `the day the clocks go forward lasts 23 hours, and its free gaps and busy stretches fill it`() {
    // From 1:30 to 3:30 on the clock is one hour: 2:00 becomes 3:00.
    let night = calendarEvent("Globex night deploy", local(3, 29, 1, 30), local(3, 29, 3, 30), in: globexProjects)
    let day = meetingDay([night, calendarEvent("Acme weekly", local(3, 29, 9), local(3, 29, 10))], on: local(3, 29, 12))
    let gaps = day.freeGaps(from: day.bounds.start, to: day.bounds.end)

    #expect(day.bounds == stretch(local(3, 29), local(3, 30)))
    #expect(day.bounds.duration == 23 * 3600)
    #expect(day.busy == [stretch(local(3, 29, 1, 30), local(3, 29, 3, 30)), stretch(local(3, 29, 9), local(3, 29, 10))])
    #expect(seconds(day.busy) == 2 * 3600)
    #expect(gaps == [
        stretch(local(3, 29), local(3, 29, 1, 30)),
        stretch(local(3, 29, 3, 30), local(3, 29, 9)),
        stretch(local(3, 29, 10), local(3, 30)),
    ])
    #expect(seconds(gaps) + seconds(day.busy) == day.bounds.duration)
    #expect(day.freeUntil(local(3, 29, 0, 30), from: day.bounds.start, to: day.bounds.end) == local(3, 29, 1, 30))
}

@Test func `the day the clocks go back lasts 25 hours, and its free gaps and busy stretches fill it`() {
    // From 1:30 to 3:30 on the clock is three hours: the hour after 2:00 comes twice.
    let night = calendarEvent("Globex night deploy", local(10, 25, 1, 30), local(10, 25, 3, 30), in: globexProjects)
    let weekly = calendarEvent("Acme weekly", local(10, 25, 9), local(10, 25, 10))
    let day = meetingDay([night, weekly], on: local(10, 25, 12))
    let gaps = day.freeGaps(from: day.bounds.start, to: day.bounds.end)

    #expect(day.bounds == stretch(local(10, 25), local(10, 26)))
    #expect(day.bounds.duration == 25 * 3600)
    #expect(seconds(day.busy) == 4 * 3600)
    #expect(gaps == [
        stretch(local(10, 25), local(10, 25, 1, 30)),
        stretch(local(10, 25, 3, 30), local(10, 25, 9)),
        stretch(local(10, 25, 10), local(10, 26)),
    ])
    #expect(seconds(gaps) + seconds(day.busy) == day.bounds.duration)
    #expect(day.freeUntil(local(10, 25, 4), from: day.bounds.start, to: day.bounds.end) == local(10, 25, 9))
}

@Test func `the day is read in the calendar passed in, never in the Mac's`() throws {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt
    // 0:30 on Monday in Prague is still Sunday in UTC.
    let moment = monday(0, 30)
    let sunday = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 6)))
    let mondayInUTC = try #require(utc.date(from: DateComponents(year: 2026, month: 12, day: 7)))

    #expect(MeetingDay.bounds(ofDayContaining: moment, in: prague) == stretch(monday(0), local(12, 8)))
    #expect(MeetingDay.bounds(ofDayContaining: moment, in: utc) == stretch(sunday, mondayInUTC))
    #expect(MeetingDay(moment, in: utc, events: [], choices: bothCounted).bounds == stretch(sunday, mondayInUTC))
}

@Test func `a day runs from its first midnight, included, to its last, left out`() {
    #expect(MeetingDay.bounds(ofDayContaining: monday(0), in: prague) == stretch(monday(0), local(12, 8)))
    #expect(MeetingDay.bounds(ofDayContaining: local(12, 8) - 1, in: prague) == stretch(monday(0), local(12, 8)))
    #expect(MeetingDay.bounds(ofDayContaining: local(12, 8), in: prague) == stretch(local(12, 8), local(12, 9)))
}

// MARK: - With no calendar

@Test(arguments: [local(12, 7, 12), local(3, 29, 12), local(10, 25, 12)])
func `with no calendar, or none that counts, the whole day is free, and so is the whole working day`(
    date: Date,
) async throws {
    let bounds = MeetingDay.bounds(ofDayContaining: date, in: prague)
    let nobody = SampleCalendar()
    let start = try #require(prague.date(bySettingHour: 9, minute: 0, second: 0, of: date))
    let end = try #require(prague.date(bySettingHour: 17, minute: 0, second: 0, of: date))
    let sampleEvents = SampleData.meetings(on: date, in: prague)

    #expect(try await nobody.calendars() == [])
    let days = try await [
        MeetingDay(
            date, in: prague, events: nobody.events(touching: bounds, in: bothCalendars), choices: CalendarChoices([]),
        ),
        MeetingDay(date, in: prague, events: sampleEvents, choices: CalendarChoices([])),
        MeetingDay(date, in: prague, events: [], choices: bothCounted),
    ]
    for day in days {
        #expect(day.bounds == bounds)
        #expect(day.meetings == [])
        #expect(day.busy == [])
        #expect(day.freeGaps(from: bounds.start, to: bounds.end) == [bounds])
        for moment in [bounds.start, start, date, bounds.end - 1] {
            #expect(day.freeUntil(moment, from: bounds.start, to: bounds.end) == bounds.end)
        }
        #expect(day.freeGaps(from: start, to: end) == [stretch(start, end)])
        #expect(day.freeUntil(start, from: start, to: end) == end)
    }
}
