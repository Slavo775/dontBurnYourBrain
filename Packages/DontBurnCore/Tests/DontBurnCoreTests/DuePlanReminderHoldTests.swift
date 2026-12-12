@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #188: what holds a due block's reminders and its "due" in the menu
// bar once it was announced: a counted meeting that starts later, which
// holds them to its end, and a workspace that goes off, which gets none. On
// Monday 7 December 2026 in Prague, on the sample workspaces of ``Desk``,
// with Acme planned from 11:30 to 12:30 and announced at 11:30. Every title
// is invented.

/// The desk with Acme planned from 11:30 for 60 minutes.
private func acmeAtHalfPastEleven() throws -> Desk {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11, 30), 60)
    return desk
}

/// Today's plan at `now` on `day`, the day's meetings and Out of office as `day` reads them.
private func plan(_ desk: Desk, _ day: MeetingDay, at now: Date) throws -> DuePlan {
    try DuePlan(DayOff(day, in: desk.context, now: now, calendar: prague), in: desk.context, calendar: prague)
}

/// Monday with `events` in the desk's two calendars, those in `notGoing` marked "Not going".
private func markedMonday(
    _ desk: Desk, _ events: [CalendarEvent], notGoing: [CalendarEvent] = [],
) throws -> MeetingDay {
    let kept = try localCalendarContext()
    for meeting in notGoing {
        try Attendance.notGoing.apply(to: meeting, in: kept)
    }
    return try MeetingDay(
        monday(12), in: prague, events: events, choices: desk.calendars,
        skips: MeetingSkips(marksIn: kept, for: events, trackedIn: desk.context),
    )
}

/// The moments a reminder comes, on Prague's clock, with nothing running
/// and `setting`, as the countdown settles once a minute from 11:30 to
/// 12:35, each settle passing the one before.
private func reminderMoments(
    _ desk: Desk, _ day: MeetingDay, _ setting: AutoStart.Setting = .ask,
) throws -> [String] {
    var moments: [String] = []
    var then = monday(11, 30)
    for minute in 31 ... 95 {
        let now = monday(11, 0).addingTimeInterval(TimeInterval(minute) * 60)
        if try !autoRule(setting).reminders(in: plan(desk, day, at: now), since: then).isEmpty {
            moments.append(clockLine(now))
        }
        then = now
    }
    return moments
}

/// The workspace the menu bar shows as due at `now`, or `nil`.
private func shownDue(_ desk: Desk, _ day: MeetingDay, at now: Date) throws -> String? {
    try plan(desk, day, at: now).remindedBlock(timer: .idle, skipped: [])?.workspace?.name
}

/// When the next reminder comes after `now`, on Prague's clock, or `nil`.
private func nextReminder(_ desk: Desk, _ day: MeetingDay, at now: Date) throws -> String? {
    try plan(desk, day, at: now).nextReminder(timer: .idle, skipped: []).map(clockLine)
}

// MARK: - A meeting that starts after the announcement

@Test func `a meeting that starts later holds the reminders to its end, then the grid goes on`() throws {
    let desk = try acmeAtHalfPastEleven()
    let sync = try markedMonday(desk, [calendarEvent("Acme sync", monday(11, 45), monday(12, 15))])

    #expect(try reminderMoments(desk, sync) == ["11:40", "12:15", "12:20"])
    #expect(try nextReminder(desk, sync, at: monday(11, 40)) == "12:15")
    // The countdown reads the plan again at the meeting's end, also while it runs.
    #expect(try nextReminder(desk, sync, at: monday(12)) == "12:15")
    #expect(try nextReminder(desk, sync, at: monday(12, 15)) == "12:20")
    #expect(try nextReminder(desk, sync, at: monday(12, 20)) == nil)
}

@Test func `no due block shows in the menu bar while the meeting runs, and it shows again at its end`() throws {
    let desk = try acmeAtHalfPastEleven()
    let sync = try markedMonday(desk, [calendarEvent("Acme sync", monday(11, 45), monday(12, 15))])

    #expect(try shownDue(desk, sync, at: monday(11, 44)) == "Acme")
    for moment in [monday(11, 45), monday(11, 50), monday(12), local(12, 7, 12, 14, second: 59)] {
        #expect(try shownDue(desk, sync, at: moment) == nil, "\(clockLine(moment))")
    }
    #expect(try shownDue(desk, sync, at: monday(12, 15)) == "Acme")
}

@Test func `the reminder a meeting held is silent, and comes once after a sleep over the meeting`() throws {
    let desk = try acmeAtHalfPastEleven()
    let sync = try markedMonday(desk, [calendarEvent("Acme sync", monday(11, 45), monday(12, 15))])

    #expect(try !plan(desk, sync, at: monday(12, 15)).isAnnounced(since: monday(12, 14)))
    #expect(try plan(desk, sync, at: monday(12, 17))
        .reminders(since: monday(11, 42), timer: .idle, skipped: []).count == 1)
}

@Test func `meetings that touch or overlap hold the reminders once, to the end of them all`() throws {
    let desk = try acmeAtHalfPastEleven()
    let touching = try markedMonday(desk, [
        calendarEvent("Acme sync", monday(11, 45), monday(12)),
        calendarEvent("Globex review", monday(12), monday(12, 15), in: globexProjects),
    ])
    let overlapping = try markedMonday(desk, [
        calendarEvent("Acme sync", monday(11, 45), monday(12, 5)),
        calendarEvent("Acme review", monday(12), monday(12, 15)),
    ])

    #expect(try reminderMoments(desk, touching) == ["11:40", "12:15", "12:20"])
    #expect(try reminderMoments(desk, overlapping) == ["11:40", "12:15", "12:20"])
}

@Test func `a meeting marked Not going holds nothing`() throws {
    let desk = try acmeAtHalfPastEleven()
    let sync = calendarEvent("Acme sync", monday(11, 45), monday(12, 15))
    let skipped = try markedMonday(desk, [sync], notGoing: [sync])

    #expect(try reminderMoments(desk, skipped) == ["11:40", "11:50", "12:00", "12:10", "12:20"])
    #expect(try shownDue(desk, skipped, at: monday(12)) == "Acme")
}

@Test func `a meeting that starts on a moment holds it, and the grid goes on after the held one`() throws {
    let desk = try acmeAtHalfPastEleven()
    let call = try markedMonday(desk, [calendarEvent("Acme call", monday(11, 50), monday(12, 5))])

    #expect(try reminderMoments(desk, call) == ["11:40", "12:05", "12:10", "12:20"])
}

@Test func `a meeting that holds no moment gives none at its end, and hides the due block while it runs`() throws {
    let desk = try acmeAtHalfPastEleven()
    let chat = try markedMonday(desk, [calendarEvent("Acme chat", monday(11, 41), monday(11, 49))])

    #expect(try reminderMoments(desk, chat) == ["11:40", "11:50", "12:00", "12:10", "12:20"])
    #expect(try shownDue(desk, chat, at: monday(11, 45)) == nil)
    #expect(try shownDue(desk, chat, at: monday(11, 49)) == "Acme")
}

@Test func `a meeting that runs to the block's end holds every reminder left, and none comes after it`() throws {
    let desk = try acmeAtHalfPastEleven()
    let workshop = try markedMonday(desk, [calendarEvent("Acme workshop", monday(12, 5), monday(12, 45))])

    #expect(try reminderMoments(desk, workshop) == ["11:40", "11:50", "12:00"])
    #expect(try nextReminder(desk, workshop, at: monday(12, 1)) == nil)
    #expect(try shownDue(desk, workshop, at: monday(12, 10)) == nil)
}

// MARK: - A workspace that goes off after the announcement

@Test(arguments: [AutoStart.Setting.ask, .whenBlockEnds, .atTheirTime])
func `a workspace that goes off after the announcement gets no reminder and is not shown as due`(
    setting: AutoStart.Setting,
) throws {
    let desk = try acmeAtHalfPastEleven()
    let off = try markedMonday(desk, [outOfOffice(monday(11, 35), monday(13))])

    #expect(try shownDue(desk, off, at: monday(11, 34)) == "Acme")
    #expect(try reminderMoments(desk, off, setting).isEmpty)
    let atTwenty = try plan(desk, off, at: monday(11, 40))
    #expect(atTwenty.remindedBlock(timer: .idle, skipped: []) == nil)
    #expect(atTwenty.nextReminder(timer: .idle, skipped: []) == nil)
    #expect(autoRule(setting).reminders(in: atTwenty, since: monday(11, 35)).isEmpty)
    // Nor does it start by itself: only the app can confirm working anyway.
    #expect(autoRule(setting).decision(in: atTwenty) == .none)
}

@Test func `once the workspace's Out of office ends, the grid picks up with no extra reminder`() throws {
    let desk = try acmeAtHalfPastEleven()
    let off = try markedMonday(desk, [outOfOffice(monday(11, 35), monday(11, 55))])

    #expect(try reminderMoments(desk, off) == ["12:00", "12:10", "12:20"])
    #expect(try shownDue(desk, off, at: monday(11, 45)) == nil)
    #expect(try shownDue(desk, off, at: monday(11, 55)) == "Acme")
}

@Test func `an Out of office later today, or of another workspace, holds nothing now`() throws {
    let desk = try acmeAtHalfPastEleven()
    let later = try markedMonday(desk, [outOfOffice(monday(14), monday(15))])
    let globex = try markedMonday(desk, [outOfOffice(monday(11, 35), monday(13), in: globexProjects)])

    #expect(try reminderMoments(desk, later) == ["11:40", "11:50", "12:00", "12:10", "12:20"])
    #expect(try reminderMoments(desk, globex) == ["11:40", "11:50", "12:00", "12:10", "12:20"])
    #expect(try shownDue(desk, globex, at: monday(11, 40)) == "Acme")
}
