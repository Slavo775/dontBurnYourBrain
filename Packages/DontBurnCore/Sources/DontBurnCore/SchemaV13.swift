import Foundation
import SwiftData

// Version 12 without ``SchemaV11/PlannedBreak``: the step from version 12
// folds each planned break into a ``SchemaV12/TimeBlock`` of kind break, see
// ``SchemaV12/foldBreaks(in:)``, so the plan is one model and no planned
// break ever reaches iCloud. The models of version 12 are listed as they
// are. Version 1's sync rules hold, and every name is permanent once sync
// is live.

/// The thirteenth version of the data model.
public enum SchemaV13: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(13, 0, 0)

    /// Every model of this version: those of version 12 but ``SchemaV11/PlannedBreak``.
    public static var models: [any PersistentModel.Type] {
        [
            SchemaV12.Workspace.self, SchemaV12.Project.self, SchemaV12.TimeBlock.self, SchemaV12.TimeEntry.self,
            SchemaV12.FocusPreset.self, SchemaV12.TrackerAccount.self, SchemaV12.IssueLink.self, ReviewChange.self,
            WorklogPush.self, TimeOff.self, AcceptedProposal.self,
        ]
    }
}

// The names the rest of the package and the app use for the models of
// version 13, the current one, which version 12 defines.

/// A separate area of work. See ``SchemaV12/Workspace``.
public typealias Workspace = SchemaV12.Workspace
/// A piece of work inside a workspace. See ``SchemaV12/Project``.
public typealias Project = SchemaV12.Project
/// One item on the day plan, a workspace's block or a break. See ``SchemaV12/TimeBlock``.
public typealias TimeBlock = SchemaV12.TimeBlock
/// One real interval of tracked time. See ``SchemaV12/TimeEntry``.
public typealias TimeEntry = SchemaV12.TimeEntry
/// A rhythm of focus intervals and breaks. See ``SchemaV12/FocusPreset``.
public typealias FocusPreset = SchemaV12.FocusPreset
/// One account in an issue tracker. See ``SchemaV12/TrackerAccount``.
public typealias TrackerAccount = SchemaV12.TrackerAccount
/// A block's or an entry's link to one issue. See ``SchemaV12/IssueLink``.
public typealias IssueLink = SchemaV12.IssueLink
