@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #187: when a planned item starts by itself with nothing running, see
// ``AutoStartFixture``: the settings, the user's presence, meetings, time off
// and untracked projects.

// MARK: - Ask

@Test func `with Ask nothing starts by itself, nothing waits, and every announcement is scheduled as today`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    try desk.add(desk.globex, monday(12), 45)
    let ask = autoRule(.ask, lastRun: ranOut(monday(11)))

    #expect(try decided(ask, desk, at: monday(11)) == "none")
    #expect(try decided(autoRule(.ask, presence: .away), desk, at: monday(11)) == "none")
    #expect(try decided(autoRule(.ask, lastRun: ranOut(monday(12))), desk, at: monday(12)) == "none")
    let plan = try autoPlan(desk, at: monday(9))
    let alerts = plan.alerts(notifying: .standard)
    #expect(alerts.count == 2)
    #expect(ask.scheduledAhead(alerts, runsOut: nil) == alerts)
    #expect(ask.scheduledAhead(alerts, runsOut: monday(12)) == alerts)
    #expect(!ask.startsAfterRunOut(at: monday(12), in: plan))
}

// MARK: - Nothing running, at the Mac

@Test
func `at their time a due block starts at its moment with nothing running, also when the refresh comes late`() throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 60)
    let rule = autoRule(.atTheirTime)

    #expect(try decided(rule, desk, at: monday(10, 59)) == "none")
    #expect(try decided(rule, desk, at: monday(11)) == "start Acme 11:00+60 at 11:00")
    #expect(try decided(rule, desk, at: monday(11) + 20) == "start Acme 11:00+60 at 11:00")
    // A block ended by hand before it was due does not keep it from starting at its time.
    #expect(try decided(autoRule(.atTheirTime, lastRun: endedByHand(monday(10, 30))), desk, at: monday(11))
        == "start Acme 11:00+60 at 11:00")

    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11))
    #expect(blockLine(acme) == "Acme 11:00+60")
    #expect(acme.state == .running)
    #expect(acme.keptPlan == stretch(monday(11), monday(12)))
    #expect(blockEntryLines(acme) == ["work 11:00–…"])
    #expect(undo.start == monday(11))
    #expect(undo.end == monday(12))
    #expect(undo.plannedEnd == monday(12))
    #expect(undo.closes == monday(11, 5))
}

@Test func `when the block before ends, nothing starts with nothing running or after an end by hand`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)

    #expect(try decided(autoRule(.whenBlockEnds), desk, at: monday(11)) == "none")
    #expect(try decided(autoRule(.whenBlockEnds, lastRun: endedByHand(monday(11))), desk, at: monday(11)) == "none")
    #expect(try decided(autoRule(.whenBlockEnds, lastRun: ranOut(monday(11))), desk, at: monday(11))
        == "start Acme 11:00+60 at 11:00 after run-out")
}

@Test
func `when the block before ends, only an item due at the run-out starts, at their time a later one too`() throws {
    let desk = try Desk()
    try desk.add(desk.globex, monday(12, 30), 30)

    #expect(try decided(autoRule(.whenBlockEnds, lastRun: ranOut(monday(12))), desk, at: monday(12, 30)) == "none")
    #expect(try decided(autoRule(.atTheirTime, lastRun: ranOut(monday(12))), desk, at: monday(12, 30))
        == "start Globex 12:30+30 at 12:30")
}

@Test func `a block due when the setting changes starts at the change, never before it`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)

    #expect(try decided(autoRule(.atTheirTime, since: monday(11, 30)), desk, at: monday(11, 30))
        == "start Acme 11:00+60 at 11:30")
}

@Test(arguments: startingSettings)
func `a skipped item never starts by itself, and another item due then still does`(setting: AutoStart.Setting) throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 60)
    // Overlapping, as sync can leave a plan.
    let lunch = try desk.storedBreak(monday(11, 30), 30)
    let lastRun = ranOut(monday(11, 30))

    #expect(try decided(autoRule(setting, lastRun: lastRun, skipped: [acme.id]), desk, at: monday(11, 30))
        == "start Lunch 11:30+30 at 11:30 after run-out")
    #expect(try decided(autoRule(setting, lastRun: lastRun, skipped: [acme.id, lunch.id]), desk, at: monday(11, 30))
        == "none")
    #expect(try decided(autoRule(.atTheirTime, skipped: [acme.id]), desk, at: monday(11, 10)) == "none")
}

// MARK: - Away

@Test(arguments: startingSettings)
func `away by idle, lock, sleep or a quit app, a block waits and starts at the return until its planned end`(
    setting: AutoStart.Setting,
) throws {
    let desk = try Desk()
    let acme = try desk.add(desk.acme, monday(11), 60)
    // Globex ran from 10:00 and ran out at 11:00, as "When the block before ends" needs.
    try desk.engine.start(desk.globex, minutes: 60, at: monday(10))
    #expect(try desk.engine.settle(at: monday(11)) == .idle)
    let lastRun = ranOut(monday(11))

    // Idle past the threshold, the screen locked, the Mac asleep and the app not running all read as away.
    let away = autoRule(setting, lastRun: lastRun, presence: .away)
    #expect(try decided(away, desk, at: monday(11)) == "wait Acme 11:00+60")
    #expect(try decided(away, desk, at: monday(11, 39)) == "wait Acme 11:00+60")
    // His first input, or the app's launch, is the return.
    let back = autoRule(setting, lastRun: lastRun, presence: .present(since: monday(11, 40)))
    #expect(try decided(back, desk, at: monday(11, 40)) == "start Acme 11:00+60 at 11:40")

    // Card #184: after a pause of more than 30 minutes it runs only until its planned end.
    let undo = try desk.engine.start(planned: acme, byPlanAt: monday(11, 40))
    #expect(blockLine(acme) == "Acme 11:40+20")
    #expect(blockEntryLines(acme) == ["work 11:40–…"])
    #expect(undo.end == monday(12))
    #expect(undo.plannedEnd == monday(12))
    // No time away is counted: nothing ran between 11:00 and 11:40.
    #expect(try entries(desk.context).count == 2)
}

@Test(arguments: startingSettings)
func `a return at or after the block's planned end starts nothing`(setting: AutoStart.Setting) throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let lastRun = ranOut(monday(11))

    #expect(try decided(autoRule(setting, lastRun: lastRun, presence: .present(since: monday(11, 59))), desk,
                        at: monday(11, 59)) == "start Acme 11:00+60 at 11:59")
    #expect(try decided(autoRule(setting, lastRun: lastRun, presence: .present(since: monday(12))), desk,
                        at: monday(12)) == "none")
    #expect(try decided(autoRule(setting, lastRun: lastRun, presence: .present(since: monday(12, 5))), desk,
                        at: monday(12, 5)) == "none")
}

// MARK: - What holds a start

@Test
func `a counted meeting holds the start until its end, and one covering the block to its end starts nothing`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let rule = autoRule(.atTheirTime)
    let standup = calendarEvent("Acme standup", monday(11), monday(11, 20))

    #expect(try decided(rule, desk, [standup], at: monday(11, 10)) == "none")
    #expect(try decided(rule, desk, [standup], at: monday(11, 20)) == "start Acme 11:00+60 at 11:20")

    // Back during a meeting that began after the block's moment: the start waits for its end.
    let review = calendarEvent("Acme review", monday(11, 20), monday(11, 40))
    let back = autoRule(.atTheirTime, presence: .present(since: monday(11, 25)))
    #expect(try decided(back, desk, [review], at: monday(11, 25)) == "held 11:40")
    #expect(try decided(back, desk, [review], at: monday(11, 40)) == "start Acme 11:00+60 at 11:40")
    // Meetings that touch hold it as one.
    let retro = calendarEvent("Acme retro", monday(11, 40), monday(11, 50))
    #expect(try decided(back, desk, [review, retro], at: monday(11, 25)) == "held 11:50")

    let workshop = calendarEvent("Acme workshop", monday(11), monday(12))
    #expect(try decided(rule, desk, [workshop], at: monday(11, 30)) == "none")
    #expect(try decided(rule, desk, [workshop], at: monday(12)) == "none")
}

@Test
func `when the block before runs out inside a counted meeting, the due block starts at the meeting's end`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let review = calendarEvent("Acme review", monday(11, 20), monday(11, 40))
    let rule = autoRule(.whenBlockEnds, lastRun: ranOut(monday(11, 30)))

    #expect(try decided(rule, desk, [review], at: monday(11, 30)) == "held 11:40")
    #expect(try decided(rule, desk, [review], at: monday(11, 40)) == "start Acme 11:00+60 at 11:40")
}

@Test func `without a calendar no meeting holds a start`() throws {
    let desk = try Desk()
    try desk.add(desk.acme, monday(11), 60)
    let noCalendar = try DayOff(nil, in: desk.context, now: monday(11), calendar: prague)
    let plan = try DuePlan(noCalendar, in: desk.context, calendar: prague)

    #expect(decisionLine(autoRule(.atTheirTime).decision(in: plan)) == "start Acme 11:00+60 at 11:00")
}

@Test(arguments: startingSettings)
func `a block whose workspace is off, on a day off, or whose project is untracked never starts and stays offered`(
    setting: AutoStart.Setting,
) throws {
    let issueDesk = try IssueDesk()
    let desk = issueDesk.desk
    let globex = try desk.add(desk.globex, monday(12), 45)
    // A project whose time is not tracked cannot be planned, so it stops being tracked afterwards.
    let mobile = try desk.planner.add(
        desk.acme, at: monday(13), minutes: 30, project: issueDesk.mobileApp, on: mondayMeetings, now: morning,
    )
    issueDesk.mobileApp.isTimeTracked = false
    try desk.context.save()

    let atNoon = autoRule(setting, lastRun: ranOut(monday(12)))
    #expect(try decided(atNoon, desk, [globexAllDay], at: monday(12)) == "none")
    #expect(try autoPlan(desk, [globexAllDay], at: monday(12)).offered === globex)
    #expect(try decided(atNoon, desk, at: monday(12)) == "start Globex 12:00+45 at 12:00 after run-out")

    let atOne = autoRule(setting, lastRun: ranOut(monday(13)))
    #expect(try decided(atOne, desk, at: monday(13)) == "none")
    #expect(try autoPlan(desk, at: monday(13)).offered === mobile)

    try desk.timeOff.takeDayOff(monday(9), in: prague, for: nil)
    #expect(try decided(atNoon, desk, at: monday(12)) == "none")
}
