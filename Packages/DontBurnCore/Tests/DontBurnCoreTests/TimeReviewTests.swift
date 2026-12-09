@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #110: a day's tracked time per issue, only for projects whose tracker
// keeps time, counted as the day view counts it and rounded per workspace.

/// The sample set, its history and its review day, seeded at `now` in Prague.
private func sampleContext(now: Date) throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now)
    try SampleData.seedHistory(into: context, now: now, calendar: prague)
    try SampleData.seedReview(into: context, now: now, calendar: prague)
    return context
}

/// The sample review of the day of `day`, read at `now`.
private func sampleReview(_ context: ModelContext, day: Date, now: Date) throws -> TimeReview {
    try TimeReview(day: day, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
}

@Test func `with the sample data on a Thursday, two days back shows the seeded review day alone`() throws {
    // Two days back is a Tuesday, when the history puts no time on Web shop.
    let now = local(12, 3, 14)
    let review = try sampleReview(sampleContext(now: now), day: local(12, 1), now: now)

    #expect(reviewLines(review) == [
        "Web shop ACM-412 91/12 → 90", "Web shop ACM-415 53/0 → 60", "Web shop - 23/0 → 30",
    ])
    #expect(review.rows.map(\.isSendable) == [true, true, false])
    #expect(review.tracked == wholeMinutes(167))
    #expect(review.toSend == wholeMinutes(150))
    #expect(MenuBarLabel.hoursAndMinutes(review.tracked) == "2:47")
    #expect(MenuBarLabel.hoursAndMinutes(review.toSend) == "2:30")
}

@Test func `with the sample data on a Friday, two days back adds the history's Web shop time on ACM-412`() throws {
    // Two days back is a Wednesday, when the history puts 1:30 of Web shop on ACM-412 at 09:00.
    let now = local(12, 4, 1, 55)
    let review = try sampleReview(sampleContext(now: now), day: local(12, 2), now: now)

    #expect(reviewLines(review) == [
        "Web shop ACM-412 181/12 → 180", "Web shop ACM-415 53/0 → 60", "Web shop - 23/0 → 30",
    ])
    #expect(MenuBarLabel.hoursAndMinutes(review.tracked) == "4:17")
    #expect(MenuBarLabel.hoursAndMinutes(review.toSend) == "4:00")
    #expect(review.rows.map(\.difference) == [wholeMinutes(-1), wholeMinutes(7), wholeMinutes(7)])
}

@Test func `with the sample data the entry across midnight shows on both days and only Web shop shows`() throws {
    let now = local(12, 4, 1, 55)
    let context = try sampleContext(now: now)

    // Yesterday holds Mobile app, Data platform, Side project and Acme time with no project too.
    let yesterday = try sampleReview(context, day: local(12, 3), now: now)
    let today = try sampleReview(context, day: now, now: now)

    #expect(reviewLines(yesterday) == ["Web shop ACM-412 50/0 → 45", "Web shop ACM-415 5/0 → 0"])
    #expect(reviewLines(today) == ["Web shop ACM-415 25/0 → 30"])
    let log = try DayLog(day: local(12, 3), in: context, now: now, calendar: prague)
    let projects = Set(log.items.compactMap { $0.entry.project?.name })
    #expect(projects.isSuperset(of: ["Mobile app", "Data platform", "Side project", "Web shop"]))
    #expect(log.items.contains { $0.entry.project == nil })
}

@Test func `only a tracked project whose tracker keeps time has rows`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 30, on: issue412)
    try insert(desk.context, desk.acme, at(30), at(40))
    try insert(desk.context, desk.acme, at(40), at(50), project: desk.issues.mobileApp)
    try insert(desk.context, desk.issues.desk.globex, at(50), at(60), project: desk.dataPlatform)
    let side = try insert(desk.context, desk.issues.desk.personal, at(60), at(70), project: desk.sideProject)
    try side.link(fitting: SampleData.trelloCards[0])
    try insert(desk.context, desk.issues.desk.personal, at(70), at(80), project: desk.issues.reading)
    try desk.context.save()

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 30/0 → 30"])
    #expect(try desk.review().workspaces.map(\.workspace.name) == ["Acme"])

    let nothingKeepsTime = try TimeReview(day: nine, in: desk.context, now: at(600), calendar: prague) { _ in false }
    #expect(nothingKeepsTime.workspaces.isEmpty)
    #expect(nothingKeepsTime.tracked == 0 && nothingKeepsTime.toSend == 0)

    try desk.issues.untrackWebShop()
    #expect(try desk.review().workspaces.isEmpty)
}

@Test func `the review is offered only while a tracked project's tracker keeps time`() throws {
    let desk = try ReviewDesk()
    let empty = try ModelContext(ModelStore.inMemory())

    // Offered with no time yet: the item does not wait for an entry.
    #expect(try TimeReview.isOffered(in: desk.context, keepsTime: sampleKeepsTime))
    #expect(try !TimeReview.isOffered(in: desk.context) { _ in false })
    #expect(try !TimeReview.isOffered(in: empty, keepsTime: sampleKeepsTime))

    // Trello's Side project is left, which keeps no time.
    desk.webShop.trackerAccount = nil
    try desk.context.save()
    #expect(try !TimeReview.isOffered(in: desk.context, keepsTime: sampleKeepsTime))

    desk.webShop.trackerAccount = desk.issues.jira
    try desk.issues.untrackWebShop()
    #expect(try !TimeReview.isOffered(in: desk.context, keepsTime: sampleKeepsTime))
}

@Test func `the review is offered for the sample data, and not when no tracker keeps time`() throws {
    let context = try sampleContext(now: local(12, 4, 1, 55))

    #expect(try TimeReview.isOffered(in: context, keepsTime: sampleKeepsTime))
    #expect(try TimeReview.isOffered(in: context) { $0.kind == .jira })
    // As with real data until card #111: neither adapter keeps time yet.
    #expect(try !TimeReview.isOffered(in: context) { _ in false })
}

@Test func `a break counts in a workspace that counts breaks, and not in one that does not`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 50, on: issue412)
    try desk.entry(50, 62, on: issue412, kind: .break)

    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 62/12 → 60"])

    desk.acme.breaksCount = false
    try desk.context.save()
    #expect(try reviewLines(desk.review()) == ["Web shop ACM-412 50/0 → 45"])
    #expect(try desk.review().tracked == wholeMinutes(50))
}

@Test func `an entry across midnight counts its part on each day, and the running one counts up to now`() throws {
    let desk = try ReviewDesk()
    // 23:30 to 00:45 in Prague.
    try desk.entry(810, 885, on: issue412)

    #expect(try reviewLines(desk.review(now: at(2000))) == ["Web shop ACM-412 30/0 → 30"])
    #expect(try reviewLines(desk.review(day: at(900), now: at(2000))) == ["Web shop ACM-412 45/0 → 45"])
    // Read at 00:20, the next day holds the first 20 minutes.
    #expect(try reviewLines(desk.review(day: at(900), now: at(860))) == ["Web shop ACM-412 20/0 → 15"])

    let running = try ReviewDesk()
    try running.issues.startWebShop(on: issue415)
    #expect(try reviewLines(running.review(now: at(25.5))) == ["Web shop ACM-415 25/0 → 30"])
}

@Test func `rows go by workspace and project order, then issue keys in Finder's order, then no issue`() throws {
    let desk = try ReviewDesk()
    let mobileApp = desk.issues.mobileApp
    mobileApp.trackerAccount = desk.issues.jira
    desk.dataPlatform.trackerAccount = desk.issues.jira
    func jira(_ key: String, _ title: String) -> DontBurnCore.Issue {
        DontBurnCore.Issue(trackerKind: .jira, key: key, title: title)
    }
    // The earliest entries are Globex's and Mobile app's, and still list after Acme's and Web shop's.
    try insert(desk.context, desk.issues.desk.globex, at(0), at(10), project: desk.dataPlatform)
    try insert(desk.context, desk.acme, at(10), at(20), project: mobileApp).link(fitting: jira("ACM-7", ""))
    try desk.entry(20, 30, on: nil)
    try desk.entry(30, 40, on: jira("ACM-10", "Old title"))
    try desk.entry(40, 50, on: jira("ACM-10", "New title"))
    try desk.entry(50, 60, on: jira("ACM-10", ""))
    try desk.entry(60, 70, on: jira("ACM-9", ""))
    try desk.entry(70, 80, on: nil)
    try desk.context.save()

    let review = try desk.review()

    #expect(review.workspaces.map(\.workspace.name) == ["Acme", "Globex"])
    #expect(review.workspaces.first?.projects.map(\.project.name) == ["Web shop", "Mobile app"])
    #expect(reviewLines(review) == [
        "Web shop ACM-9 10/0 → 15", "Web shop ACM-10 30/0 → 30", "Web shop - 20/0 → 15",
        "Mobile app ACM-7 10/0 → 15", "Data platform - 10/0 → 15",
    ])
    #expect(review.rows[1].issue?.title == "New title")
    // The rows with no issue are never sent.
    #expect(review.toSend == wholeMinutes(15 + 30 + 15))
    #expect(review.tracked == wholeMinutes(80))
}

@Test func `a day with no time, a later day, and a step of zero give what they should`() throws {
    let desk = try ReviewDesk()
    try desk.entry(0, 37, on: issue412)

    #expect(try desk.review(day: at(-1440)).workspaces.isEmpty)
    // A day after `now` has nothing yet.
    #expect(try desk.review(day: at(1440)).workspaces.isEmpty)

    desk.acme.roundingStepMinutes = 0
    try desk.context.save()
    let row = try desk.row("ACM-412")
    #expect(row.stepMinutes == 1)
    #expect(row.rounded == wholeMinutes(37))
    #expect(row.stepped(1) == wholeMinutes(38))

    desk.acme.roundingStepMinutes = 30
    try desk.context.save()
    let stepped = try desk.row("ACM-412")
    #expect(stepped.stepMinutes == 30)
    #expect(stepped.rounded == wholeMinutes(30))
    #expect(stepped.stepped(-1) == 0)
    #expect(stepped.stepped(-2) == 0)
    #expect(stepped.stepped(1) == wholeMinutes(60))
}
