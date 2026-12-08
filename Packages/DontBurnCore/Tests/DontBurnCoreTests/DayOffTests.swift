@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #131: today's time off as the app shows it, read on Monday 7 December
// 2026 at 10:30 in Prague, on the sample workspaces of ``Desk``: how each
// workspace is off, when the day is quiet, what working anyway marks, the
// command bar's `off`, what a command from outside refuses, and the menu
// bar's Off. The working hours are the owner's fixed 9:00 to 17:00.

/// 10:30 on Monday, the moment each day off is read at unless a test says otherwise.
let halfPastTen = monday(10, 30)

/// Today's time off at `now`, with `events` in the desk's two calendars.
func dayOff(_ desk: Desk, _ events: [CalendarEvent] = [], at now: Date = halfPastTen) throws -> DayOff {
    try DayOff(desk.day(events, on: now), in: desk.context, now: now, calendar: prague)
}

/// Globex's Out of office over the whole of Monday.
let globexAllDay = outOfOffice(monday(0), local(12, 8), in: globexProjects, key: "globex", isAllDay: true)

/// Acme's Out of office over the whole of Monday.
let acmeAllDay = outOfOffice(monday(0), local(12, 8), key: "acme", isAllDay: true)

/// Nothing running, as the timer reads it.
private let idle = TimerStatus(state: .idle, plannedEnd: nil, blockTimeLeft: nil, breakTimeLeft: nil)

extension Desk {
    /// The three sample workspaces, in their order.
    var workspaces: [Workspace] {
        [acme, globex, personal]
    }
}

/// Each band as `workspace how`, `every` for every workspace.
private func bandLines(_ bands: [DayOff.Band]) -> [String] {
    bands.map { "\($0.workspace?.name ?? "every") \($0.off)" }
}

// MARK: - Nothing off

@Test func `with no time off nothing is off, the day is not quiet, and today's meetings stay as they are`() throws {
    let desk = try Desk()
    let review = calendarEvent("Acme design review", monday(10), monday(11))
    let sync = calendarEvent("Globex sync", monday(14), monday(15), in: globexProjects)
    let off = try dayOff(desk, [review, sync])

    #expect(!off.isQuiet)
    #expect(off.timeOff?.marks == [])
    #expect(([nil] + desk.workspaces.map(\.id)).allSatisfy { off.off($0) == nil })
    #expect(off.bands(of: desk.workspaces).isEmpty)
    #expect(off.meetings?.meetings == [review, sync])
    #expect(off.marksWorkedAnyway(byStarting: desk.globex.id).isEmpty)
    #expect(off.marksWorkedAnyway(for: nil).isEmpty)
    #expect(off.timeOff?.notes().isEmpty == true)
    #expect(off.dayOffResult(for: nil) == BarResult(.takeDayOff(nil)))
    #expect(off.dayOffResult(for: desk.globex) == BarResult(.takeDayOff(desk.globex)))
    let label = MenuBarLabel(status: idle, workspace: nil, untrackedSince: monday(9), at: halfPastTen)
    #expect(MenuBarLabel(
        status: idle, workspace: nil, untrackedSince: monday(9), at: halfPastTen, isDayOff: off.isQuiet,
    ) == label)
    #expect(label != .dayOff)
}

@Test func `with no store, and with a day read before midnight, nothing is off`() throws {
    let none = DayOff()
    #expect(!none.isQuiet)
    #expect(none.off(nil) == nil)
    #expect(none.meetings == nil)
    #expect(none.bands(of: []).isEmpty)

    let desk = try Desk()
    let sunday = desk.day([outOfOffice(local(12, 6), monday(0), in: globexProjects)], on: local(12, 6, 12))
    let stale = try DayOff(sunday, in: desk.context, now: halfPastTen, calendar: prague)
    #expect(stale.off(desk.globex.id) == nil)
    #expect(stale.meetings == nil)
    #expect(!stale.isQuiet)
}

// MARK: - How a workspace is off

@Test func `a workspace is off all day, until an hour, for the rest of the day, or from later today`() throws {
    let desk = try Desk()

    #expect(try dayOff(desk, [globexAllDay]).off(desk.globex.id) == .allDay)
    #expect(try dayOff(desk, [outOfOffice(monday(8), monday(18))]).off(desk.acme.id) == .allDay)
    #expect(try dayOff(desk, [outOfOffice(monday(9), monday(13))]).off(desk.acme.id) == .until(monday(13)))
    #expect(try dayOff(desk, [outOfOffice(monday(10), local(12, 8, 12))]).off(desk.acme.id) == .restOfDay)
    #expect(try dayOff(desk, [outOfOffice(monday(14), monday(15))]).off(desk.acme.id) == .from(monday(14)))
    // Entries that touch make one stretch, and one that ended leaves nothing off.
    let touching = [outOfOffice(monday(9), monday(11), key: "a"), outOfOffice(monday(11), monday(13), key: "b")]
    #expect(try dayOff(desk, touching).off(desk.acme.id) == .until(monday(13)))
    #expect(try dayOff(desk, [outOfOffice(monday(9), monday(10))]).off(desk.acme.id) == nil)
    // Off all day reads so before 9:00 too, and a part-day entry not yet.
    #expect(try dayOff(desk, [globexAllDay], at: monday(7)).off(desk.globex.id) == .allDay)
    #expect(try dayOff(desk, [outOfOffice(monday(9), monday(13))], at: monday(7)).off(desk.acme.id)
        == .from(monday(9)))
}

@Test func `a start asks first while its workspace is off all day or off now, never for time off later`() {
    #expect(WorkspaceOff.allDay.asksBeforeStart)
    #expect(WorkspaceOff.until(monday(13)).asksBeforeStart)
    #expect(WorkspaceOff.restOfDay.asksBeforeStart)
    #expect(!WorkspaceOff.from(monday(14)).asksBeforeStart)
}

@Test func `a day off by hand for every workspace makes each workspace and the day off all day`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: nil)
    let off = try dayOff(desk, [calendarEvent("Acme weekly", monday(11), monday(12))])

    #expect(([nil] + desk.workspaces.map(\.id)).allSatisfy { off.off($0) == .allDay })
    #expect(off.isQuiet)
    #expect(off.meetings?.meetings == [])
    // One band says it, not one per workspace.
    #expect(bandLines(off.bands(of: desk.workspaces)) == ["every allDay"])
}

// MARK: - The quiet day

@Test func `the day is quiet only while every workspace with something planned is off all day`() throws {
    let desk = try Desk()
    let acmeWeekly = calendarEvent("Acme weekly", monday(11), monday(12))

    // Acme has its calendar, so Globex alone off leaves the day as it is.
    let globexOnly = try dayOff(desk, [globexAllDay, acmeWeekly])
    #expect(!globexOnly.isQuiet)
    #expect(bandLines(globexOnly.bands(of: desk.workspaces)) == ["Globex allDay"])
    #expect(globexOnly.meetings?.meetings == [acmeWeekly])

    // Part of the day off never makes it quiet.
    #expect(try !dayOff(desk, [acmeAllDay, outOfOffice(monday(9), monday(13), in: globexProjects)]).isQuiet)

    // Both calendars' workspaces off, and Personal, with nothing planned, as it is.
    #expect(try dayOff(desk, [acmeAllDay, globexAllDay, acmeWeekly]).isQuiet)
}

@Test func `the menu bar says Off only while nothing runs on a quiet day`() {
    let acme = Workspace(name: "Acme", color: .teal)
    let since = monday(9)
    #expect(MenuBarLabel(status: idle, workspace: nil, untrackedSince: since, at: halfPastTen, isDayOff: true)
        == .dayOff)
    for status in [
        TimerStatus(state: .working, plannedEnd: nil, blockTimeLeft: 3600, breakTimeLeft: nil),
        TimerStatus(state: .paused, plannedEnd: nil, blockTimeLeft: 3600, breakTimeLeft: nil),
        TimerStatus(state: .onBreak, plannedEnd: nil, blockTimeLeft: 3600, breakTimeLeft: 300),
        TimerStatus(state: .idleBreak, plannedEnd: nil, blockTimeLeft: nil, breakTimeLeft: 300),
    ] {
        let label = MenuBarLabel(status: status, workspace: acme, untrackedSince: since, at: halfPastTen)
        #expect(label != .dayOff, "\(status.state)")
        #expect(MenuBarLabel(status: status, workspace: acme, untrackedSince: since, at: halfPastTen, isDayOff: true)
            == label, "\(status.state)")
    }
}

// MARK: - Working anyway

@Test func `worked anyway, a workspace is off no longer for the rest of the day, and the mark stays`() throws {
    let desk = try Desk()
    let acmeWeekly = calendarEvent("Acme weekly", monday(11), monday(12))
    let events = [acmeAllDay, globexAllDay, acmeWeekly]
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: desk.personal)
    let before = try dayOff(desk, events)
    #expect(before.isQuiet)
    #expect(before.meetings?.meetings == [])

    let marks = before.marksWorkedAnyway(byStarting: desk.acme.id)
    #expect(marks.map(\.workspaceID) == [desk.acme.id])
    for mark in marks {
        try desk.timeOff.markWorkedAnyway(mark)
    }
    let after = try dayOff(desk, events)

    #expect(!after.isQuiet)
    #expect(after.off(desk.acme.id) == nil)
    #expect(after.off(desk.globex.id) == .allDay)
    #expect(bandLines(after.bands(of: desk.workspaces)) == ["Globex allDay", "Personal allDay"])
    #expect(after.meetings?.meetings == [acmeWeekly])
    #expect(after.marksWorkedAnyway(byStarting: desk.acme.id).isEmpty)
    // History still has all three, Acme's worked anyway.
    let notes = try #require(after.timeOff?.notes())
    #expect(Dictionary(uniqueKeysWithValues: notes.map { ($0.workspaceID, $0.isWorkedAnyway) })
        == [desk.acme.id: true, desk.globex.id: false, desk.personal.id: false])
    // The day off by hand can still be taken back.
    #expect(after.dayOffResult(for: desk.personal) == BarResult(.takeBackDayOff(desk.personal)))
}

@Test func `starting anyway while off all day marks every mark that takes it, a day off for all too`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: nil)
    let off = try dayOff(desk, [globexAllDay])

    let marks = off.marksWorkedAnyway(byStarting: desk.globex.id)
    #expect(Set(marks.map(\.workspaceID)) == [nil, desk.globex.id])
    for mark in marks {
        try desk.timeOff.markWorkedAnyway(mark)
    }
    let after = try dayOff(desk, [globexAllDay])
    #expect(!after.isQuiet)
    #expect(([nil] + desk.workspaces.map(\.id)).allSatisfy { after.off($0) == nil })
}

@Test func `starting anyway while off now marks the time off not yet over, later today too, never what ended`() throws {
    let desk = try Desk()
    let events = [
        outOfOffice(monday(7), monday(8), key: "early"),
        outOfOffice(monday(9), monday(11), key: "morning"),
        outOfOffice(monday(14), monday(16), key: "later"),
    ]
    let off = try dayOff(desk, events)

    #expect(off.off(desk.acme.id) == .until(monday(11)))
    let marks = off.marksWorkedAnyway(byStarting: desk.acme.id)
    #expect(marks.map(\.calendarEventKey) == ["morning", "later"])
    #expect(off.marksWorkedAnyway(byStarting: desk.globex.id).isEmpty)
    for mark in marks {
        try desk.timeOff.markWorkedAnyway(mark)
    }
    // Nothing makes Acme off again that day, and the time off that ended stays as it was.
    #expect(try dayOff(desk, events).off(desk.acme.id) == nil)
    #expect(try dayOff(desk, events, at: monday(15)).off(desk.acme.id) == nil)
    #expect(try desk.offDay(events, on: halfPastTen).marks.map { "\($0.calendarEventKey ?? "-") \($0.isWorkedAnyway)" }
        == ["early false", "morning true", "later true"])

    // Off only later today, a start does not ask, so it marks nothing.
    let fresh = try Desk()
    let afternoon = try dayOff(fresh, events, at: monday(12))
    #expect(afternoon.off(fresh.acme.id) == .from(monday(14)))
    #expect(afternoon.marksWorkedAnyway(byStarting: fresh.acme.id).isEmpty)
}

@Test func `work anyway marks the band's own time off and never starts anything`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: nil)
    let off = try dayOff(desk, [globexAllDay])

    #expect(off.marksWorkedAnyway(for: desk.globex.id).map(\.calendarEventKey) == ["globex"])
    #expect(off.marksWorkedAnyway(for: nil).map(\.source) == [.manual])
    #expect(off.marksWorkedAnyway(for: desk.acme.id).isEmpty)
    for mark in off.marksWorkedAnyway(for: desk.globex.id) {
        try desk.timeOff.markWorkedAnyway(mark)
    }

    #expect(try desk.engine.settle(at: halfPastTen).state == .idle)
    #expect(try blocks(desk.context).isEmpty)
    #expect(try entries(desk.context).isEmpty)
    // Every workspace is still off by hand.
    #expect(try dayOff(desk, [globexAllDay]).isQuiet)
}

// MARK: - Taking a day off by hand

@Test func `off takes a day off, takes back one by hand, and refuses what a calendar or a day for all holds`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: desk.acme)
    let off = try dayOff(desk, [globexAllDay, outOfOffice(monday(9), monday(13), in: acmeTeam)])

    #expect(off.dayOffResult(for: desk.acme) == BarResult(.takeBackDayOff(desk.acme)))
    #expect(off.dayOffResult(for: desk.globex) == BarResult(.takeBackDayOff(desk.globex), refusal: .offInCalendar))
    #expect(off.dayOffResult(for: desk.personal) == BarResult(.takeDayOff(desk.personal)))
    #expect(off.dayOffResult(for: nil) == BarResult(.takeDayOff(nil)))

    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: nil)
    let everyone = try dayOff(desk, [globexAllDay])
    #expect(everyone.dayOffResult(for: nil) == BarResult(.takeBackDayOff(nil)))
    #expect(everyone.dayOffResult(for: desk.acme) == BarResult(.takeBackDayOff(desk.acme)))
    #expect(everyone.dayOffResult(for: desk.personal)
        == BarResult(.takeBackDayOff(desk.personal), refusal: .offForEveryWorkspace))
}

@Test func `a part-day Out of office can still be added to with a day off by hand`() throws {
    let desk = try Desk()
    let off = try dayOff(desk, [outOfOffice(monday(9), monday(13), in: globexProjects)])

    #expect(off.dayOffResult(for: desk.globex) == BarResult(.takeDayOff(desk.globex)))
}

@Test func `the whole word off gives the day off for all, and off with a name's beginning one row per workspace`() {
    let acme = Workspace(name: "Acme", color: .teal)
    let globex = Workspace(name: "Globex  Research", color: .indigo, sortOrder: 1)
    let gone = Workspace(name: "Globetrotter", color: .ochre, sortOrder: 2)
    gone.isArchived = true
    let workspaces = [acme, globex, gone]
    func rows(_ text: String) -> [BarResult] {
        BarCommand.dayOffResults(for: text, in: workspaces, dayOff: DayOff())
    }

    for text in ["off", "OFF", "  Off  "] {
        #expect(rows(text) == [BarResult(.takeDayOff(nil))], "\(text)")
    }
    #expect(rows("off a") == [BarResult(.takeDayOff(acme))])
    #expect(rows("off GLO") == [BarResult(.takeDayOff(globex))])
    #expect(rows("off globex research") == [BarResult(.takeDayOff(globex))])
    for text in ["", "of", "o", "offf", "office", "off-acme", "take off", "acme off", "off x", "off globetrotter"] {
        #expect(rows(text).isEmpty, "\(text)")
    }
}

@Test func `off reads today's time off: taking back by hand, and refusing what the calendar holds`() throws {
    let desk = try Desk()
    try desk.timeOff.takeDayOff(halfPastTen, in: prague, for: desk.personal)
    let off = try dayOff(desk, [globexAllDay])

    #expect(BarCommand.dayOffResults(for: "off p", in: desk.workspaces, dayOff: off)
        == [BarResult(.takeBackDayOff(desk.personal))])
    #expect(BarCommand.dayOffResults(for: "off g", in: desk.workspaces, dayOff: off)
        == [BarResult(.takeBackDayOff(desk.globex), refusal: .offInCalendar)])
    #expect(BarCommand.dayOffResults(for: "off", in: desk.workspaces, dayOff: off) == [BarResult(.takeDayOff(nil))])
}

// MARK: - Starting a workspace that is off

@Test func `the bar's start of a workspace that is off asks first, and the start without its issue too`() throws {
    let desk = try Desk()
    let off = try dayOff(desk, [globexAllDay, outOfOffice(monday(14), monday(15))])
    func results(_ command: BarCommand, with dayOff: DayOff? = off) -> [BarResult] {
        command.results(in: .idle, dueBreakMinutes: nil, lastBreakMinutes: 15, dayOff: dayOff)
    }

    #expect(results(.start(desk.globex, minutes: nil))
        == [BarResult(.start(desk.globex, minutes: 45), timeOff: .allDay)])
    #expect(results(.start(desk.globex, minutes: 30), with: nil) == [BarResult(.start(desk.globex, minutes: 30))])
    // Acme is off only later today, so its start does not ask.
    #expect(results(.start(desk.acme, minutes: nil)) == [BarResult(.start(desk.acme, minutes: 60))])
    let issue = BarIssue.refused(.noProject(prefix: "GLX"))
    #expect(results(.start(desk.globex, minutes: nil, issue: issue)) == [
        BarResult(.start(desk.globex, minutes: 45, issue: issue), refusal: issue.refusal, timeOff: .allDay),
        BarResult(.startWithoutIssue(desk.globex, minutes: 45), timeOff: .allDay),
    ])
}

@Test func `a command from outside never takes a day off, and refuses a start of a workspace that is off`() throws {
    let desk = try Desk()
    let acmeWeekly = calendarEvent("Acme weekly", monday(11), monday(12))
    let off = try dayOff(desk, [globexAllDay, outOfOffice(monday(9), monday(13)), acmeWeekly])
    func action(_ text: String) throws(OutsideRefusal) -> BarAction {
        try OutsideCommand.action(
            for: text, in: .idle, workspaces: desk.workspaces, dueBreakMinutes: nil, lastBreakMinutes: 15, dayOff: off,
        )
    }

    #expect(throws: OutsideRefusal.outOfOffice(workspace: "Globex", isAllDay: true)) { try action("globex") }
    #expect(throws: OutsideRefusal.outOfOffice(workspace: "Globex", isAllDay: true)) { try action("glo 30m") }
    #expect(throws: OutsideRefusal.outOfOffice(workspace: "Acme", isAllDay: false)) { try action("acme 2h") }
    #expect(try action("personal") == .start(desk.personal, minutes: 25))
    for text in ["off", "off globex", "off acme"] {
        #expect(throws: OutsideRefusal.noMatch, "\(text)") { try action(text) }
    }
    #expect(!OutsideCommand.isAllowed(.takeDayOff(nil)))
    #expect(!OutsideCommand.isAllowed(.takeDayOff(desk.globex)))
    #expect(!OutsideCommand.isAllowed(.takeBackDayOff(nil)))
    #expect(!OutsideCommand.isAllowed(.takeBackDayOff(desk.acme)))
    #expect(OutsideRefusal.outOfOffice(workspace: "Globex", isAllDay: true).text
        == "Globex is out of office all day. Start it in the app to work anyway.")
    #expect(OutsideRefusal.outOfOffice(workspace: "Acme", isAllDay: false).text
        == "Acme is out of office now. Start it in the app to work anyway.")
}
