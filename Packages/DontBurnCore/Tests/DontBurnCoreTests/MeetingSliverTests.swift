@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #192: taking a meeting leaves no entry under a minute. A piece of done
// work under a minute before or after the meeting joins the meeting entry,
// work reaching under a minute into it stays work, and a gap under a minute
// stays empty. A running entry is never trimmed. Card #201: each cut lies the
// whole number of minutes after the entry's start nearest the meeting's edge,
// a half minute rounding later. The meeting is 9:30 to 10:00, `at(30)` to
// `at(60)`, taken in Acme, and Acme works in one block of three hours unless a
// case says otherwise.

/// The meeting every case takes.
private let review = meetingEvent(30, 60)

/// `minutes` and `seconds` after nine.
private func at(_ minutes: Double, _ seconds: TimeInterval) -> Date {
    at(minutes).addingTimeInterval(seconds)
}

/// `entries` as `kind block|none start–end`, on the clock of `calendar`,
/// with `…` for the end of a running entry.
private func lines(_ entries: [TimeEntry], in calendar: Calendar = utc) -> [String] {
    let clock = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).time(includingFractionalSeconds: false)
    return entries.map { entry in
        let end = entry.end.map { $0.formatted(clock) } ?? "…"
        return "\(entry.kind) \(entry.block == nil ? "none" : "block") \(entry.start.formatted(clock))–\(end)"
    }
}

/// UTC, where ``nine`` is 9:00.
private let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// The time `entries` cover at `now`, a running one up to `now`.
private func covered(_ entries: [TimeEntry], at now: Date) -> TimeInterval {
    entries.reduce(0) { $0 + ($1.end ?? now).timeIntervalSince($1.start) }
}

/// Acme works in one block from `start` until `end`, or on while `end` is
/// `nil`, pausing from `pause.start` to `pause.end` when given.
private func acmeWorks(_ desk: Desk, from start: Date, to end: Date?, pause: DateInterval? = nil) throws {
    try desk.engine.start(desk.acme, minutes: 180, rhythm: .none, at: start)
    if let pause {
        try desk.engine.pause(at: pause.start)
        try desk.engine.resume(at: pause.end)
    }
    if let end {
        try desk.engine.end(at: end)
    }
}

/// One way the timer's entries lie around the meeting, and the entries
/// taking it leaves.
struct SliverCase: Sendable, CustomTestStringConvertible {
    let name: String
    /// When the meeting is taken.
    let now: Date
    let expected: [String]
    let setUp: @Sendable (Desk) throws -> Void

    init(_ name: String, at now: Date, _ expected: [String], setUp: @escaping @Sendable (Desk) throws -> Void) {
        self.name = name
        self.now = now
        self.expected = expected
        self.setUp = setUp
    }

    var testDescription: String {
        name
    }
}

private let sliverCases = [
    SliverCase("ends 30 s after the meeting, as the sample's entry does", at: at(70), [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–10:00:30",
    ]) { try acmeWorks($0, from: at(10, 30), to: at(60, 30)) },
    SliverCase("ends with the meeting", at: at(70), [
        "work block 09:10:00–09:30:00", "meeting block 09:30:00–10:00:00",
    ]) { try acmeWorks($0, from: at(10), to: at(60)) },
    SliverCase("has time left on both sides", at: at(100), [
        "work block 09:00:00–09:30:00", "meeting block 09:30:00–10:00:00", "work block 10:00:00–10:30:00",
    ]) { try acmeWorks($0, from: at(0), to: at(90)) },
    SliverCase("ends exactly a minute after the meeting", at: at(70), [
        "work block 09:00:00–09:30:00", "meeting block 09:30:00–10:00:00", "work block 10:00:00–10:01:00",
    ]) { try acmeWorks($0, from: at(0), to: at(61)) },
    SliverCase("starts 20 s before the meeting", at: at(100), [
        "meeting block 09:29:40–09:59:40", "work block 09:59:40–10:30:00",
    ]) { try acmeWorks($0, from: at(29, 40), to: at(90)) },
    SliverCase("starts exactly a minute before the meeting", at: at(100), [
        "work block 09:29:00–09:30:00", "meeting block 09:30:00–10:00:00", "work block 10:00:00–10:30:00",
    ]) { try acmeWorks($0, from: at(29), to: at(90)) },
    SliverCase("starts 20 s before the meeting and ends 30 s after it", at: at(70), [
        "meeting block 09:29:40–10:00:30",
    ]) { try acmeWorks($0, from: at(29, 40), to: at(60, 30)) },
    SliverCase("runs on 20 s after the meeting", at: at(60, 20), [
        "work block 09:10:00–09:30:00", "meeting block 09:30:00–10:00:00", "work block 10:00:00–…",
    ]) { try acmeWorks($0, from: at(10), to: nil) },
    SliverCase("starts 20 s into the meeting", at: at(100), [
        "meeting block 09:30:20–10:00:20", "work block 10:00:20–10:30:00",
    ]) { try acmeWorks($0, from: at(30, 20), to: at(90)) },
    SliverCase("pauses 30 s inside the meeting", at: at(100), [
        "work block 09:00:00–09:30:00", "meeting block 09:30:00–09:45:00",
        "meeting block 09:45:30–10:00:30", "work block 10:00:30–10:30:00",
    ]) { try acmeWorks($0, from: at(0), to: at(90), pause: DateInterval(start: at(45), end: at(45, 30))) },
    SliverCase("is not there at all", at: at(70), ["meeting none 09:30:00–10:00:00"]) { _ in },
    SliverCase("reaches 20 s into the meeting", at: at(70), [
        "work block 09:00:00–09:30:20", "meeting none 09:30:20–10:00:00",
    ]) { try acmeWorks($0, from: at(0), to: at(30, 20)) },
    SliverCase("starts 20 s before the meeting's end", at: at(100), [
        "meeting none 09:30:00–09:59:40", "work block 09:59:40–10:30:00",
    ]) { try acmeWorks($0, from: at(59, 40), to: at(90)) },
    SliverCase("is cut in two 20 s into the meeting", at: at(100), [
        "work block 09:00:00–09:30:20", "meeting block 09:30:20–10:00:20", "work block 10:00:20–10:30:00",
    ]) { try acmeWorks($0, from: at(0), to: at(90), pause: DateInterval(start: at(30, 20), duration: 0)) },
    SliverCase("reaches exactly a minute into the meeting", at: at(70), [
        "work block 09:00:00–09:30:00", "meeting block 09:30:00–09:31:00", "meeting none 09:31:00–10:00:00",
    ]) { try acmeWorks($0, from: at(0), to: at(31)) },
    SliverCase("runs from 20 s before the meeting's end", at: at(90), [
        "meeting none 09:30:00–09:59:40", "work block 09:59:40–…",
    ]) { try acmeWorks($0, from: at(59, 40), to: nil) },
]

@Test(arguments: sliverCases)
func `taking a meeting leaves no entry under a minute, trims no running entry and loses no block time`(
    _ layout: SliverCase,
) throws {
    let desk = try Desk()
    try layout.setUp(desk)
    let blockTime = try covered(entries(desk.context).filter { $0.block != nil }, at: layout.now)

    try desk.engine.take(review, in: desk.acme.id, at: layout.now)

    let made = try entries(desk.context)
    #expect(lines(made) == layout.expected)
    #expect(covered(made.filter { $0.block != nil }, at: layout.now) == blockTime)
    for entry in made {
        #expect(entry.end.map { $0.timeIntervalSince(entry.start) >= 60 } ?? true, "\(lines([entry]))")
        #expect(entry.workspace === desk.acme)
    }
    try expectMade(from: review, count: layout.expected.count { $0.hasPrefix("meeting") }, in: desk.context)
    try expectHistoryKeepsRules(desk.context)
    #expect(try !desk.engine.offers(review, at: layout.now))
}

@Test func `with the sample data, adding Acme weekly leaves no sliver entry, and the day's time stays the same`(
) throws {
    let now = local(1, 15, 12, 10, second: 30)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now, calendar: prague)
    let weekly = try #require(SampleData.meetings(on: now, in: prague).first { $0.title == "Acme weekly" })
    let acme = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
    let engine = TimerEngine(context: context)
    let today = { try entries(context).filter { prague.isDate($0.start, inSameDayAs: now) } }
    let before = try covered(today(), at: now)
    // Card #201: Today's total and ACM-412's, whole minutes per row, stay too.
    let log = { try DayLog(day: now, in: context, now: now, calendar: prague) }
    let total = try log().total
    let fiftyMinutes: TimeInterval = 50 * 60
    #expect(try acm412(in: log()) == fiftyMinutes)
    #expect(try engine.offers(weekly, at: now))

    try engine.take(weekly, in: acme.id, at: now)

    #expect(try log().total == total)
    #expect(try acm412(in: log()) == fiftyMinutes)
    #expect(try lines(today(), in: prague) == [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–10:00:30", "break block 10:00:30–10:10:30",
        "work block 10:10:30–10:40:30", "meeting none 10:40:30–11:10:30",
    ])
    #expect(try covered(today(), at: now) == before)
    #expect(try entries(carrying: weekly, in: context).count == 1)
}

@Test(arguments: zip([30.0, 60], [false, true]))
func `a meeting whose only untracked time is a gap under a minute is not offered`(
    gap: TimeInterval, offered: Bool,
) throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 180, rhythm: .none, at: at(0))
    try desk.engine.startBreak(minutes: 60, at: at(20))
    try desk.engine.end(at: at(45))
    try EntryEditor(context: desk.context).add(
        EntryDraft(start: at(45, gap), end: at(60), workspace: desk.acme, note: "Notes"), at: at(70),
    )

    #expect(try desk.engine.offers(review, at: at(70)) == offered)
    #expect(try !desk.engine.isWorked(review, at: at(70)))
}

@Test(arguments: zip([20.0, 60], [false, true]))
func `work reaching under a minute into a meeting is not asked about, and with no gap it is not offered`(
    reach: TimeInterval, counts: Bool,
) throws {
    let desk = try Desk()
    try desk.engine.start(desk.acme, minutes: 180, rhythm: .none, at: at(0))
    try desk.engine.end(at: at(30, reach))
    try EntryEditor(context: desk.context).add(
        EntryDraft(start: at(30, reach), end: at(60, -reach), workspace: desk.acme, note: "Notes"), at: at(60, -reach),
    )
    try desk.engine.start(desk.acme, minutes: 180, rhythm: .none, at: at(60, -reach))
    _ = try desk.engine.settle(at: at(90))

    #expect(try desk.engine.isWorked(review, at: at(90)) == counts)
    #expect(try desk.engine.offers(review, at: at(90)) == counts)
    let asked = try MeetingQuestion(askedAfter: nine).meeting(in: dayOfNine([review]), with: desk.engine, at: at(90))
    #expect(asked == (counts ? review : nil))
}

/// ACM-412's tracked time in `log`, as Today's issue row counts it.
private func acm412(in log: DayLog) -> TimeInterval? {
    RangeTotals.tally([log]).totals.flatMap(\.projects).flatMap(\.issues).first { $0.key == "ACM-412" }?.time.tracked
}

/// One entry of Acme's Web shop block on ACM-412 around the meeting, and the
/// entries taking the meeting leaves.
struct WholeMinuteCase: Sendable, CustomTestStringConvertible {
    let name: String
    let start: Date
    /// The entry's end, or `nil` while it runs.
    let end: Date?
    /// When the meeting is taken.
    let now: Date
    let expected: [String]
    /// The entry's whole minutes: the day's total and ACM-412's before the meeting is taken.
    let minutes: Double
    /// The whole minutes of the meeting's time with no entry, which a meeting
    /// entry with no block adds to the day.
    let untracked: Double

    init(
        _ name: String, from start: Date, to end: Date?, at now: Date, _ expected: [String],
        minutes: Double, untracked: Double = 0,
    ) {
        self.name = name
        self.start = start
        self.end = end
        self.now = now
        self.expected = expected
        self.minutes = minutes
        self.untracked = untracked
    }

    var testDescription: String {
        name
    }
}

private let wholeMinuteCases = [
    WholeMinuteCase("holds the meeting with time on both sides", from: at(0, 20), to: at(120, 20), at: at(130), [
        "work block 09:00:20–09:30:20", "meeting block 09:30:20–10:00:20", "work block 10:00:20–11:00:20",
    ], minutes: 120),
    WholeMinuteCase("holds the meeting and ends on a whole minute", from: at(0, 40), to: at(120), at: at(130), [
        "work block 09:00:40–09:29:40", "meeting block 09:29:40–09:59:40", "work block 09:59:40–11:00:00",
    ], minutes: 119),
    WholeMinuteCase("ends with the meeting", from: at(10, 30), to: at(60), at: at(70), [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–10:00:00",
    ], minutes: 49),
    WholeMinuteCase("ends 20 s after the meeting", from: at(10, 30), to: at(60, 20), at: at(70), [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–10:00:20",
    ], minutes: 49),
    WholeMinuteCase("starts 10 min 30 s into the meeting", from: at(40, 30), to: at(90, 30), at: at(100), [
        "meeting none 09:30:00–09:40:30", "meeting block 09:40:30–10:00:30", "work block 10:00:30–10:30:30",
    ], minutes: 50, untracked: 10),
    WholeMinuteCase("ends 60 s after the meeting, 30 s of it joining", from: at(10, 30), to: at(61), at: at(70), [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–10:01:00",
    ], minutes: 50),
    WholeMinuteCase("ends 89 s after the meeting, 59 s of it joining", from: at(10, 30), to: at(61, 29), at: at(70), [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–10:01:29",
    ], minutes: 50),
    WholeMinuteCase("runs on long after the meeting", from: at(10, 30), to: nil, at: at(190, 30), [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–10:00:30", "work block 10:00:30–…",
    ], minutes: 180),
    WholeMinuteCase("runs, taken 10 s after the meeting: cut rounds down", from: at(10, 30), to: nil, at: at(60, 10), [
        "work block 09:10:30–09:30:30", "meeting block 09:30:30–09:59:30", "work block 09:59:30–…",
    ], minutes: 49),
    WholeMinuteCase("reaches 1 min into the meeting: its cut rounds down", from: at(19, 30), to: at(31), at: at(70), [
        "work block 09:19:30–09:29:30", "meeting block 09:29:30–09:31:00", "meeting none 09:31:00–10:00:00",
    ], minutes: 11, untracked: 29),
]

/// Card #201: Today rounds each row down to whole minutes, so a cut at the
/// meeting's own edge could cost the day and the issue a minute.
@Test(arguments: wholeMinuteCases)
func `taking a meeting cuts work whole minutes after its start, so the day and its issue lose no minute`(
    _ layout: WholeMinuteCase,
) throws {
    let issues = try IssueDesk()
    // Longer than any case, so no block ends by itself before the meeting is taken.
    try issues.engine.start(
        issues.desk.acme, minutes: 240, project: issues.webShop, issue: issue412, rhythm: .none, at: layout.start,
    )
    if let end = layout.end {
        try issues.engine.end(at: end)
    }
    let before = try DayLog(day: nine, in: issues.context, now: layout.now, calendar: utc)
    #expect(before.total == layout.minutes * 60)
    #expect(acm412(in: before) == layout.minutes * 60)

    try issues.engine.take(review, in: issues.desk.acme.id, at: layout.now)

    let after = try DayLog(day: nine, in: issues.context, now: layout.now, calendar: utc)
    let made = try entries(issues.context)
    #expect(lines(made) == layout.expected)
    #expect(after.total == (layout.minutes + layout.untracked) * 60)
    #expect(acm412(in: after) == layout.minutes * 60)
    for entry in made {
        #expect(entry.end.map { $0.timeIntervalSince(entry.start) >= 60 } ?? true, "\(lines([entry]))")
    }
    try expectHistoryKeepsRules(issues.context)
}
