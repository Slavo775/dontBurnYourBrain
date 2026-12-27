@testable import DontBurnCore
import Foundation
import SwiftData

// A store of version 3 or 4 takes only the models of version 3, and a store of
// version 6 to 8 only those of version 6, so the tests of migrations from there
// build the sample set in the current models, in memory, and write a copy of it
// in the models of that version.

/// Inserts into `context`, a context of version 3 or 4, a copy of every
/// tracker account, preset, workspace, project, block, entry and issue link in
/// `source`, as models of version 3 with the same identifiers, fields and links.
func insertVersion3Copy(of source: ModelContext, into context: ModelContext) throws {
    var copy = Version3Copy(source: source, context: context)
    try copy.copyAccountsAndPresets()
    try copy.copyWorkspacesAndProjects()
    try copy.copyBlocksAndEntries()
}

/// A copy of `source` into `context` as models of version 3, with the copies
/// made so far, by their original's identifier.
private struct Version3Copy {
    let source: ModelContext
    let context: ModelContext
    var accounts: [UUID: SchemaV3.TrackerAccount] = [:]
    var presets: [UUID: SchemaV3.FocusPreset] = [:]
    var workspaces: [UUID: SchemaV3.Workspace] = [:]
    var projects: [UUID: SchemaV3.Project] = [:]
    var blocks: [UUID: SchemaV3.TimeBlock] = [:]

    mutating func copyAccountsAndPresets() throws {
        for old in try source.fetch(FetchDescriptor<TrackerAccount>()) {
            let copy = SchemaV3.TrackerAccount(
                kind: old.kind, baseAddress: old.baseAddress, displayName: old.displayName,
            )
            copy.id = old.id
            copy.kindRaw = old.kindRaw
            copy.keychainItemID = old.keychainItemID
            context.insert(copy)
            accounts[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<FocusPreset>()) {
            let copy = SchemaV3.FocusPreset(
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
            let copy = SchemaV3.Workspace(name: old.name, color: old.color, sortOrder: old.sortOrder)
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
            let copy = SchemaV3.Project(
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
            let copy = SchemaV3.TimeBlock(
                workspace: nil, plannedStart: old.plannedStart, plannedMinutes: old.plannedMinutes, state: old.state,
            )
            copy.id = old.id
            copy.stateRaw = old.stateRaw
            copy.focusMinutes = old.focusMinutes
            copy.breakMinutes = old.breakMinutes
            copy.longBreakMinutes = old.longBreakMinutes
            copy.roundsBeforeLongBreak = old.roundsBeforeLongBreak
            copy.resumesAfterBreak = old.resumesAfterBreak
            context.insert(copy)
            copy.workspace = old.workspace.flatMap { workspaces[$0.id] }
            copy.project = old.project.flatMap { projects[$0.id] }
            copy.focusPreset = old.focusPreset.flatMap { presets[$0.id] }
            copy.issueLink = linkCopy(of: old.issueLink)
            blocks[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<TimeEntry>()) {
            let copy = SchemaV3.TimeEntry(
                workspace: nil, start: old.start, end: old.end, kind: old.kind, source: old.source, note: old.note,
            )
            copy.id = old.id
            copy.kindRaw = old.kindRaw
            copy.sourceRaw = old.sourceRaw
            copy.plannedMinutes = old.plannedMinutes
            context.insert(copy)
            copy.workspace = old.workspace.flatMap { workspaces[$0.id] }
            copy.project = old.project.flatMap { projects[$0.id] }
            copy.block = old.block.flatMap { blocks[$0.id] }
            copy.issueLink = linkCopy(of: old.issueLink)
        }
    }

    /// A copy of `old` in `context`, or `nil` for none.
    func linkCopy(of old: IssueLink?) -> SchemaV3.IssueLink? {
        guard let old else { return nil }
        let copy = SchemaV3.IssueLink(old.issue, from: old.trackerAccount.flatMap { accounts[$0.id] })
        copy.id = old.id
        copy.trackerKindRaw = old.trackerKindRaw
        copy.webAddress = old.webAddress
        context.insert(copy)
        return copy
    }
}

/// Inserts into `context`, a context of version 6, 7 or 8, a copy of
/// everything in `source` that such a store takes: the tracker accounts,
/// presets, workspaces, projects, blocks, entries and issue links as models of
/// version 6, and the review changes, worklog pushes and time off, which are the
/// same models there as now, all with the same identifiers, fields and links.
/// Time off is in a store of version 7 or 8 only.
func insertVersion6Copy(of source: ModelContext, into context: ModelContext) throws {
    var copy = Version6Copy(source: source, context: context)
    try copy.copyAccountsAndPresets()
    try copy.copyWorkspacesAndProjects()
    try copy.copyBlocksAndEntries()
    try copy.copyUnchangedModels()
}

/// A copy of `source` into `context` as models of version 6, with the copies
/// made so far, by their original's identifier.
private struct Version6Copy {
    let source: ModelContext
    let context: ModelContext
    var accounts: [UUID: SchemaV6.TrackerAccount] = [:]
    var presets: [UUID: SchemaV6.FocusPreset] = [:]
    var workspaces: [UUID: SchemaV6.Workspace] = [:]
    var projects: [UUID: SchemaV6.Project] = [:]
    var blocks: [UUID: SchemaV6.TimeBlock] = [:]

    mutating func copyAccountsAndPresets() throws {
        for old in try source.fetch(FetchDescriptor<TrackerAccount>()) {
            let copy = SchemaV6.TrackerAccount(
                kind: old.kind, baseAddress: old.baseAddress, displayName: old.displayName,
            )
            copy.id = old.id
            copy.kindRaw = old.kindRaw
            copy.keychainItemID = old.keychainItemID
            context.insert(copy)
            accounts[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<FocusPreset>()) {
            let copy = SchemaV6.FocusPreset(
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
            let copy = SchemaV6.Workspace(name: old.name, color: old.color, sortOrder: old.sortOrder)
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
            let copy = SchemaV6.Project(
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
            let copy = SchemaV6.TimeBlock(
                workspace: nil, plannedStart: old.plannedStart, plannedMinutes: old.plannedMinutes, state: old.state,
            )
            copy.id = old.id
            copy.stateRaw = old.stateRaw
            copy.focusMinutes = old.focusMinutes
            copy.breakMinutes = old.breakMinutes
            copy.longBreakMinutes = old.longBreakMinutes
            copy.roundsBeforeLongBreak = old.roundsBeforeLongBreak
            copy.resumesAfterBreak = old.resumesAfterBreak
            context.insert(copy)
            copy.workspace = old.workspace.flatMap { workspaces[$0.id] }
            copy.project = old.project.flatMap { projects[$0.id] }
            copy.focusPreset = old.focusPreset.flatMap { presets[$0.id] }
            copy.issueLink = linkCopy(of: old.issueLink)
            blocks[old.id] = copy
        }
        for old in try source.fetch(FetchDescriptor<TimeEntry>()) {
            let copy = SchemaV6.TimeEntry(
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

    func copyUnchangedModels() throws {
        try insertUnchangedCopies(of: source, into: context)
    }

    /// A copy of `old` in `context`, or `nil` for none.
    func linkCopy(of old: IssueLink?) -> SchemaV6.IssueLink? {
        guard let old else { return nil }
        let copy = SchemaV6.IssueLink(old.issue, from: old.trackerAccount.flatMap { accounts[$0.id] })
        copy.id = old.id
        copy.trackerKindRaw = old.trackerKindRaw
        copy.webAddress = old.webAddress
        context.insert(copy)
        return copy
    }
}

/// Copies every review change, worklog push and day off of `source` into
/// `context`, a context of version 6 to 16. A review change and a day off are
/// the same models there as now, and a push says nothing of whose time it holds.
func insertUnchangedCopies(of source: ModelContext, into context: ModelContext) throws {
    for old in try source.fetch(FetchDescriptor<ReviewChange>()) {
        let copy = ReviewChange(day: old.day, projectID: old.projectID, issueKey: old.issueKey)
        copy.id = old.id
        copy.minutes = old.minutes
        copy.comment = old.comment
        copy.isLeftOut = old.isLeftOut
        context.insert(copy)
    }
    for old in try source.fetch(FetchDescriptor<WorklogPush>()) {
        let copy = SchemaV5.WorklogPush(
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
}
