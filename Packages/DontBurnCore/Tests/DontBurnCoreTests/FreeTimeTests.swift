@testable import DontBurnCore
import Foundation
import Testing

// Card #128: how long the user is free, the next meeting, and the meeting a
// new block runs into, read from one day's meetings in Prague.

/// Acme weekly from 9:30 to 10:00, Globex planning from 10:00 to 11:00, and
/// Acme design review from 10:30 to 11:30, on Monday.
private let threeMeetings = [
    calendarEvent("Acme weekly", monday(9, 30), monday(10)),
    calendarEvent("Globex planning", monday(10), monday(11), in: globexProjects),
    calendarEvent("Acme design review", monday(10, 30), monday(11, 30)),
]

// MARK: - Free time

@Test func `free time runs until the next meeting, and for the rest of the day once none is left`() {
    let day = meetingDay([
        calendarEvent("Acme weekly", monday(9, 30), monday(10)),
        calendarEvent("Globex review", monday(14), monday(15), in: globexProjects),
    ])

    #expect(day.freeTime(at: monday(0)) == .until(monday(9, 30)))
    #expect(day.freeTime(at: monday(9, 29)) == .until(monday(9, 30)))
    #expect(day.freeTime(at: monday(10)) == .until(monday(14)))
    #expect(day.freeTime(at: monday(15)) == .restOfDay)
    #expect(day.freeTime(at: monday(23, 59)) == .restOfDay)
    #expect(meetingDay([]).freeTime(at: monday(12)) == .restOfDay)
}

@Test func `there is no free time during a meeting, from its first moment, or outside the day`() {
    let day = meetingDay([calendarEvent("Acme weekly", monday(9, 30), monday(10))])
    let bounds = MeetingDay.bounds(ofDayContaining: monday(12), in: prague)

    #expect(day.freeTime(at: monday(9, 30)) == nil)
    #expect(day.freeTime(at: monday(9, 59)) == nil)
    #expect(day.freeTime(at: bounds.end) == nil)
    #expect(day.freeTime(at: local(12, 8, 9)) == nil)
    #expect(day.freeTime(at: bounds.start.addingTimeInterval(-1)) == nil)
}

@Test func `before two meetings back to back free time names the first, and it shows again only once both are over`() {
    let day = meetingDay([
        calendarEvent("Acme weekly", monday(9, 30), monday(10)),
        calendarEvent("Globex planning", monday(10), monday(10, 30), in: globexProjects),
    ])

    #expect(day.freeTime(at: monday(9)) == .until(monday(9, 30)))
    for moment in [monday(9, 30), monday(9, 59), monday(10), monday(10, 15), monday(10, 29)] {
        #expect(day.freeTime(at: moment) == nil)
    }
    #expect(day.freeTime(at: monday(10, 30)) == .restOfDay)
}

@Test func `a meeting across midnight ends the free time before it, and frees the next day only once it is over`() {
    let late = calendarEvent("Globex release", monday(23, 30), local(12, 8, 0, 30), in: globexProjects)
    let mondays = meetingDay([late])
    let tuesdays = meetingDay([late], on: local(12, 8, 12))

    #expect(mondays.freeTime(at: monday(22)) == .until(monday(23, 30)))
    #expect(mondays.freeTime(at: monday(23, 45)) == nil)
    #expect(tuesdays.freeTime(at: local(12, 8, 0, 15)) == nil)
    #expect(tuesdays.freeTime(at: local(12, 8, 0, 30)) == .restOfDay)
}

@Test func `a meeting the next day leaves the evening free for the rest of the day`() {
    let tomorrow = calendarEvent("Acme breakfast", local(12, 8), local(12, 8, 0, 30))

    #expect(meetingDay([tomorrow]).freeTime(at: monday(22)) == .restOfDay)
}

// MARK: - The next meeting

@Test func `the next meeting is the first to start after the moment, never one under way or starting then`() {
    let day = meetingDay(threeMeetings)

    #expect(day.nextMeeting(after: monday(9))?.title == "Acme weekly")
    #expect(day.nextMeeting(after: monday(9, 30))?.title == "Globex planning")
    #expect(day.nextMeeting(after: monday(9, 45))?.title == "Globex planning")
    #expect(day.nextMeeting(after: monday(10, 15))?.title == "Acme design review")
    #expect(day.nextMeeting(after: monday(10, 30)) == nil)
    #expect(day.nextMeeting(after: monday(12)) == nil)
    #expect(meetingDay([]).nextMeeting(after: monday(9)) == nil)
}

// MARK: - The meeting a block runs into

@Test func `a block that runs into a meeting names the first meeting that starts inside it`() {
    let day = meetingDay(threeMeetings)

    #expect(day.meeting(startingInBlockFrom: monday(9), minutes: 60)?.title == "Acme weekly")
    #expect(day.meeting(startingInBlockFrom: monday(9), minutes: 31)?.title == "Acme weekly")
    #expect(day.meeting(startingInBlockFrom: monday(9, 45), minutes: 30)?.title == "Globex planning")
}

@Test func `a meeting that starts as the block ends, or one under way or starting as it starts, is not run into`() {
    let day = meetingDay(threeMeetings)

    #expect(day.meeting(startingInBlockFrom: monday(9), minutes: 30) == nil)
    #expect(day.meeting(startingInBlockFrom: monday(9, 45), minutes: 15) == nil)
    #expect(day.meeting(startingInBlockFrom: monday(9, 30), minutes: 30) == nil)
    #expect(day.meeting(startingInBlockFrom: monday(9, 30), minutes: 31)?.title == "Globex planning")
    #expect(day.meeting(startingInBlockFrom: monday(12), minutes: 120) == nil)
}

@Test(arguments: [0, -30, Int.min])
func `a block of no minutes runs into no meeting`(minutes: Int) {
    #expect(meetingDay(threeMeetings).meeting(startingInBlockFrom: monday(9), minutes: minutes) == nil)
}

@Test func `a block past midnight is checked against this day's meetings only`() {
    let tomorrow = calendarEvent("Acme breakfast", local(12, 8, 0, 30), local(12, 8, 1))

    #expect(meetingDay([tomorrow]).meeting(startingInBlockFrom: monday(23, 30), minutes: 120) == nil)
}

// MARK: - The footer's meeting

@Test(arguments: [TimerState.working, .paused, .onBreak])
func `while a block runs the footer names the next meeting`(state: TimerState) {
    #expect(meetingDay(threeMeetings).footerMeeting(at: monday(9), while: state)?.title == "Acme weekly")
}

@Test(arguments: [TimerState.idle, .idleBreak])
func `while no block runs the footer names no meeting`(state: TimerState) {
    #expect(meetingDay(threeMeetings).footerMeeting(at: monday(9), while: state) == nil)
}

@Test func `the footer names no meeting when none is ahead, nor the one under way`() {
    let weekly = meetingDay([calendarEvent("Acme weekly", monday(9, 30), monday(10))])

    #expect(weekly.footerMeeting(at: monday(9, 45), while: .working) == nil)
    #expect(weekly.footerMeeting(at: monday(9, 30), while: .working) == nil)
    #expect(weekly.footerMeeting(at: monday(12), while: .paused) == nil)
    #expect(meetingDay([]).footerMeeting(at: monday(9), while: .onBreak) == nil)
}
