@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #280: time that could not go to the Tasks app waits, however long, and
// goes once the app is back, also when this app quit in between.

private let checkout = SampleData.issues[0]

private extension CopyDesk {
    /// The first day whose time of Web shop still waits, in days after
    /// nine's: the one it was all looked at last, or an earlier one.
    func waits() throws -> Int? {
        try place().map { prague.dateComponents([.day], from: nineDay, to: $0.waitsSince).day ?? 0 }
    }

    /// Minutes there of Web shop's ticket, by day of January.
    func days() -> [String] {
        app.hours("T-6").map { String($0.split(separator: " ")[1].suffix(5)) }.sorted()
    }
}

/// Nine, `days` days later.
private func later(_ days: Double) -> Date {
    at(days * 1440)
}

@MainActor
@Test func `after weeks without the app every day goes, also after a quit`() async throws {
    let desk = try CopyDesk()
    #expect(try desk.waits() == 0)

    desk.app.change { $0.isAllowed = false }
    for day in [0.0, 1, 5] {
        try desk.entry(day * 1440, day * 1440 + 30, on: checkout)
        try await desk.desk.write(at: later(day + 0.5))
        #expect(try desk.waits() == 0)
    }
    // Weeks later still nothing, whatever he does.
    try desk.entry(30 * 1440, 30 * 1440 + 30, on: checkout)
    try await desk.desk.write(at: later(30.5))
    #expect(try desk.waits() == 0)

    desk.app.change { $0.isAllowed = true }
    try await desk.desk.write(at: later(40))
    #expect(desk.days() == ["01-15", "01-16", "01-20", "02-14"])
    #expect(try desk.waits() == 40)
    #expect(try desk.failure() == nil)
}

@MainActor
@Test func `an old day he changed is not forgotten when the app was gone just then`() async throws {
    let desk = try CopyDesk()
    let entry = try desk.entry(0, 30, on: checkout)
    try await desk.desk.write()
    try await desk.desk.write(at: later(59))
    #expect(try desk.waits() == 59)
    entry.end = at(50)
    try desk.desk.context.save()
    desk.app.fail("get", with: IssueTrackerError.unreachable)
    try await desk.desk.write(changed: [nineDay], at: later(60))
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 30 owner"])
    #expect(try desk.waits() == 0)

    // The next write is about another day.
    try await desk.desk.write(at: later(61))
    #expect(desk.app.hours("T-6") == ["h1 2026-01-15 10:00 50 owner"])
    #expect(try desk.waits() == 61)
}

@MainActor
@Test func `an entry he ended right before he quit goes, however late he opens the app again`() async throws {
    let desk = try CopyDesk()
    try await desk.desk.write()
    // Nothing was written of it any more.
    try desk.entry(0, 30, on: checkout)
    try await desk.desk.write(at: later(45))
    #expect(desk.days() == ["01-15"])
    #expect(try desk.waits() == 45)
}

@MainActor
@Test func `a row that finds the app gone has the copies wait too`() async throws {
    let desk = try CopyDesk()
    try await desk.desk.write()
    try desk.entry(0, 30, on: checkout)
    // Data platform's own row goes first.
    try desk.desk.entry(60, 80)
    desk.app.change { $0.isAllowed = false }
    try await desk.desk.write()
    #expect(try desk.waits() == 0)
    #expect(try desk.desk.context.fetchCount(FetchDescriptor<TimeCopy>()) == 0)

    desk.app.change { $0.isAllowed = true }
    try await desk.desk.write(at: later(30))
    #expect(desk.days() == ["01-15"])
}

@MainActor
@Test func `while the switch was off no change was noted, so on again all of it is looked at`() async throws {
    let desk = try CopyDesk()
    try await desk.desk.write(at: later(30))
    try desk.entry(0, 30, on: checkout)
    try await desk.desk.write(at: later(31))
    // Too long ago to be looked at by itself.
    #expect(desk.days().isEmpty)
    try desk.roster.lookAgain()
    #expect(try desk.waits() == 0)
    try await desk.desk.write(at: later(31))
    #expect(desk.days() == ["01-15"])
    #expect(try desk.waits() == 31)
}

@MainActor
@Test func `the days that wait come with those that changed, today first and none before the first`() {
    let place = TimeCopyPlace(projectID: UUID(), trackerAccountID: UUID(), scope: "acme-web", since: nineDay)
    let other = TimeCopyPlace(
        projectID: UUID(), trackerAccountID: UUID(), scope: "acme-web", since: nineDay.addingTimeInterval(2 * 86400),
    )
    let day = { (days: Double) in nineDay.addingTimeInterval(days * 86400) }
    other.waitsSince = day(3)
    let days = { (places: [TimeCopyPlace], changed: [Date]) in
        TimeCopyRoster.daysToCopy(with: changed, to: places, now: later(3), calendar: prague)
    }
    #expect(days([place, other], [day(-1)]) == [day(3), day(2), day(1), day(0)])
    place.waitsSince = day(2)
    #expect(days([place, other], [day(-1), day(0)]) == [day(3), day(2), day(0)])
    place.waitsSince = day(3)
    #expect(days([place, other], [day(3), day(1)]) == [day(3), day(1)])
    #expect(days([], [day(3)]).isEmpty)
}
