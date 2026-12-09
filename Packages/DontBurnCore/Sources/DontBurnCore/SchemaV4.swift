import Foundation
import SwiftData

// Version 3 plus what he changed in the time review. The models of version 3
// are listed here as they are, unchanged, so a version 3 store opens with its
// data intact. The sync rules of version 1 hold here too, and every name here
// is permanent once sync goes live.

/// The fourth version of the data model.
public enum SchemaV4: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(4, 0, 0)

    /// Every model of this version: those of version 3 and ``ReviewChange``.
    public static var models: [any PersistentModel.Type] {
        SchemaV3.models + [ReviewChange.self]
    }

    /// What he changed in one row of the time review: one project's time on
    /// one issue, or on none, on one day.
    ///
    /// The project is named by its identifier, not by a relationship, so no
    /// model of version 3 changes. A change whose project is gone names
    /// nothing any longer and is never shown. Change it through
    /// ``TimeReview/Row``.
    @Model
    public final class ReviewChange {
        /// The change's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day reviewed.
        public internal(set) var day = SchemaV1.unsetDate
        /// The identifier of the project the row is for, see ``SchemaV3/Project/id``.
        public internal(set) var projectID = UUID()
        /// The key of the row's issue, or `nil` for the project's time without one.
        public internal(set) var issueKey: String?
        /// His own number of minutes for the tracker, or `nil` while he has
        /// not changed the rounded one. Stored time is never rounded.
        public internal(set) var minutes: Int?
        /// His comment for the tracker.
        public internal(set) var comment = ""
        /// Whether he left the row out of what goes to the tracker.
        public internal(set) var isLeftOut = false

        /// No change yet to the row of `projectID`'s time on `issueKey` on `day`.
        init(day: Date, projectID: UUID, issueKey: String?) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
        }
    }
}

/// What he changed in one row of the time review. See ``SchemaV4/ReviewChange``.
public typealias ReviewChange = SchemaV4.ReviewChange
