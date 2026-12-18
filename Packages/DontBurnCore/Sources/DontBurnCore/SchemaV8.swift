import Foundation
import SwiftData

// Version 7 plus the agent time he accepted for the time review. The models
// of version 7 are listed here as they are, unchanged, so a version 7 store
// opens with its data intact. The sync rules of version 1 hold here too, and
// every name here is permanent once sync goes live. No issue title, and
// nothing of what the agent did.

/// The eighth version of the data model.
public enum SchemaV8: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(8, 0, 0)

    /// Every model of this version: those of version 7 and ``AcceptedProposal``.
    public static var models: [any PersistentModel.Type] {
        SchemaV7.models + [AcceptedProposal.self]
    }

    /// The time he accepted from a proposal for one row of the time review:
    /// one project's agent time on one issue on one day, with his own time
    /// added. The row shows it as proposed, beside the tracked time, and
    /// sends it with it.
    ///
    /// The project is named by its identifier, not by a relationship, so no
    /// model of version 7 changes. Only the hours and the start are kept,
    /// never the issue's title or what the agent did. Make it through
    /// ``ProposedTime/Proposal/accept(in:)``.
    @Model
    public final class AcceptedProposal {
        /// The record's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day.
        public internal(set) var day = SchemaV1.unsetDate
        /// The identifier of the project the row is for, see ``SchemaV3/Project/id``.
        public internal(set) var projectID = UUID()
        /// The key of the row's issue, or, since card #214, the identifier
        /// of an own task, which the time review leaves out.
        public internal(set) var issueKey = ""
        /// The minutes accepted, already rounded by the workspace's step.
        public internal(set) var minutes = 0
        /// When the agent began working on the issue that day, where a
        /// worklog of a row with no tracked time starts.
        public internal(set) var start = SchemaV1.unsetDate

        /// Nothing accepted yet for the row of `projectID`'s time on `issueKey` on `day`.
        init(day: Date, projectID: UUID, issueKey: String) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
        }
    }
}

/// The time he accepted from a proposal for one row of the time review. See
/// ``SchemaV8/AcceptedProposal``.
public typealias AcceptedProposal = SchemaV8.AcceptedProposal
