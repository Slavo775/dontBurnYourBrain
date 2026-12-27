import Foundation
import SwiftData

// Version 12 without ``SchemaV11/PlannedBreak``: the step from version 12
// folds each planned break into a ``SchemaV12/TimeBlock`` of kind break, see
// ``SchemaV12/foldBreaks(in:)``, so the plan is one model and no planned
// break ever reaches iCloud. The models of version 12 are listed as they
// are. Version 1's sync rules hold, and every name is permanent once sync
// is live.

/// The thirteenth version of the data model, a step on the way to version 14.
public enum SchemaV13: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(13, 0, 0)

    /// Every model of this version: those of version 12 but ``SchemaV11/PlannedBreak``.
    public static var models: [any PersistentModel.Type] {
        [
            SchemaV12.Workspace.self, SchemaV12.Project.self, SchemaV12.TimeBlock.self, SchemaV12.TimeEntry.self,
            SchemaV12.FocusPreset.self, SchemaV12.TrackerAccount.self, SchemaV12.IssueLink.self, ReviewChange.self,
            SchemaV5.WorklogPush.self, TimeOff.self, SchemaV8.AcceptedProposal.self,
        ]
    }
}
