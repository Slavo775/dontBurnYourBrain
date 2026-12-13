@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #185: a meeting marked "Not going", by its occurrence or its series,
// is free time. Read in Prague on Monday 7 December 2026 with the sample
// calendar, whose Acme weekly repeats, unless a test says otherwise. Every
// title is invented.

/// The sample meetings of the Prague day that holds `date`, both sample
/// calendars counted, with `skips` set apart.
private func sampleDay(_ date: Date, skips: MeetingSkips = MeetingSkips()) -> MeetingDay {
    MeetingDay(date, in: prague, events: SampleData.meetings(on: date, in: prague), choices: bothCounted, skips: skips)
}

/// The sample's repeating Acme weekly on the Prague day that holds `date`.
private func sampleWeekly(on date: Date) throws -> CalendarEvent {
    try #require(SampleData.meetings(on: date, in: prague).first { $0.title == "Acme weekly" })
}

/// The marks of `marks`, as `key` for an occurrence and `key*` for a series.
private func skips(_ marks: String...) -> MeetingSkips {
    MeetingSkips(marks.map { mark in
        mark.hasSuffix("*") ? SkippedMeeting(key: String(mark.dropLast()), isSeries: true)
            : SkippedMeeting(key: mark, isSeries: false)
    })
}

/// The titles of `events`, in order.
private func titles(_ events: [CalendarEvent]) -> [String] {
    events.map(\.title)
}

/// Each mark kept in `local`, as `key` for an occurrence and `key*` for a series, sorted.
private func storedMarks(_ local: ModelContext) throws -> [String] {
    try local.fetch(FetchDescriptor<SkippedMeeting>()).map { $0.key + ($0.isSeries ? "*" : "") }.sorted()
}

// MARK: - The sample's repeating meeting

@Test func `the sample weekly's key holds its occurrence's start, and its series key is every day's`() throws {
    let first = try sampleWeekly(on: monday(12))
    let next = try sampleWeekly(on: tuesday(12))
    let others = SampleData.meetings(on: monday(12), in: prague).filter { $0.title != "Acme weekly" }

    #expect(first.seriesKey == "sample-acme-weekly")
    #expect(next.seriesKey == "sample-acme-weekly")
    #expect(first.key == "sample-acme-weekly \(Int(monday(9, 30).timeIntervalSince1970))")
    #expect(next.key == "sample-acme-weekly \(Int(tuesday(9, 30).timeIntervalSince1970))")
    #expect(others.allSatisfy { $0.seriesKey == nil && $0.key == $0.id })
}

// MARK: - An occurrence and a series

@Test func `a mark on one occurrence makes it free time, and the next occurrence still counts`() throws {
    let marks = try skips(sampleWeekly(on: monday(12)).key)

    let marked = sampleDay(monday(12), skips: marks)
    let next = sampleDay(tuesday(12), skips: marks)

    #expect(titles(marked.skipped) == ["Acme weekly"])
    #expect(titles(marked.meetings) == ["Globex planning", "Acme design review"])
    #expect(marked.busy == [stretch(monday(10), monday(11, 30))])
    #expect(marked.freeUntil(monday(9, 30), from: monday(9), to: monday(17)) == monday(10))
    #expect(next.skipped.isEmpty)
    #expect(titles(next.meetings) == ["Acme weekly", "Globex planning", "Acme design review"])
    #expect(next.busy == [stretch(tuesday(9, 30), tuesday(11, 30))])
}

@Test func `a series mark skips every occurrence, past, today and later, and no meeting that does not repeat`() throws {
    let marks = try skips(#require(sampleWeekly(on: monday(12)).seriesKey) + "*")

    for date in [local(12, 6, 12), monday(12), tuesday(12), local(12, 21, 12)] {
        let day = sampleDay(date, skips: marks)
        #expect(titles(day.skipped) == ["Acme weekly"], "\(date)")
        #expect(titles(day.meetings) == ["Globex planning", "Acme design review"], "\(date)")
    }
}

@Test func `an occurrence mark never skips the series, and a series mark never skips a meeting by its key`() throws {
    let weekly = try sampleWeekly(on: monday(12))
    let series = try #require(weekly.seriesKey)
    // A one-off whose key happens to be the series key.
    let oneOff = CalendarEvent(
        id: series, calendarID: acmeTeam, title: "Acme retro", start: monday(14), end: monday(15),
    )
    let events = SampleData.meetings(on: monday(12), in: prague) + [oneOff]

    let byOccurrence = MeetingDay(monday(12), in: prague, events: events, choices: bothCounted, skips: skips(series))
    let seriesMark = skips(weekly.key + "*")
    let bySeries = MeetingDay(monday(12), in: prague, events: events, choices: bothCounted, skips: seriesMark)

    #expect(titles(byOccurrence.skipped) == ["Acme retro"])
    #expect(bySeries.skipped.isEmpty)
}

@Test func `a skipped meeting that moves keeps its mark, by its occurrence's start or a one-off's id`() throws {
    let weekly = try sampleWeekly(on: monday(12))
    let retro = calendarEvent("Acme retro", monday(15), monday(16))
    let marks = skips(weekly.key, retro.key)
    // The occurrence moved to the afternoon, the one-off to Tuesday; their keys stay.
    let movedWeekly = CalendarEvent(
        id: weekly.id, key: weekly.key, seriesKey: weekly.seriesKey, calendarID: acmeTeam, title: weekly.title,
        start: monday(13), end: monday(13, 30),
    )
    let movedRetro = calendarEvent("Acme retro", tuesday(9), tuesday(10))

    let first = MeetingDay(monday(12), in: prague, events: [movedWeekly], choices: bothCounted, skips: marks)
    let next = MeetingDay(tuesday(12), in: prague, events: [movedRetro], choices: bothCounted, skips: marks)

    #expect(titles(first.skipped) == ["Acme weekly"])
    #expect(first.busy.isEmpty)
    #expect(titles(next.skipped) == ["Acme retro"])
    #expect(next.busy.isEmpty)
}

@Test func `a skipped meeting that crosses midnight is free time on both days`() {
    let late = calendarEvent("Globex release", monday(23), tuesday(1), in: globexProjects)
    let marks = skips(late.key)

    for date in [monday(12), tuesday(12)] {
        let day = MeetingDay(date, in: prague, events: [late], choices: bothCounted, skips: marks)
        #expect(titles(day.skipped) == ["Globex release"])
        #expect(day.meetings.isEmpty)
        #expect(day.busy.isEmpty)
    }
}

// MARK: - Marks that do nothing

@Test func `a mark stays and does nothing once its meeting is deleted, declined or in a calendar not counted`() throws {
    let kept = try localCalendarContext()
    let weekly = calendarEvent("Acme weekly", monday(10), monday(11))
    try Attendance.notGoing.apply(to: weekly, in: kept)
    let marks = try MeetingSkips(marksIn: kept, for: [weekly], trackedIn: nil)
    let declined = calendarEvent("Acme weekly", monday(10), monday(11), answer: .declined)
    let globexOnly = counting((globexProjects, globexWorkspace))

    let deleted = MeetingDay(monday(12), in: prague, events: [], choices: bothCounted, skips: marks)
    let answered = MeetingDay(monday(12), in: prague, events: [declined], choices: bothCounted, skips: marks)
    let notCounted = MeetingDay(monday(12), in: prague, events: [weekly], choices: globexOnly, skips: marks)

    for day in [deleted, answered, notCounted] {
        #expect(day.meetings.isEmpty)
        #expect(day.skipped.isEmpty)
        #expect(day.busy.isEmpty)
    }
    #expect(try storedMarks(kept) == ["Acme weekly"])
}

@Test func `a meeting with no key is never skipped, and a mark with no key matches nothing`() {
    let keyless = CalendarEvent(id: "", calendarID: acmeTeam, title: "Acme sync", start: monday(10), end: monday(11))
    let marks = skips("", "*")

    let day = MeetingDay(monday(12), in: prague, events: [keyless], choices: bothCounted, skips: marks)

    #expect(!marks.isMarked(keyless))
    #expect(titles(day.meetings) == ["Acme sync"])
    #expect(day.skipped.isEmpty)
}

// MARK: - Writing and taking back marks

@Test func `the occurrence's mark keeps its key, the series mark the series key, and neither a title`() throws {
    let kept = try localCalendarContext()
    let weekly = try sampleWeekly(on: monday(12))

    try Attendance.notGoing.apply(to: weekly, in: kept)
    try Attendance.notGoingToAny.apply(to: weekly, in: kept)

    #expect(try storedMarks(kept) == [weekly.key, "sample-acme-weekly*"].sorted())
    #expect(!kept.hasChanges)
}

@Test func `a series mark on a meeting that does not repeat, or a mark with no key, keeps nothing`() throws {
    let kept = try localCalendarContext()
    let retro = calendarEvent("Acme retro", monday(10), monday(11))
    let emptySeries = CalendarEvent(
        id: "acme-sync", seriesKey: "", calendarID: acmeTeam, title: "Acme sync", start: monday(12), end: monday(13),
    )
    let keyless = CalendarEvent(id: "", calendarID: acmeTeam, title: "Acme chat", start: monday(14), end: monday(15))

    try Attendance.notGoingToAny.apply(to: retro, in: kept)
    try Attendance.notGoingToAny.apply(to: emptySeries, in: kept)
    try Attendance.notGoing.apply(to: keyless, in: kept)

    #expect(try storedMarks(kept).isEmpty)
}

@Test func `duplicate marks skip a meeting once, and taking it back removes every mark of it and its series`() throws {
    let kept = try localCalendarContext()
    let first = try sampleWeekly(on: monday(12))
    let next = try sampleWeekly(on: tuesday(12))
    let retro = calendarEvent("Acme retro", monday(15), monday(16))
    // Twice on this Mac, as two clicks or a mark made before a relaunch.
    for _ in 0 ..< 2 {
        try Attendance.notGoing.apply(to: first, in: kept)
        try Attendance.notGoingToAny.apply(to: first, in: kept)
    }
    try Attendance.notGoing.apply(to: next, in: kept)
    try Attendance.notGoing.apply(to: retro, in: kept)
    let events = SampleData.meetings(on: first.start, in: prague) + [retro]

    let marked = try MeetingDay(
        first.start, in: prague, events: events, choices: bothCounted,
        skips: MeetingSkips(marksIn: kept, for: events, trackedIn: nil),
    )
    #expect(titles(marked.skipped) == ["Acme weekly", "Acme retro"])

    try Attendance.goingAfterAll.apply(to: first, in: kept)

    // Tuesday's own mark and the retro's stay, and the series comes back whole.
    #expect(try storedMarks(kept) == [retro.key, next.key].sorted())
    let back = try MeetingSkips(marksIn: kept, for: [first, next], trackedIn: nil)
    #expect(!back.skips(first))
    #expect(back.skips(next))
}

@Test func `taking back an occurrence skipped by its series brings the whole series back`() throws {
    let kept = try localCalendarContext()
    let first = try sampleWeekly(on: monday(12))
    let next = try sampleWeekly(on: tuesday(12))
    try Attendance.notGoingToAny.apply(to: first, in: kept)

    try Attendance.goingAfterAll.apply(to: next, in: kept)

    #expect(try storedMarks(kept).isEmpty)
    let back = try MeetingSkips(marksIn: kept, for: [first, next], trackedIn: nil)
    #expect(!back.skips(first))
    #expect(!back.skips(next))
}

// MARK: - Tracked wins

@Test func `tracked wins: an occurrence added under a series mark, or counted under its own mark, counts`() throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let added = try sampleWeekly(on: local(12, 4, 12))
    let counted = try sampleWeekly(on: tuesday(12))
    let skipped = try sampleWeekly(on: local(12, 9, 12))
    try Attendance.notGoingToAny.apply(to: added, in: kept)
    try Attendance.notGoing.apply(to: counted, in: kept)
    try desk.engine.take(added, in: desk.acme.id, at: monday(12))
    try desk.engine.count(counted, for: desk.acme.id, at: monday(12))
    let events = [added, counted, skipped]

    let marks = try MeetingSkips(marksIn: kept, for: events, trackedIn: desk.context)

    #expect(events.map(marks.isMarked) == [true, true, true])
    #expect(events.map(marks.skips) == [false, false, true])
    let countedDay = MeetingDay(tuesday(12), in: prague, events: [counted], choices: desk.calendars, skips: marks)
    #expect(titles(countedDay.meetings) == ["Acme weekly"])
    #expect(countedDay.skipped.isEmpty)
    // Without the synced store, as before it opens, the marks alone decide.
    let unread = try MeetingSkips(marksIn: kept, for: events, trackedIn: nil)
    #expect(events.map(unread.skips) == [true, true, true])
}

@Test func `tracked wins for an entry synced from another Mac, and a slot with no workspace tracks nothing`() throws {
    let desk = try Desk()
    let kept = try localCalendarContext()
    let retro = calendarEvent("Acme retro", monday(10), monday(11))
    let review = calendarEvent("Acme review", monday(14), monday(15))
    try Attendance.notGoing.apply(to: retro, in: kept)
    try Attendance.notGoing.apply(to: review, in: kept)
    // The other Mac added the retro, and a slot of the review lost its workspace.
    let entry = try insert(desk.context, desk.acme, monday(10), monday(11), kind: .meeting, source: .calendar)
    entry.calendarEventKey = retro.key
    let slot = TimeBlock(.meeting, plannedStart: monday(14), plannedMinutes: 60, note: "")
    slot.calendarEventKey = review.key
    desk.context.insert(slot)
    try desk.context.save()

    let marks = try MeetingSkips(marksIn: kept, for: [retro, review], trackedIn: desk.context)

    #expect(!marks.skips(retro))
    #expect(marks.skips(review))
}
