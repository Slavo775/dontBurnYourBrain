@testable import DontBurnCore
import Foundation
import SwiftData

// A store of version 9 takes only the models of version 9, so the tests of the
// migration from there build the sample set in the current models, in memory,
// and write a copy of it in those of that version.

/// Writes into `folder` a copy of everything in `source` that a store of
/// 0.5.0 holds, as 0.5.0 wrote it, a store of version 9: each record with the
/// same identifier, fields and links.
func write050Copy(of source: ModelContext, in folder: URL) throws {
    var copy = try Version9Copy(source: source, context: storeContext(SchemaV9.self, in: folder))
    try copy.copyAccountsAndPresets()
    try copy.copyWorkspacesAndProjects()
    try copy.copyBlocksAndEntries()
    try insertUnlinkedCopies(of: source, into: copy.context)
    try copy.context.save()
}

/// Writes into `folder` the sample set at `now`, with its history, review
/// and worklogs, as 0.5.0 stored it.
func writeSample050Store(in folder: URL, now: Date) throws {
    let sample = try ModelContext(ModelStore.inMemory())
    try SampleData.seed(into: sample, now: now)
    try SampleData.seedHistory(into: sample, now: now, calendar: prague)
    try SampleData.seedReview(into: sample, now: now, calendar: prague)
    try SampleData.seedWorklogs(into: sample, now: now, calendar: prague)
    try sample.save()
    try write050Copy(of: sample, in: folder)
}

/// A copy of `source` into `context` as models of version 9, with the copies
/// made so far, by their original's identifier.
private struct Version9Copy {
    let source: ModelContext
    let context: ModelContext
    var accounts: [UUID: SchemaV9.TrackerAccount] = [:]
    var presets: [UUID: SchemaV9.FocusPreset] = [:]
    var workspaces: [UUID: SchemaV9.Workspace] = [:]
    var projects: [UUID: SchemaV9.Project] = [:]
    var blocks: [UUID: SchemaV9.TimeBlock] = [:]

    mutating func copyAccountsAndPresets() throws {
        for old in try source.fetch(FetchDescriptor<TrackerAccount>()) {
            let copy = SchemaV9.TrackerAccount(
                kind: old.kind, baseAddress: old.baseAddress, displayName: old.displayName,
            )
            copy.id = old.id
            copy.kindRaw = old.kindRaw
            copy.keychainItemID = old.keychainItemID
            context.insert(copy)
            accounts[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<FocusPreset>()) {
            let copy = SchemaV9.FocusPreset(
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
            let copy = SchemaV9.Workspace(name: old.name, color: old.color, sortOrder: old.sortOrder)
            copy.id = old.id
            copy.colorKey = old.colorKey
            copy.isArchived = old.isArchived
            copy.defaultBlockMinutes = old.defaultBlockMinutes
            copy.roundingStepMinutes = old.roundingStepMinutes
            copy.breaksCount = old.breaksCount
            context.insert(copy)
            copy.focusPreset = old.focusPreset.flatMap { presets[$0.id] }
            workspaces[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<Project>()) {
            let copy = SchemaV9.Project(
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

    mutating func copyBlocksAndEntries() throws {
        for old in try source.fetch(FetchDescriptor<TimeBlock>()) {
            let copy = SchemaV9.TimeBlock(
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
            context.insert(copy)
            copy.workspace = old.workspace.flatMap { workspaces[$0.id] }
            copy.project = old.project.flatMap { projects[$0.id] }
            copy.focusPreset = old.focusPreset.flatMap { presets[$0.id] }
            copy.issueLink = linkCopy(of: old.issueLink)
            blocks[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<TimeEntry>()) {
            let copy = SchemaV9.TimeEntry(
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
    }

    /// A copy of `old` in `context`, or `nil` for none.
    func linkCopy(of old: IssueLink?) -> SchemaV9.IssueLink? {
        guard let old else { return nil }
        let copy = SchemaV9.IssueLink(old.issue, from: old.trackerAccount.flatMap { accounts[$0.id] })
        copy.id = old.id
        copy.trackerKindRaw = old.trackerKindRaw
        copy.webAddress = old.webAddress
        context.insert(copy)
        return copy
    }
}

/// Copies the records of `source` that no other is linked to, the review
/// changes, worklog pushes, days off and accepted proposals, into `context`, a
/// context of version 9 to 16. A review change and a day off are the same models
/// there as now, a push says nothing there of whose time it holds, and an
/// accepted proposal of no account.
func insertUnlinkedCopies(of source: ModelContext, into context: ModelContext) throws {
    for old in try source.fetch(FetchDescriptor<ReviewChange>()) {
        let copy = ReviewChange(day: old.day, projectID: old.projectID, issueKey: old.issueKey)
        copy.id = old.id
        copy.minutes = old.minutes
        copy.comment = old.comment
        copy.isLeftOut = old.isLeftOut
        context.insert(copy)
    }
    for old in try source.fetch(FetchDescriptor<WorklogPush>()) {
        let copy = SchemaV9.WorklogPush(
            day: old.day, projectID: old.projectID, issueKey: old.issueKey, trackerAccountID: old.trackerAccountID,
        )
        copy.id = old.id
        copy.worklogID = old.worklogID
        copy.trackedSeconds = old.trackedSeconds
        copy.sentSeconds = old.sentSeconds
        copy.sentComment = old.sentComment
        copy.sentStart = old.sentStart
        copy.isOutcomeUnknown = old.isOutcomeUnknown
        copy.failureRaw = old.failureRaw
        copy.sentAt = old.sentAt
        context.insert(copy)
    }
    for old in try source.fetch(FetchDescriptor<TimeOff>()) {
        let copy = TimeOff(
            workspaceID: old.workspaceID, start: old.start, end: old.end, source: old.source,
            calendarEventKey: old.calendarEventKey,
        )
        copy.id = old.id
        copy.sourceRaw = old.sourceRaw
        copy.isWorkedAnyway = old.isWorkedAnyway
        context.insert(copy)
    }
    for old in try source.fetch(FetchDescriptor<AcceptedProposal>()) {
        let copy = SchemaV9.AcceptedProposal(day: old.day, projectID: old.projectID, issueKey: old.issueKey)
        copy.id = old.id
        copy.minutes = old.minutes
        copy.start = old.start
        context.insert(copy)
    }
}
