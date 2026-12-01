@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

private func minutes(_ value: Double) -> TimeInterval {
    value * 60
}

private func dayLog(_ date: Date, in context: ModelContext, now: Date = friday) throws -> DayLog {
    try DayLog(day: date, in: context, now: now, calendar: prague)
}

/// The time per workspace name and per `workspace/project`.
private func byName(_ totals: [RangeTotals.WorkspaceTotal]) -> [String: Tally] {
    totals.reduce(into: [:]) { names, total in
        names[total.workspace.name] = total.time
        for project in total.projects {
            names["\(total.workspace.name)/\(project.project.name)"] = project.time
        }
    }
}

/// The day's rows added up by hand per workspace name and per
/// `workspace/project`, with breaks apart. A row that does not count adds zero.
private func rowSums(_ log: DayLog) -> [String: Tally] {
    log.items.reduce(into: [:]) { sums, item in
        guard let workspace = item.entry.workspace?.name else { return }
        let length = item.counts ? item.length : 0
        let breaks = item.entry.kind == .break ? length : 0
        let keys = [workspace] + (item.entry.project.map { ["\(workspace)/\($0.name)"] } ?? [])
        for key in keys {
            let sum = sums[key, default: Tally()]
            sums[key] = Tally(tracked: sum.tracked + length, breaks: sum.breaks + breaks)
        }
    }
}

/// Checks that the day's tally is the sum of its rows: over all, per
/// workspace and per project, for work and for breaks.
private func expectSumOfRows(_ log: DayLog, sourceLocation: SourceLocation = #_sourceLocation) {
    let day = RangeTotals.tally([log])
    #expect(day.total == tally([log]), sourceLocation: sourceLocation)
    #expect(byName(day.totals) == rowSums(log), sourceLocation: sourceLocation)
}

// MARK: - The sum of the rows

@Test func `the day's totals are the sum of its rows, per workspace and per project, with breaks apart`() throws {
    let desk = try Desk()
    let webShop = Project(name: "Web shop", workspace: desk.acme)
    let dataPlatform = Project(name: "Data platform", workspace: desk.globex)
    desk.context.insert(webShop)
    desk.context.insert(dataPlatform)
    try insert(desk.context, desk.acme, local(11, 16, 9), local(11, 16, 10), project: webShop)
    // A break inside a block keeps the block's project.
    try insert(desk.context, desk.acme, local(11, 16, 10), local(11, 16, 10, 15), kind: .break, project: webShop)
    try insert(desk.context, desk.acme, local(11, 16, 10, 15), local(11, 16, 10, 45))
    try insert(
        desk.context, desk.globex, local(11, 16, 13), local(11, 16, 13, 30), kind: .meeting, project: dataPlatform,
    )

    let log = try dayLog(local(11, 16), in: desk.context)
    let day = RangeTotals.tally([log])

    #expect(byName(day.totals) == [
        "Acme": Tally(tracked: minutes(105), breaks: minutes(15)),
        "Acme/Web shop": Tally(tracked: minutes(75), breaks: minutes(15)),
        "Globex": Tally(tracked: minutes(30), breaks: 0),
        "Globex/Data platform": Tally(tracked: minutes(30), breaks: 0),
    ])
    #expect(day.total == Tally(tracked: minutes(135), breaks: minutes(15)))
    #expect(day.total.work == minutes(120))
    expectSumOfRows(log)
}

@Test func `a break that does not count is in no number of the day, nor of its project`() throws {
    let desk = try Desk()
    desk.personal.breaksCount = false
    let sideProject = Project(name: "Side project", workspace: desk.personal)
    desk.context.insert(sideProject)
    try insert(desk.context, desk.personal, local(11, 16, 20), local(11, 16, 20, 30), project: sideProject)
    try insert(
        desk.context, desk.personal, local(11, 16, 20, 30), local(11, 16, 20, 50), kind: .break, project: sideProject,
    )

    let log = try dayLog(local(11, 16), in: desk.context)
    let day = RangeTotals.tally([log])

    #expect(log.items.count == 2)
    #expect(byName(day.totals) == [
        "Personal": Tally(tracked: minutes(30), breaks: 0),
        "Personal/Side project": Tally(tracked: minutes(30), breaks: 0),
    ])
    #expect(day.total == Tally(tracked: minutes(30), breaks: 0))
    expectSumOfRows(log)
}

@Test func `an entry without a project counts under its workspace alone in the day's totals`() throws {
    let desk = try Desk()
    let webShop = Project(name: "Web shop", workspace: desk.acme)
    desk.context.insert(webShop)
    try insert(desk.context, desk.acme, local(11, 16, 9), local(11, 16, 10), project: webShop)
    try insert(desk.context, desk.acme, local(11, 16, 10), local(11, 16, 10, 45))
    // Personal has no project at all.
    try insert(desk.context, desk.personal, local(11, 16, 20), local(11, 16, 20, 30))

    let log = try dayLog(local(11, 16), in: desk.context)
    let day = RangeTotals.tally([log])

    #expect(day.totals.map(\.workspace.name) == ["Acme", "Personal"])
    #expect(day.totals.first?.time.tracked == minutes(105))
    #expect(day.totals.first?.projects.map(\.project.name) == ["Web shop"])
    #expect(day.totals.first?.projects.first?.time.tracked == minutes(60))
    #expect(day.totals.last?.time.tracked == minutes(30))
    #expect(day.totals.last?.projects.isEmpty == true)
    #expect(day.total.tracked == minutes(135))
    expectSumOfRows(log)
}

// MARK: - Empty days, midnight and now

@Test func `a day with nothing tracked has no workspace totals and a zero tally`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.acme, local(11, 16, 9), local(11, 16, 10))

    for date in [local(11, 14), local(11, 21)] {
        let log = try dayLog(date, in: desk.context)
        let day = RangeTotals.tally([log])

        #expect(log.items.isEmpty)
        #expect(day.totals.isEmpty)
        #expect(day.total == Tally())
    }
}

@Test func `an entry across midnight and the running entry each count their part of the day`() throws {
    let desk = try Desk()
    try insert(desk.context, desk.personal, local(11, 17, 23, 15), local(11, 18, 0, 45))
    try desk.engine.start(desk.acme, minutes: 120, at: local(11, 20, 16))

    let before = try dayLog(local(11, 17), in: desk.context)
    let after = try dayLog(local(11, 18), in: desk.context)
    let today = try dayLog(friday, in: desk.context)

    #expect(byName(RangeTotals.tally([before]).totals) == ["Personal": Tally(tracked: minutes(45), breaks: 0)])
    #expect(byName(RangeTotals.tally([after]).totals) == ["Personal": Tally(tracked: minutes(45), breaks: 0)])
    // 16:00 to 16:41:30, in whole minutes.
    #expect(byName(RangeTotals.tally([today]).totals) == ["Acme": Tally(tracked: minutes(41), breaks: 0)])
    #expect(RangeTotals.tally([today]).total.tracked == minutes(41))
    for log in [before, after, today] {
        expectSumOfRows(log)
    }
}

// MARK: - The sample history

@Test func `every sample day's tally is the sum of its rows and agrees with the day log's totals`() throws {
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: friday)
    try SampleData.seedHistory(into: context, now: friday, calendar: prague)

    for back in 0 ... 35 {
        let log = try dayLog(#require(prague.date(byAdding: .day, value: -back, to: local(11, 20))), in: context)
        let day = RangeTotals.tally([log])

        expectSumOfRows(log)
        // The panel's footer and the menu bar read these.
        #expect(day.total.tracked == log.total, "\(back) days back")
        #expect(
            day.totals.map { "\($0.workspace.name) \($0.time.tracked)" }
                == log.totals.map { "\($0.workspace.name) \($0.tracked)" },
            "\(back) days back",
        )
    }
}

@Test func `in the sample history Thursday 19 November matches its bar in the week and a count by hand`() throws {
    // The time the hand check fixes the Dev build at. The sample set moves with it.
    let now = local(11, 20, 15)
    let context = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: context, now: now)
    try SampleData.seedHistory(into: context, now: now, calendar: prague)

    let thursday = try RangeTotals.tally([dayLog(local(11, 19), in: context, now: now)])
    let range = HistoryRange(.week, containing: now, calendar: prague)
    let week = try RangeTotals(range, in: context, now: now, calendar: prague)
    let bar = try #require(week.bars.first { $0.start == local(11, 19) })

    #expect(byName(thursday.totals) == byName(bar.totals))
    #expect(thursday.total == bar.total)
    #expect(byName(thursday.totals).mapValues { $0.tracked / 60 } == [
        "Acme": 60, "Acme/Mobile app": 60,
        "Globex": 135, "Globex/Data platform": 135,
        "Personal": 60, "Personal/Side project": 60,
    ])
    #expect(thursday.total == Tally(tracked: minutes(255), breaks: 0))
}
