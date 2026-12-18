@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #212's sample: "Retry the nightly import" (GLX-101) gets time by the
// timer, by hand and from AI, this week and last month, with no entry added.
// Read at 07:15 on Friday 18 December 2026 in Prague, with Monday first, the
// numbers the Dev build showed on that launch.

private let launch = local(12, 18, 7, 15)

/// The sample set as the Dev build seeds it at `now`.
private func sample(now: Date = launch) throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now)
    try SampleData.seedHistory(into: context, now: now, calendar: prague)
    try SampleData.seedReview(into: context, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: context, now: now, calendar: prague)
    try SampleData.seedOwnTasks(into: context)
    try SampleData.seedTaskSources(into: context, now: now, calendar: prague)
    return context
}

private func retry(in context: ModelContext) throws -> OwnTask {
    try #require(try context.fetch(FetchDescriptor<OwnTask>()).first { $0.reference == "GLX-101" })
}

private func report(_ period: ReportPeriod, in context: ModelContext) throws -> OwnTaskReport {
    try OwnTaskReport(
        in: context, period: period, filter: .all, workspace: nil, project: nil, now: launch, calendar: prague,
    )
}

@Test func `this week GLX-101 has 2:30 by the timer, 2:15 by hand and 0:45 from AI`() throws {
    let context = try sample()
    let task = try retry(in: context)

    let row = try #require(try report(reportWeek(of: launch), in: context).rows.first { $0.task === task })

    // Wednesday 16th, 2 days back: 120 + 2 × 15. Thursday 17th, 1 day back: 120 + 1 × 15.
    #expect(row.parts.map(\.source) == [.timer, .byHand, .fromAI])
    #expect(row.parts.map(\.start) == [local(12, 16, 13, 30), local(12, 17, 13, 30), local(12, 18, 6, 15)])
    #expect(row.parts.map { Int($0.length / 60) } == [150, 135, 45])
    #expect(minutes(row.time) == [285, 45, 330])
}

@Test func `last month GLX-101 has 2:15 by hand on the 27th and 2:30 with 0:30 of AI on the 30th`() throws {
    let context = try sample()
    let task = try retry(in: context)

    let row = try #require(try report(reportMonth(of: local(11, 15)), in: context).rows.first { $0.task === task })

    // Monday 30th, 18 days back: 120 + 2 × 15. Friday 27th, 21 days back: 120 + 1 × 15.
    #expect(row.parts.map(\.source) == [.byHand, .timer, .fromAI])
    #expect(row.parts.map(\.start) == [local(11, 27, 13, 30), local(11, 30, 13, 30), local(11, 30, 16)])
    #expect(row.parts.map { Int($0.length / 60) } == [135, 150, 30])
    #expect(minutes(row.time) == [285, 30, 315])
}

@Test func `the detail, the list, History and the deletion show GLX-101's numbers as the Dev build did`() throws {
    let context = try sample()
    let task = try retry(in: context)
    let range = HistoryRange(.week, containing: launch, calendar: prague)

    let summary = try OwnTaskIntervals(task, in: context, now: launch, calendar: prague).summary
    let row = try #require(
        try OwnTaskList(in: context, filter: .open, search: "", now: launch, calendar: prague).rows
            .first { $0.task === task },
    )
    let history = try RangeTotals(range, in: context, now: launch, calendar: prague)
    let line = try #require(history.totals.flatMap(\.projects).flatMap(\.issues).first { $0.words.key == "GLX-101" })

    #expect(minutes(summary.total) == [570, 75, 645])
    #expect(minutes(summary.thisWeek) == [285, 45, 330])
    #expect(minutes(summary.today) == [0, 45, 45])
    #expect(summary.days.map { minutes($0.time) } == [[0, 45, 45], [135, 0, 135], [150, 0, 150], [150, 30, 180], [
        135, 0, 135,
    ]])
    #expect(summary.weeks.map(\.start) == [local(12, 14), local(11, 30), local(11, 23)])
    #expect(row.time.thisWeek == 330 * 60 && row.time.total == 645 * 60)
    #expect(line.isOwnTask && line.time.tracked == 285 * 60)
    #expect(try OwnTaskTime.of(task, in: context, now: launch, calendar: prague).total == 570 * 60)
}

@Test func `the AI time starts at midnight when the app starts in the first hour of the day`() throws {
    let context = try sample(now: local(12, 18, 0, 20))
    let task = try retry(in: context)

    let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>()).filter { $0.issueKey == task.id.uuidString }

    #expect(accepted.map(\.start).sorted() == [local(11, 30, 16), local(12, 18)])
    #expect(accepted.map(\.minutes).sorted() == [30, 45])
}

@Test func `the sources add no entry, so every day keeps its totals`() throws {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: launch)
    try SampleData.seedHistory(into: context, now: launch, calendar: prague)
    try SampleData.seedOwnTasks(into: context)
    let range = HistoryRange(.month, containing: local(11, 15), calendar: prague)
    let before = try RangeTotals(range, in: context, now: launch, calendar: prague).total
    let count = try entries(context).count

    try SampleData.seedTaskSources(into: context, now: launch, calendar: prague)

    #expect(try entries(context).count == count)
    #expect(try RangeTotals(range, in: context, now: launch, calendar: prague).total == before)
}
