import Foundation
import SwiftData

// Version 2 plus the meetings he marked "Not going". The mark lives only on
// this Mac and never syncs: it answers nobody, and another Mac keeps its own.
// The models of version 2 are listed as they are, unchanged. Model and
// property names are permanent once a user has the store.

/// The third version of the local data model, kept on this Mac and never synced.
public enum LocalSchemaV3: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(3, 0, 0)

    /// Every model of this version: those of version 2 and ``SkippedMeeting``.
    public static var models: [any PersistentModel.Type] {
        LocalSchemaV2.models + [SkippedMeeting.self]
    }
}
