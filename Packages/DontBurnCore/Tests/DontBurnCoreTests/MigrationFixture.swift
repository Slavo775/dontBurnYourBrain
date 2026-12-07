@testable import DontBurnCore
import Foundation
import SwiftData

// A store of version 3 or 4 takes only the models of version 3, so the tests of
// migrations from there build the sample set in the current models, in memory,
// and write a copy of it in the models of version 3.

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
