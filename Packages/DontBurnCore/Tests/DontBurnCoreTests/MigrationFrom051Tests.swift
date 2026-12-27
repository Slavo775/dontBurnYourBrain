@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #208: a main store as 0.5.1 writes it, version 14 by 0.5.1's own
// migration plan, with every model and the data 0.5.1 added, opens in the
// current version, twice, with every record and every reading as it was,
// and nothing of what version 15 adds. Each store lives in a temporary
// folder that is removed afterwards.

/// The migration plan of v0.5.1, which knew versions 1 to 14.
private enum Released051Plan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [
            SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self,
            SchemaV8.self, SchemaV9.self, SchemaV10.self, SchemaV11.self, SchemaV12.self, SchemaV13.self,
            SchemaV14.self,
        ]
    }

    static var stages: [MigrationStage] {
        [
            .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
            .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
            .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
            .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
            .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
            .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self),
            .lightweight(fromVersion: SchemaV7.self, toVersion: SchemaV8.self),
            .lightweight(fromVersion: SchemaV8.self, toVersion: SchemaV9.self),
            .lightweight(fromVersion: SchemaV9.self, toVersion: SchemaV10.self),
            .lightweight(fromVersion: SchemaV10.self, toVersion: SchemaV11.self),
            .lightweight(fromVersion: SchemaV11.self, toVersion: SchemaV12.self),
            .custom(
                fromVersion: SchemaV12.self, toVersion: SchemaV13.self, willMigrate: SchemaV12.foldBreaks(in:),
                didMigrate: nil,
            ),
            .lightweight(fromVersion: SchemaV13.self, toVersion: SchemaV14.self),
        ]
    }
}

/// Copies every record of `source`, a context of the current version, into
/// `context`, a context of version 14, field by field.
private struct Version14Copy {
    let source: ModelContext
    let context: ModelContext
    var accounts: [UUID: SchemaV14.TrackerAccount] = [:]
    var presets: [UUID: SchemaV14.FocusPreset] = [:]
    var workspaces: [UUID: SchemaV14.Workspace] = [:]
    var projects: [UUID: SchemaV14.Project] = [:]
    var blocks: [UUID: SchemaV14.TimeBlock] = [:]

    mutating func copyAccountsAndPresets() throws {
        for old in try source.fetch(FetchDescriptor<TrackerAccount>()) {
            let copy = SchemaV14.TrackerAccount(
                kind: old.kind, baseAddress: old.baseAddress, displayName: old.displayName,
            )
            copy.id = old.id
            copy.kindRaw = old.kindRaw
            copy.keychainItemID = old.keychainItemID
            context.insert(copy)
            accounts[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<FocusPreset>()) {
            let copy = SchemaV14.FocusPreset(
                name: old.name, focusMinutes: old.focusMinutes, breakMinutes: old.breakMinutes,
                longBreakMinutes: old.longBreakMinutes, roundsBeforeLongBreak: old.roundsBeforeLongBreak,
                resumesAfterBreak: old.resumesAfterBreak,
            )
            copy.id = old.id
            context.insert(copy)
            presets[old.id] = copy
        }
    }

    mutating func copyWorkspacesAndProjects() throws {
        for old in try source.fetch(FetchDescriptor<Workspace>()) {
            let copy = SchemaV14.Workspace(name: old.name, color: old.color, sortOrder: old.sortOrder)
            copy.id = old.id
            copy.colorKey = old.colorKey
            copy.isArchived = old.isArchived
            copy.defaultBlockMinutes = old.defaultBlockMinutes
            copy.roundingStepMinutes = old.roundingStepMinutes
            copy.breaksCount = old.breaksCount
            copy.workingHoursStart = old.workingHoursStart
            copy.workingHoursEnd = old.workingHoursEnd
            context.insert(copy)
            copy.focusPreset = old.focusPreset.flatMap { presets[$0.id] }
            workspaces[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<Project>()) {
            let copy = SchemaV14.Project(
                name: old.name, workspace: nil, isTimeTracked: old.isTimeTracked, sortOrder: old.sortOrder,
            )
            copy.id = old.id
            copy.isArchived = old.isArchived
            copy.trackerScope = old.trackerScope
            context.insert(copy)
            copy.workspace = old.workspace.flatMap { workspaces[$0.id] }
            copy.trackerAccount = old.trackerAccount.flatMap { accounts[$0.id] }
            projects[old.id] = copy
        }
    }

    mutating func copyBlocks() throws {
        for old in try source.fetch(FetchDescriptor<TimeBlock>()) {
            let copy = SchemaV14.TimeBlock(
                workspace: nil, plannedStart: old.plannedStart, plannedMinutes: old.plannedMinutes, state: old.state,
            )
            copy.id = old.id
            copy.stateRaw = old.stateRaw
            copy.focusMinutes = old.focusMinutes
            copy.breakMinutes = old.breakMinutes
            copy.longBreakMinutes = old.longBreakMinutes
            copy.roundsBeforeLongBreak = old.roundsBeforeLongBreak
            copy.resumesAfterBreak = old.resumesAfterBreak
            copy.keptPlannedStart = old.keptPlannedStart
            copy.keptPlannedMinutes = old.keptPlannedMinutes
            copy.kindRaw = old.kindRaw
            copy.note = old.note
            copy.calendarEventKey = old.calendarEventKey
            context.insert(copy)
            copy.workspace = old.workspace.flatMap { workspaces[$0.id] }
            copy.project = old.project.flatMap { projects[$0.id] }
            copy.focusPreset = old.focusPreset.flatMap { presets[$0.id] }
            copy.issueLink = linkCopy(of: old.issueLink)
            blocks[old.id] = copy
        }
    }

    func copyEntriesAndProposals() throws {
        for old in try source.fetch(FetchDescriptor<TimeEntry>()) {
            let copy = SchemaV14.TimeEntry(
                workspace: nil, start: old.start, end: old.end, kind: old.kind, source: old.source, note: old.note,
            )
            copy.id = old.id
            copy.kindRaw = old.kindRaw
            copy.sourceRaw = old.sourceRaw
            copy.plannedMinutes = old.plannedMinutes
            copy.calendarEventKey = old.calendarEventKey
            context.insert(copy)
            copy.workspace = old.workspace.flatMap { workspaces[$0.id] }
            copy.project = old.project.flatMap { projects[$0.id] }
            copy.block = old.block.flatMap { blocks[$0.id] }
            copy.issueLink = linkCopy(of: old.issueLink)
        }
        // A review change, a worklog push and a day off, then what he accepted
        // from a proposal, which had no account there.
        try insertUnchangedCopies(of: source, into: context)
        for old in try source.fetch(FetchDescriptor<AcceptedProposal>()) {
            let copy = SchemaV8.AcceptedProposal(day: old.day, projectID: old.projectID, issueKey: old.issueKey)
            copy.id = old.id
            copy.minutes = old.minutes
            copy.start = old.start
            context.insert(copy)
        }
    }

    func linkCopy(of old: IssueLink?) -> SchemaV14.IssueLink? {
        guard let old else { return nil }
        let copy = SchemaV14.IssueLink(old.issue, from: old.trackerAccount.flatMap { accounts[$0.id] })
        copy.id = old.id
        copy.trackerKindRaw = old.trackerKindRaw
        copy.webAddress = old.webAddress
        context.insert(copy)
        return copy
    }
}

/// Every record in `context`, one line each with every field version 14
/// keeps, its relationships by identifier, sorted.
func storeRecordLines(_ context: ModelContext) throws -> [String] {
    let accounts = try context.fetch(FetchDescriptor<TrackerAccount>()).map {
        "account \($0.id) \($0.kindRaw) \($0.baseAddress) \($0.displayName) \($0.keychainItemID)"
    }
    let presets = try context.fetch(FetchDescriptor<FocusPreset>()).map {
        "preset \($0.id) \($0.name) \($0.focusMinutes) \($0.breakMinutes) \($0.longBreakMinutes) "
            + "\($0.roundsBeforeLongBreak) \($0.resumesAfterBreak)"
    }
    let workspaces = try context.fetch(FetchDescriptor<Workspace>()).map {
        "workspace \($0.id) \($0.name) \($0.colorKey) \($0.sortOrder) \($0.isArchived) \($0.defaultBlockMinutes) "
            + "\($0.roundingStepMinutes) \($0.breaksCount) \($0.workingHoursStart.map(String.init) ?? "-") "
            + "\($0.workingHoursEnd.map(String.init) ?? "-") \($0.focusPreset?.id.uuidString ?? "-")"
    }
    let projects = try context.fetch(FetchDescriptor<Project>()).map {
        "project \($0.id) \($0.name) \($0.sortOrder) \($0.isArchived) \($0.isTimeTracked) \($0.trackerScope ?? "-") "
            + "\($0.workspace?.id.uuidString ?? "-") \($0.trackerAccount?.id.uuidString ?? "-")"
    }
    let blocks = try context.fetch(FetchDescriptor<TimeBlock>()).map {
        "block \($0.id) \($0.kindRaw) \($0.stateRaw) \($0.plannedStart) \($0.plannedMinutes) '\($0.note)' "
            + "\($0.calendarEventKey ?? "-") \($0.keptPlannedStart.map { "\($0)" } ?? "-") "
            + "\($0.keptPlannedMinutes.map(String.init) ?? "-") \($0.focusMinutes) \($0.breakMinutes) "
            + "\($0.longBreakMinutes) \($0.roundsBeforeLongBreak) \($0.resumesAfterBreak) "
            + "\($0.workspace?.id.uuidString ?? "-") \($0.project?.id.uuidString ?? "-") "
            + "\($0.focusPreset?.id.uuidString ?? "-") \($0.issueLink?.id.uuidString ?? "-")"
    }
    let entries = try context.fetch(FetchDescriptor<TimeEntry>()).map {
        "entry \($0.id) \($0.kindRaw) \($0.sourceRaw) \($0.start) \($0.end.map { "\($0)" } ?? "…") '\($0.note)' "
            + "\($0.plannedMinutes.map(String.init) ?? "-") \($0.calendarEventKey ?? "-") "
            + "\($0.workspace?.id.uuidString ?? "-") \($0.project?.id.uuidString ?? "-") "
            + "\($0.block?.id.uuidString ?? "-") \($0.issueLink?.id.uuidString ?? "-")"
    }
    return try (accounts + presets + workspaces + projects + blocks + entries + otherRecordLines(context)).sorted()
}

/// The records of ``storeRecordLines(_:)`` but the accounts, presets, workspaces,
/// projects, blocks and entries.
private func otherRecordLines(_ context: ModelContext) throws -> [String] {
    let links = try context.fetch(FetchDescriptor<IssueLink>()).map {
        "link \($0.id) \($0.trackerKindRaw ?? "-") \($0.key) \($0.title) \($0.webAddress ?? "-") "
            + "\($0.trackerAccount?.id.uuidString ?? "-") \($0.block?.id.uuidString ?? "-") "
            + "\($0.entry?.id.uuidString ?? "-")"
    }
    let changes = try context.fetch(FetchDescriptor<ReviewChange>()).map {
        "change \($0.id) \($0.day) \($0.projectID) \($0.issueKey ?? "-") \($0.minutes.map(String.init) ?? "-") "
            + "\($0.comment) \($0.isLeftOut)"
    }
    let pushes = try context.fetch(FetchDescriptor<WorklogPush>()).map {
        "push \($0.id) \($0.day) \($0.projectID) \($0.issueKey) \($0.trackerAccountID) \($0.worklogID ?? "-") "
            + "\($0.trackedSeconds) \($0.sentSeconds) \($0.sentComment) \($0.sentStart) \($0.isOutcomeUnknown) "
            + "\($0.failureRaw ?? "-") \($0.sentAt.map { "\($0)" } ?? "-")"
    }
    let timeOff = try context.fetch(FetchDescriptor<TimeOff>()).map {
        "off \($0.id) \($0.workspaceID?.uuidString ?? "-") \($0.start) \($0.end) \($0.sourceRaw) "
            + "\($0.isWorkedAnyway) \($0.calendarEventKey ?? "-")"
    }
    let accepted = try context.fetch(FetchDescriptor<AcceptedProposal>()).map {
        "accepted \($0.id) \($0.day) \($0.projectID) \($0.issueKey) \($0.minutes) \($0.start)"
    }
    return links + changes + pushes + timeOff + accepted
}

/// The meeting Acme counted for today in 0.5.1, from 17:00 to 17:30.
private let countedWeekly = calendarEvent("Acme weekly", tuesday(17), tuesday(17, 30))

/// What the readers show at `now`: yesterday's totals, today's plan with
/// its breaks, the running block and the slot of ``countedWeekly``, and
/// Time review's rows of the sample's review day, two days before.
func shownLines(_ context: ModelContext, now: Date) throws -> [String] {
    let yesterday = try DayLog(
        day: DayLog.day(before: now, calendar: prague), in: context, now: now, calendar: prague,
    )
    let totals = ["yesterday \(yesterday.total)"]
        + yesterday.totals.map { "yesterday \($0.workspace.name) \($0.tracked)" }
    let acme = try #require(try context.fetch(FetchDescriptor<Workspace>()).first { $0.name == "Acme" })
    let day = MeetingDay(now, in: prague, events: [countedWeekly], choices: counting((acmeTeam, acme.id)))
    let plan = try DayPlan(day, in: context, now: now)
    let today = plan.blocks.map { "plan \(blockLine($0)) '\($0.note)'" }
        + plan.breaks.map { "break \($0.plannedStart) \($0.plannedMinutes) '\($0.note)'" }
        + ["running \(plan.running.map { "\($0)" } ?? "-") \(plan.runningWorkspace?.name ?? "-")"]
        + ["slot \(plan.meetingSlots.workspace(for: countedWeekly)?.name ?? "-")"]
    let reviewDay = try #require(prague.date(byAdding: .day, value: -2, to: now))
    let review = try TimeReview(day: reviewDay, in: context, now: now, calendar: prague, keepsTime: sampleKeepsTime)
    return totals + today + reviewLines(review) + stateLines(review)
}

/// The sample set at `now` with what 0.5.1 adds to it, in memory: workspace
/// hours, a lunch break, a note on a planned block, a counted meeting slot,
/// a meeting entry with its key and note, a day off, an accepted proposal,
/// and a Globex block started late from the plan, which keeps its planned
/// start and minutes and Globex's rhythm.
private func sample051(now: Date) throws -> ModelContext {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now, calendar: prague)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try SampleData.seedReview(into: sample, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: sample, now: now, calendar: prague)
    let meeting = try #require(try entries(sample).first { $0.kind == .meeting && $0.source == .calendar })
    meeting.calendarEventKey = "sample-globex-sync"
    meeting.note = "Globex sync"
    let workspaces = try sample.fetch(FetchDescriptor<Workspace>())
    let acme = try #require(workspaces.first { $0.name == "Acme" })
    let personal = try #require(workspaces.first { $0.name == "Personal" })
    let globex = try #require(workspaces.first { $0.name == "Globex" })
    let rhythm = try #require(try sample.fetch(FetchDescriptor<FocusPreset>()).first { $0.longBreakMinutes > 0 })
    globex.focusPreset = rhythm
    try TimerEngine(context: sample).count(countedWeekly, for: acme.id, at: now)
    let tomorrow = try #require(prague.date(byAdding: .day, value: 1, to: now))
    try TimeOffPlanner(context: sample).takeDayOff(tomorrow, in: prague, for: personal)
    let webShop = try #require(try sample.fetch(FetchDescriptor<Project>()).first { $0.name == "Web shop" })
    let accepted = AcceptedProposal(day: prague.startOfDay(for: now), projectID: webShop.id, issueKey: "ACM-436")
    accepted.minutes = 75
    accepted.start = now.addingTimeInterval(-3600)
    sample.insert(accepted)
    let planned = try blocks(sample).filter { $0.state == .planned && $0.plannedStart > now }
    try #require(planned.count == 2)
    planned[0].follow(rhythm)
    planned[1].note = "Release notes"
    try TimerEngine(context: sample).start(planned: planned[0], at: planned[0].plannedStart.addingTimeInterval(600))
    try sample.save()
    return sample
}

/// Writes ``sample051(now:)`` into `folder` as 0.5.1 does, a store of
/// version 14 by its own plan, and returns what the sample holds and shows.
func write051Store(in folder: URL, now: Date) throws -> (records: [String], shown: [String]) {
    let sample = try sample051(now: now)
    let schema = Schema(versionedSchema: SchemaV14.self)
    let configuration = ModelConfiguration(
        schema: schema, url: folder.appending(path: ModelStore.fileName), cloudKitDatabase: .none,
    )
    let released = try ModelContext(
        ModelContainer(for: schema, migrationPlan: Released051Plan.self, configurations: configuration),
    )
    var copy = Version14Copy(source: sample, context: released)
    try copy.copyAccountsAndPresets()
    try copy.copyWorkspacesAndProjects()
    try copy.copyBlocks()
    try copy.copyEntriesAndProposals()
    try released.save()
    return try (storeRecordLines(sample), shownLines(sample, now: now))
}

@Test func `a 0.5.1 store with every model and its data opens in the current version twice with each record intact`(
) throws {
    let now = tuesday(10)
    try withTemporaryFolder { folder in
        let written = try write051Store(in: folder.url, now: now)
        #expect(written.records.count > 100)
        for kind in ["account ", "preset ", "link ", "change ", "push ", "off ", "accepted "] {
            #expect(written.records.contains { $0.hasPrefix(kind) }, "\(kind)")
        }
        #expect(written.records.contains { $0.hasPrefix("workspace ") && $0.contains(" 420 540 ") })
        #expect(written.records.contains { $0.contains(" break planned ") && $0.contains(" 'Lunch' ") })
        let slot = " meeting planned \(countedWeekly.start) 30 '' \(countedWeekly.key) "
        #expect(written.records.contains { $0.contains(slot) })
        #expect(written.records.contains { $0.hasPrefix("entry ") && $0.contains(" 'Globex sync' ") })
        #expect(written.records.contains { $0.contains(" 'Release notes' ") })
        #expect(written.shown.contains { $0.hasPrefix("plan ") && $0.hasSuffix(" 'Release notes'") })
        #expect(written.shown.contains { $0.hasPrefix("break ") && $0.hasSuffix(" 'Lunch'") })
        #expect(written.shown.contains("slot Acme"))
        #expect(written.records.contains { $0.contains(" work running ") && $0.contains(" 25 5 15 4 true ") })
        #expect(!written.shown.contains("running - -"))
        #expect(!written.shown.contains("yesterday 0.0"))

        for _ in 1 ... 2 {
            let context = try ModelContext(ModelStore.onDisk(in: folder.url))
            #expect(try storeRecordLines(context) == written.records)
            #expect(try shownLines(context, now: now) == written.shown)
            let all = try context.fetch(FetchDescriptor<TimeBlock>())
            #expect(all.count == written.records.count { $0.hasPrefix("block ") })
            #expect(all.allSatisfy {
                $0.roomOriginalID == nil && $0.roomOriginalStart == nil && $0.roomOriginalMinutes == nil
                    && $0.roomMeetingKeys == nil && $0.roomUndoneKeys == nil && $0.state != .hidden
            })
        }
    }
}
