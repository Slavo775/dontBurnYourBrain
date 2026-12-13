@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #173: the sample day of a store of version 11, with planned, running
// and done blocks and planned breaks, and the same day made in this version.
// Monday 7 December 2026 in Prague, read at 11:30 around ``mondayMeetings``,
// with Acme off all day by hand.

/// The migration plan up to version 11, as the builds of card #153 knew it.
private enum V11MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        Array(DontBurnMigrationPlan.schemas.prefix(11))
    }

    static var stages: [MigrationStage] {
        Array(DontBurnMigrationPlan.stages.prefix(10))
    }
}

/// The migration plan up to version 12, the step on the way to version 13.
enum V12MigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        Array(DontBurnMigrationPlan.schemas.prefix(12))
    }

    static var stages: [MigrationStage] {
        Array(DontBurnMigrationPlan.stages.prefix(11))
    }
}

/// One work entry of a sample block: from `start` to `end`, or running with none.
struct V11Work {
    let start: Date
    let end: Date?
    var note = ""
}

/// A block of the sample day, as a store of version 11 and one of this version hold it alike.
struct V11Block {
    let id = UUID()
    /// Its workspace: 0 for Acme, 1 for Globex, 2 for Personal.
    let workspace: Int
    let start: Date
    let minutes: Int
    let state: TimeBlockState
    /// Whether it was started from the plan, so it keeps its plan.
    var isKept = false
    var isWebShop = false
    var work: [V11Work] = []
}

/// A planned break of the sample day, as version 11 stores it.
struct V11Break {
    let id = UUID()
    let name: String
    let start: Date
    let minutes: Int
    var startedAt: Date?
}

/// The moment the sample day is read at.
let v11Now = monday(11, 30)
let v11WorkspaceIDs = [UUID(), UUID(), UUID()]
let v11WebShopID = UUID()

let v11DoneAcme = V11Block(
    workspace: 0, start: monday(9, 15), minutes: 45, state: .done, isKept: true, isWebShop: true,
    work: [V11Work(start: monday(9, 15), end: monday(10), note: "Checkout")],
)
let v11RunningGlobex = V11Block(
    workspace: 1, start: monday(11), minutes: 45, state: .running, isKept: true,
    work: [V11Work(start: monday(11), end: nil)],
)
let v11MissedGlobex = V11Block(workspace: 1, start: monday(8, 15), minutes: 30, state: .planned)
let v11PlannedAcme = V11Block(workspace: 0, start: monday(15), minutes: 60, state: .planned, isWebShop: true)
let v11EveningPersonal = V11Block(workspace: 2, start: monday(19), minutes: 60, state: .planned)
let v11Blocks = [v11DoneAcme, v11RunningGlobex, v11MissedGlobex, v11PlannedAcme, v11EveningPersonal]

let v11Lunch = V11Break(name: "Lunch", start: monday(12), minutes: 60)
let v11Coffee = V11Break(name: "Coffee", start: monday(9), minutes: 15, startedAt: monday(9))
let v11Unnamed = V11Break(name: "", start: monday(16, 30), minutes: 15)
let v11Breaks = [v11Lunch, v11Coffee, v11Unnamed]

/// Acme's day off by hand over the whole of Monday.
private func v11AcmeDayOff() -> TimeOff {
    TimeOff(workspaceID: v11WorkspaceIDs[0], start: monday(0), end: local(12, 8), source: .manual)
}

/// A container of `schema` on the store file in `folder`, moved along `plan`.
func storeContainer(
    _ schema: any VersionedSchema.Type, plan: any SchemaMigrationPlan.Type, in folder: URL,
) throws -> ModelContainer {
    let schema = Schema(versionedSchema: schema)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    return try ModelContainer(for: schema, migrationPlan: plan, configurations: configuration)
}

/// Writes the sample day into `folder` as a store of version 11, with version
/// 11's own models, or only the workspaces when `isEmpty`.
func writeV11Store(in folder: URL, isEmpty: Bool = false) throws {
    let context = try ModelContext(storeContainer(SchemaV11.self, plan: V11MigrationPlan.self, in: folder))
    let workspaces = ["Acme", "Globex", "Personal"].enumerated().map { index, name in
        let workspace = SchemaV10.Workspace(name: name, color: .teal, sortOrder: index)
        workspace.id = v11WorkspaceIDs[index]
        return workspace
    }
    workspaces.forEach(context.insert)
    if !isEmpty {
        let webShop = SchemaV10.Project(name: "Web shop", workspace: workspaces[0])
        webShop.id = v11WebShopID
        context.insert(webShop)
        for sample in v11Blocks {
            let workspace = workspaces[sample.workspace]
            let block = SchemaV10.TimeBlock(
                workspace: workspace, plannedStart: sample.start, plannedMinutes: sample.minutes, state: sample.state,
            )
            block.id = sample.id
            if sample.isKept {
                block.keptPlannedStart = sample.start
                block.keptPlannedMinutes = sample.minutes
            }
            context.insert(block)
            block.project = sample.isWebShop ? webShop : nil
            for work in sample.work {
                let entry = SchemaV10.TimeEntry(
                    workspace: workspace, start: work.start, end: work.end, block: block, note: work.note,
                )
                context.insert(entry)
                entry.project = block.project
            }
        }
        for sample in v11Breaks {
            let plannedBreak = SchemaV11.PlannedBreak(
                plannedStart: sample.start, plannedMinutes: sample.minutes, name: sample.name,
            )
            plannedBreak.id = sample.id
            plannedBreak.startedAt = sample.startedAt
            context.insert(plannedBreak)
        }
        context.insert(v11AcmeDayOff())
    }
    try context.save()
}

/// The sample day made in this version, in memory: the same records, each
/// planned break a block of kind break with its name as the note, done once started.
func v11DayInThisVersion() throws -> ModelContext {
    let context = try ModelContext(ModelStore.inMemory())
    let workspaces = ["Acme", "Globex", "Personal"].enumerated().map { index, name in
        let workspace = Workspace(name: name, color: .teal, sortOrder: index)
        workspace.id = v11WorkspaceIDs[index]
        return workspace
    }
    workspaces.forEach(context.insert)
    let webShop = Project(name: "Web shop", workspace: workspaces[0])
    webShop.id = v11WebShopID
    context.insert(webShop)
    for sample in v11Blocks {
        let workspace = workspaces[sample.workspace]
        let block = TimeBlock(
            workspace: workspace, plannedStart: sample.start, plannedMinutes: sample.minutes, state: sample.state,
        )
        block.id = sample.id
        if sample.isKept {
            block.keptPlannedStart = sample.start
            block.keptPlannedMinutes = sample.minutes
        }
        context.insert(block)
        block.project = sample.isWebShop ? webShop : nil
        for work in sample.work {
            let entry = TimeEntry(workspace: workspace, start: work.start, end: work.end, block: block, note: work.note)
            context.insert(entry)
            entry.project = block.project
        }
    }
    for sample in v11Breaks {
        let plannedBreak = TimeBlock(
            .break, plannedStart: sample.start, plannedMinutes: sample.minutes, note: sample.name,
        )
        plannedBreak.id = sample.id
        plannedBreak.state = sample.startedAt == nil ? .planned : .done
        context.insert(plannedBreak)
    }
    context.insert(v11AcmeDayOff())
    try context.save()
    return context
}

/// Every block and entry in `context`, one line each, sorted, with every field the steps may touch.
func storeLines(_ context: ModelContext) throws -> [String] {
    let blocks = try context.fetch(FetchDescriptor<TimeBlock>()).map { block in
        "block \(block.id) \(block.kindRaw) \(block.stateRaw) \(block.workspace?.name ?? "-") "
            + "\(block.project?.name ?? "-") \(block.plannedStart) \(block.plannedMinutes) "
            + "\(block.keptPlannedStart.map { "\($0)" } ?? "-") \(block.keptPlannedMinutes.map(String.init) ?? "-") "
            + "'\(block.note)' \(block.entries?.count ?? 0)"
    }
    let entries = try context.fetch(FetchDescriptor<TimeEntry>()).map { entry in
        "entry \(entry.block?.id.uuidString ?? "-") \(entry.kindRaw) \(entry.workspace?.name ?? "-") "
            + "\(entry.project?.name ?? "-") \(entry.start) \(entry.end.map { "\($0)" } ?? "open") '\(entry.note)'"
    }
    return (blocks + entries).sorted()
}

/// `alert` as `break 12:00 <id>` or `Acme 15:00 <id>`, its moment on Prague's clock.
private func alertLine(_ alert: DueBlockAlert) -> String {
    let clock = prague.dateComponents([.hour, .minute], from: alert.date)
    let time = String(format: "%ld:%02ld", clock.hour ?? 0, clock.minute ?? 0)
    return "\(alert.isBreak ? "break" : alert.workspace) \(time) \(alert.block)"
}

/// A row of "Today" as a line.
private func todayLine(_ row: DayTimeline.Row) -> String {
    switch row {
    case let .planned(block): "planned \(blockLine(block))"
    case let .plannedBreak(plannedBreak): "planned break \(breakLine(plannedBreak))"
    case let .item(item):
        switch item.kind {
        case let .meeting(meeting): "meeting \(meeting.title)"
        case let .entry(entry): "entry \(entry.entry.workspace?.name ?? "")"
        case let .runningBlock(block, _): "block \(block.workspace?.name ?? "")"
        }
    }
}

/// `seconds` as whole minutes.
private func wholeMinutes(_ seconds: TimeInterval) -> Int {
    Int(seconds / 60)
}

/// What each reader of the plan shows for the sample day at ``v11Now``,
/// one line each: the day plan, the summary and Day off, the panel's offer,
/// "Today", the notifications, the command bar, the running block, and
/// History's plan read the next morning.
func readerLines(_ context: ModelContext) throws -> [String] {
    let now = v11Now
    let plan = try DayPlan(mondayMeetings, in: context, now: now)
    let planning = try PlanningDay(mondayMeetings, workingHours: nineToFive, in: context, now: now)
    let summary = try planning.summary()
    let dayOff = try DayOff(mondayMeetings, in: context, now: now, calendar: prague, workingHours: nineToFive)
    let due = try DuePlan(dayOff, in: context, calendar: prague)
    let timeline = try DayTimeline(
        day: now, entries: [], meetings: mondayMeetings, choices: bothCounted, in: context, now: now, calendar: prague,
    )
    let bar = BarCommand.planResults(for: "next", plan: due, dayOff: dayOff).map { result in
        guard case let .startPlanned(block) = result.action else { return "other" }
        return "start \(blockLine(block)) \(result.timeOff.map { "\($0)" } ?? "-")"
    }
    let engine = TimerEngine(context: context)
    let nextMorning = tuesday(9)
    let past = try PastPlan(
        MeetingDay(monday(12), in: prague, events: [], choices: CalendarChoices([])),
        log: DayLog(day: monday(0), in: context, now: nextMorning, calendar: prague), workingHours: nineToFive,
        in: context, now: nextMorning,
    )
    let columns = summary.workspaces.map {
        "\($0.workspace.name) \(wholeMinutes($0.planned))/\(wholeMinutes($0.done))"
    }
    let compared = past.comparison.workspaces.map {
        "\($0.workspace.name) \(wholeMinutes($0.planned))/\(wholeMinutes($0.done))"
    }
    let panel = due.panelOffer(isRunning: false, hasWorkspaces: true)
    return try [
        "blocks \(blockLines(plan.blocks)) missed \(blockLines(plan.missed)) empty \(plan.isEmpty)",
        "breaks \(breakLines(plan.breaks))",
        "summary \(wholeMinutes(summary.target)) planned \(wholeMinutes(summary.planned)) "
            + "meetings \(wholeMinutes(summary.meetings)) unplanned \(wholeMinutes(summary.unplanned)) "
            + "breaks \(wholeMinutes(summary.breaks)) outside \(wholeMinutes(summary.outsideHours))",
        "columns \(columns)",
        "day off \(planning.isDayOff) quiet \(dayOff.isQuiet)",
        "offered \(itemLine(due.offeredItem) ?? "-") panel \(itemLine(panel) ?? "-")",
        "ahead \(blockLines(due.ahead)) breaks ahead \(breakLines(due.breaksAhead))",
        "today \(timeline.rows(ahead: now, planned: due.ahead, breaks: due.plan.breaks).map(todayLine))",
        "announced \(due.announcements.map(alertLine)) alerts \(due.alerts(notifying: .standard).map(alertLine))",
        "next change \(due.nextChange(after: now).map { "\($0)" } ?? "-")",
        "bar \(due.offered.map(blockLine) ?? "-") \(bar)",
        "running \(engine.runningBlock()?.id.uuidString ?? "-") \(engine.settle(at: now).state)",
        "history \(past.blocks.map { "\(blockLine($0.block)) missed \($0.isMissed)" })",
        "compared \(compared) unplanned \(wholeMinutes(past.comparison.unplanned))",
    ]
}

/// The block in `context` whose id is `id`, of any kind.
func storedRecord(_ id: UUID, in context: ModelContext) throws -> TimeBlock {
    try #require(try context.fetch(FetchDescriptor<TimeBlock>(predicate: #Predicate { $0.id == id })).first)
}
