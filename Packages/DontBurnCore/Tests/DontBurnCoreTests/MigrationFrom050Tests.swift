@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #154: the update to 0.5.1 carries a store of version 9, as 0.5.0 left
// it, to the current version. A store that holds every model 0.5.0 keeps, with
// tracker accounts, issue links, review changes, worklog pushes, a meeting
// entry with its key, an accepted proposal, a day off and a plan with a block
// started from it, opens with each of them intact, and yesterday's total,
// today's plan and the review of a sent day read as before. 0.5.0 wrote the
// oldest store the app opens. Each store lives in a temporary folder that is
// removed afterwards.

/// What a store holds, one line per model, sorted, to compare before and after.
private func storeContents(_ context: ModelContext) throws -> [String] {
    let workspaces = try context.fetch(FetchDescriptor<Workspace>()).map {
        "workspace \($0.id) \($0.name) \($0.colorKey) \($0.sortOrder) \($0.isArchived)"
    }
    let projects = try context.fetch(FetchDescriptor<Project>()).map {
        "project \($0.id) \($0.name) \($0.workspace?.name ?? "-") \($0.trackerAccount?.displayName ?? "-")"
    }
    let blockLines = try blocks(context).map {
        "block \($0.id) \($0.plannedStart) \($0.plannedMinutes) \($0.state) \($0.workspace?.name ?? "-") "
            + "\($0.project?.name ?? "-") \($0.issueLink?.key ?? "-")"
    }
    let entryLines = try entries(context).map {
        "entry \($0.id) \($0.start) \($0.end.map { "\($0)" } ?? "…") \($0.kind) \($0.source) "
            + "\($0.workspace?.name ?? "-") \($0.project?.name ?? "-") \($0.block?.id.uuidString ?? "-") "
            + "\($0.issueLink?.key ?? "-") \($0.note)"
    }
    let changes = try context.fetch(FetchDescriptor<ReviewChange>()).map {
        "change \($0.id) \($0.day) \($0.issueKey ?? "-") \($0.minutes.map(String.init) ?? "-") \($0.comment)"
    }
    let pushes = try context.fetch(FetchDescriptor<WorklogPush>()).map {
        "push \($0.id) \($0.day) \($0.issueKey) \($0.worklogID ?? "-") \($0.sentSeconds) \($0.sentComment) "
            + "\($0.isOutcomeUnknown) \($0.failureRaw ?? "-")"
    }
    return (workspaces + projects + blockLines + entryLines + changes + pushes).sorted()
}

/// What ``storeContents(_:)`` leaves out of the fields version 9 has, one line each, sorted.
private func remainingContents(_ context: ModelContext) throws -> [String] {
    let accounts = try context.fetch(FetchDescriptor<TrackerAccount>()).map {
        "account \($0.id) \($0.kindRaw) \($0.baseAddress) \($0.displayName) \($0.keychainItemID)"
    }
    let presets = try context.fetch(FetchDescriptor<FocusPreset>()).map {
        "preset \($0.id) \($0.name) \($0.focusMinutes) \($0.breakMinutes) \($0.longBreakMinutes) "
            + "\($0.roundsBeforeLongBreak) \($0.resumesAfterBreak)"
    }
    let workspaces = try context.fetch(FetchDescriptor<Workspace>()).map {
        "workspace \($0.id) \($0.defaultBlockMinutes) \($0.roundingStepMinutes) \($0.breaksCount) "
            + "\($0.focusPreset?.id.uuidString ?? "-")"
    }
    let projects = try context.fetch(FetchDescriptor<Project>()).map {
        "project \($0.id) \($0.sortOrder) \($0.isArchived) \($0.isTimeTracked) \($0.trackerScope ?? "-") "
            + "\($0.trackerAccount?.id.uuidString ?? "-")"
    }
    let blockLines = try blocks(context).map {
        "block \($0.id) \($0.keptPlannedStart.map { "\($0)" } ?? "-") \($0.keptPlannedMinutes.map(String.init) ?? "-") "
            + "\($0.focusMinutes) \($0.breakMinutes) \($0.longBreakMinutes) \($0.roundsBeforeLongBreak) "
            + "\($0.resumesAfterBreak) \($0.focusPreset?.id.uuidString ?? "-")"
    }
    let entryLines = try entries(context).map {
        "entry \($0.id) \($0.calendarEventKey ?? "-") \($0.plannedMinutes.map(String.init) ?? "-")"
    }
    let links = try context.fetch(FetchDescriptor<IssueLink>()).map {
        "link \($0.id) \($0.trackerKindRaw ?? "-") \($0.key) \($0.title) \($0.webAddress ?? "-") "
            + "\($0.trackerAccount?.id.uuidString ?? "-") \($0.block?.id.uuidString ?? "-") "
            + "\($0.entry?.id.uuidString ?? "-")"
    }
    let changes = try context.fetch(FetchDescriptor<ReviewChange>()).map {
        "change \($0.id) \($0.projectID) \($0.isLeftOut)"
    }
    let pushes = try context.fetch(FetchDescriptor<WorklogPush>()).map {
        "push \($0.id) \($0.projectID) \($0.trackerAccountID) \($0.trackedSeconds) \($0.sentStart) "
            + "\($0.sentAt.map { "\($0)" } ?? "-")"
    }
    let timeOff = try context.fetch(FetchDescriptor<TimeOff>()).map {
        "off \($0.id) \($0.workspaceID?.uuidString ?? "-") \($0.start) \($0.end) \($0.sourceRaw) "
            + "\($0.isWorkedAnyway) \($0.calendarEventKey ?? "-")"
    }
    let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>()).map {
        "accepted \($0.id) \($0.day) \($0.projectID) \($0.issueKey) \($0.minutes) \($0.start)"
    }
    return (accounts + presets + workspaces + projects + blockLines + entryLines + links + changes + pushes
        + timeOff + accepted).sorted()
}

/// What Today, the plan and Time review read from `context` at `now`: yesterday's total and
/// each workspace's, today's planned blocks, and the review of the day two days before,
/// which holds the sent worklogs, with each row's state.
private func shownContents(_ context: ModelContext, now: Date) throws -> [String] {
    let yesterday = try DayLog(
        day: DayLog.day(before: now, calendar: prague), in: context, now: now, calendar: prague,
    )
    let totals = ["yesterday \(yesterday.total)"]
        + yesterday.totals.map { "yesterday \($0.workspace.name) \($0.tracked)" }
    let day = MeetingDay(now, in: prague, events: [], choices: CalendarChoices([]))
    let plan = try blockLines(DayPlan(day, in: context, now: now).blocks).map { "plan \($0)" }
    let sentDay = try #require(prague.date(byAdding: .day, value: -2, to: now))
    let review = try TimeReview(day: sentDay, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
    return totals + plan + reviewLines(review) + stateLines(review)
}

/// A store read three ways: ``storeContents(_:)``, ``remainingContents(_:)`` and ``shownContents(_:now:)``.
private struct StoreReading: Equatable {
    let stored: [String]
    let remaining: [String]
    let shown: [String]

    init(_ context: ModelContext, now: Date) throws {
        stored = try storeContents(context)
        remaining = try remainingContents(context)
        shown = try shownContents(context, now: now)
    }
}

/// The sample set at `now` as a 0.5.0 store in `folder`, and what it holds, read in the
/// models of today: the sample with its history, review and worklogs, the meeting entry
/// keyed to its calendar event, Acme's day off by hand, one accepted proposal, and the
/// first planned block after `now` started from the plan, so it runs and keeps its plan.
/// The workspaces have no hours of their own, which version 9 can't hold.
private func write050Store(in folder: URL, now: Date) throws -> StoreReading {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try SampleData.seedReview(into: sample, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: sample, now: now, calendar: prague)
    for workspace in try sample.fetch(FetchDescriptor<Workspace>()) {
        workspace.workingHours = nil
    }
    let meeting = try #require(try entries(sample).first { $0.kind == .meeting && $0.source == .calendar })
    meeting.calendarEventKey = "sample-globex-sync"
    let acme = try #require(try sample.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
    try TimeOffPlanner(context: sample).takeDayOff(now, in: prague, for: acme)
    let webShop = try #require(try sample.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
    let accepted = AcceptedProposal(day: prague.startOfDay(for: now), projectID: webShop.id, issueKey: "ACM-436")
    accepted.minutes = 75
    accepted.start = now.addingTimeInterval(-3600)
    sample.insert(accepted)
    let planned = try #require(try blocks(sample).first { $0.state == .planned && $0.plannedStart > now })
    try TimerEngine(context: sample).start(planned: planned, at: planned.plannedStart.addingTimeInterval(600))
    try sample.save()

    try write050Copy(of: sample, in: folder)
    return try StoreReading(sample, now: now)
}

@Test func `a 0.5.0 store with every model it keeps opens in the current version with each record intact`() throws {
    let now = local(12, 8, 14)
    try withTemporaryFolder { folder in
        let written = try write050Store(in: folder.url, now: now)
        #expect(written.stored.count > 100)
        for kind in ["account ", "link ", "change ", "push ", "off ", "accepted "] {
            #expect(written.remaining.contains { $0.hasPrefix(kind) }, "\(kind)")
        }
        #expect(written.remaining.contains { $0.hasPrefix("entry ") && $0.contains(" sample-globex-sync ") })
        #expect(written.remaining.count { $0.hasPrefix("block ") && !$0.contains(" - - ") } == 1)
        #expect(written.shown.contains { $0.hasPrefix("plan ") })
        #expect(!written.shown.contains("yesterday 0.0"))

        for _ in 1 ... 2 {
            // Opened twice: the second time, the store is already at the current version.
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try StoreReading(context, now: now) == written)
            let all = try context.fetch(FetchDescriptor<TimeBlock>())
            #expect(all.count == written.stored.count { $0.hasPrefix("block ") })
            #expect(all.allSatisfy { $0.kind == .work && $0.note.isEmpty && $0.calendarEventKey == nil })
            #expect(try context.fetch(FetchDescriptor<Workspace>()).allSatisfy { $0.workingHours == nil })
        }
    }
}
