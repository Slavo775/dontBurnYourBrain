import Foundation
import SwiftData

// Version 16 plus whose time a sent worklog holds, for a tracker that keeps
// agents' time apart from the owner's, and the account that accepted agent
// time is for. ``WorklogPush`` is copied from version 5 and
// ``AcceptedProposal`` from version 8, as a new field needs, unchanged but
// that field. The other models of version 16 are listed as they are, so a
// version 16 store opens with its data intact. Version 1's sync rules hold,
// and every name is permanent once sync is live.

/// The seventeenth version of the data model, the current one.
public enum SchemaV17: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(17, 0, 0)

    /// Every model of this version: those of version 16, with
    /// ``WorklogPush/isAgents`` and ``AcceptedProposal/trackerAccountID``.
    public static var models: [any PersistentModel.Type] {
        [
            SchemaV16.Workspace.self, SchemaV16.Project.self, SchemaV16.TimeBlock.self, SchemaV16.TimeEntry.self,
            SchemaV16.FocusPreset.self, SchemaV16.TrackerAccount.self, SchemaV16.IssueLink.self, ReviewChange.self,
            WorklogPush.self, TimeOff.self, AcceptedProposal.self, SchemaV16.OwnTask.self,
        ]
    }

    /// What one row of the time review sent to its tracker as a worklog, or
    /// tried to: one project's time on one issue on one day, or, for a
    /// tracker that keeps agents' time apart, the owner's part of it or the
    /// agents'.
    ///
    /// The project and the tracker account are named by their identifiers,
    /// not by relationships. Its comment is the user's own text, never
    /// written to a log. Change it through ``WorklogSender``.
    @Model
    public final class WorklogPush {
        /// The push's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day reviewed.
        public internal(set) var day = SchemaV1.unsetDate
        /// The identifier of the project the row is for, see ``SchemaV3/Project/id``.
        public internal(set) var projectID = UUID()
        /// The key of the row's issue.
        public internal(set) var issueKey = ""
        /// Whether it holds the agents' part of the row, which the tracker
        /// keeps apart from the owner's, see ``TrackerCapability/keepAgentTime``.
        public internal(set) var isAgents = false
        /// The identifier of the tracker account the worklog went to, see
        /// ``SchemaV3/TrackerAccount/id``. Changes and removals go there.
        public internal(set) var trackerAccountID = UUID()
        /// The tracker's id of the worklog, or `nil` while the tracker holds none the app knows of.
        public internal(set) var worklogID: String?
        /// The tracked seconds of the row when it was last sent.
        public internal(set) var trackedSeconds = 0
        /// The seconds the worklog holds, as far as the app knows, or that an
        /// add whose outcome is unknown sent.
        public internal(set) var sentSeconds = 0
        /// The comment the worklog holds, as far as the app knows, or that an
        /// add whose outcome is unknown sent.
        public internal(set) var sentComment = ""
        /// The start the worklog was sent with.
        public internal(set) var sentStart = SchemaV1.unsetDate
        /// Whether an add went out, or is going out, and no answer the app
        /// could read came, so the tracker may hold a worklog the app does not
        /// know the id of.
        public internal(set) var isOutcomeUnknown = false
        /// The stored form of ``failure``.
        public internal(set) var failureRaw: String?
        /// When the worklog was last added or changed, or `nil` before that.
        public internal(set) var sentAt: Date?

        /// Why the last try failed, or `nil` when it did not. An unknown
        /// stored value reads as an answer the app could not read.
        public var failure: WorklogFailure? {
            get { failureRaw.map { WorklogFailure(rawValue: $0) ?? .unexpectedResponse } }
            set { failureRaw = newValue?.rawValue }
        }

        /// Nothing sent yet for the row of `projectID`'s time on `issueKey` on
        /// `day`, or for the agents' part of it, to the account `trackerAccountID`.
        init(day: Date, projectID: UUID, issueKey: String, trackerAccountID: UUID, isAgents: Bool = false) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
            self.trackerAccountID = trackerAccountID
            self.isAgents = isAgents
        }
    }

    /// The time he accepted from a proposal for one row of the time review:
    /// one project's agent time on one issue on one day, with his own time
    /// added. The row shows it as proposed, beside the tracked time, and
    /// sends it with it.
    ///
    /// The project and the tracker account are named by their identifiers,
    /// not by relationships. Only the hours and the start are kept, never the
    /// issue's title or what the agent did. Make it through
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
        /// The identifier of the tracker account whose issue it is on, where a
        /// key names an issue only together with its account, see
        /// ``TrackerKind/hasKeysPerAccount``. `nil` for every other issue, for
        /// an own task, and for time accepted before version 17.
        public internal(set) var trackerAccountID: UUID?

        /// Nothing accepted yet for the row of `projectID`'s time on `issueKey` on `day`.
        init(day: Date, projectID: UUID, issueKey: String) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
        }
    }
}

/// What one row of the time review sent to its tracker. See ``SchemaV17/WorklogPush``.
public typealias WorklogPush = SchemaV17.WorklogPush

/// The time he accepted from a proposal for one row of the time review. See
/// ``SchemaV17/AcceptedProposal``.
public typealias AcceptedProposal = SchemaV17.AcceptedProposal
