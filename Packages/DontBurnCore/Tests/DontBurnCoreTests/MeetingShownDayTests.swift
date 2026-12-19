@testable import DontBurnCore
import Foundation
import Testing

// Card #216: the day the meeting form names before a meeting's time, read
// at Monday 12 January 2026, 9:41:30 in Prague, the Dev build's fixed time,
// unless a test says otherwise.

/// Monday 12 January 2026, 9:41:30 in Prague.
private let now = local(1, 12, 9, 41, second: 30)

/// Gregorian in UTC, an hour behind Prague in January.
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

@Test func `a meeting of today names no day, early or late in the day`() {
    let meetings = [
        calendarEvent("Acme early sync", local(1, 12, 0, 15), local(1, 12, 0, 45)),
        calendarEvent("Acme weekly", local(1, 12, 9, 30), local(1, 12, 10)),
        calendarEvent("Globex late call", local(1, 12, 23), local(1, 12, 23, 59), in: globexProjects),
    ]

    for meeting in meetings {
        #expect(meeting.shownDay(at: now, in: prague) == nil)
        #expect(meeting.shownDay(at: local(1, 12), in: prague) == nil)
        #expect(meeting.shownDay(at: local(1, 12, 23, 59, second: 59), in: prague) == nil)
    }
}

@Test func `yesterday's sample Acme weekly is named by its start`() throws {
    let sunday = SampleData.meetings(on: local(1, 11, 12), in: prague)
    let weekly = try #require(sunday.first { $0.title == "Acme weekly" })

    #expect(weekly.start == local(1, 11, 9, 30))
    #expect(weekly.shownDay(at: now, in: prague) == local(1, 11, 9, 30))
}

@Test func `a meeting of a later day is named by its start`() {
    let tomorrow = calendarEvent("Acme weekly", local(1, 13, 9, 30), local(1, 13, 10))
    let nextWeek = calendarEvent("Globex planning", local(1, 19, 10), local(1, 19, 11), in: globexProjects)

    #expect(tomorrow.shownDay(at: now, in: prague) == local(1, 13, 9, 30))
    #expect(nextWeek.shownDay(at: now, in: prague) == local(1, 19, 10))
}

@Test func `a meeting that crosses midnight is named by the day it starts on`() {
    let fromYesterday = calendarEvent("Globex release", local(1, 11, 23, 30), local(1, 12, 0, 30), in: globexProjects)
    let intoTomorrow = calendarEvent("Globex release", local(1, 12, 23, 30), local(1, 13, 0, 30), in: globexProjects)

    #expect(fromYesterday.shownDay(at: now, in: prague) == local(1, 11, 23, 30))
    #expect(fromYesterday.shownDay(at: local(1, 12, 0, 10), in: prague) == local(1, 11, 23, 30))
    #expect(intoTomorrow.shownDay(at: now, in: prague) == nil)
    #expect(intoTomorrow.shownDay(at: local(1, 12, 23, 45), in: prague) == nil)
    #expect(intoTomorrow.shownDay(at: local(1, 13, 0, 10), in: prague) == local(1, 12, 23, 30))
}

@Test func `today starts at its first midnight, included, and the second before it is yesterday`() {
    let atMidnight = calendarEvent("Acme night check", local(1, 12), local(1, 12, 0, 30))
    let aSecondBefore = calendarEvent("Acme night check", local(1, 12) - 1, local(1, 12, 0, 30))

    #expect(atMidnight.shownDay(at: now, in: prague) == nil)
    #expect(aSecondBefore.shownDay(at: now, in: prague) == local(1, 12) - 1)
}

@Test func `whether a meeting is of today is read in the calendar passed in, never in the Mac's`() {
    // 0:30 on Monday in Prague is 23:30 on Sunday in UTC.
    let earlyMonday = calendarEvent("Acme early sync", local(1, 12, 0, 30), local(1, 12, 1))
    // 23:30 on Sunday in Prague is 22:30 on Sunday in UTC, and 0:30 on Monday
    // in Prague is still Sunday there.
    let lateSunday = calendarEvent("Globex late call", local(1, 11, 23, 30), local(1, 11, 23, 50), in: globexProjects)
    let mondayAfterMidnight = local(1, 12, 0, 30, second: 30)

    #expect(earlyMonday.shownDay(at: now, in: prague) == nil)
    #expect(earlyMonday.shownDay(at: now, in: utc) == local(1, 12, 0, 30))
    #expect(lateSunday.shownDay(at: mondayAfterMidnight, in: prague) == local(1, 11, 23, 30))
    #expect(lateSunday.shownDay(at: mondayAfterMidnight, in: utc) == nil)
}
