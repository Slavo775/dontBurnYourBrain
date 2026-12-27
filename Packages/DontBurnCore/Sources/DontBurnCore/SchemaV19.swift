import Foundation
import SwiftData

// Version 18 plus the issue that an own task became when it moved into a
// tracker, and what the tracker holds of a row's time in worklogs this app did
// not send, as after a file with the hours was brought in there.
// ``WorklogPush`` is copied from version 18, as a new field needs, unchanged
// but that field. The other models of version 18 are listed as they are, so a
// version 18 store opens with its data intact. Version 1's sync rules hold,
// and every name is permanent once sync is live.

/// The nineteenth version of the data model, the current one.
public enum SchemaV19: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(19, 0, 0)

    /// Every model of this version: those of version 18, with
    /// ``WorklogPush/elsewhereSeconds``, and ``MovedOwnTask``.
    public static var models: [any PersistentModel.Type] {
        [
            SchemaV16.Workspace.self, SchemaV16.Project.self, SchemaV16.TimeBlock.self, SchemaV16.TimeEntry.self,
            SchemaV16.FocusPreset.self, SchemaV16.TrackerAccount.self, SchemaV16.IssueLink.self, ReviewChange.self,
            WorklogPush.self, TimeOff.self, AcceptedProposal.self, SchemaV16.OwnTask.self, MovedOwnTask.self,
        ]
    }

    /// The issue of a tracker that an own task became when it moved there.
    /// Two own tasks can have become one, see ``OwnTaskMove``.
    ///
    /// The task and the tracker account are named by their identifiers, not
    /// by relationships, so no other model changes. Moved again, the task is
    /// that issue, and when that is gone there, its time here goes to the one
    /// it becomes then.
    @Model
    public final class MovedOwnTask {
        /// The record's own identifier, kept across devices.
        public var id = UUID()
        /// The identifier of the own task.
        public internal(set) var taskID = UUID()
        /// The identifier of the tracker account.
        public internal(set) var trackerAccountID = UUID()
        /// The issue's key there.
        public internal(set) var issueKey = ""

        /// The own task `taskID` as the issue `issueKey` of the account `trackerAccountID`.
        init(taskID: UUID, trackerAccountID: UUID, issueKey: String) {
            self.taskID = taskID
            self.trackerAccountID = trackerAccountID
            self.issueKey = issueKey
        }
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
        /// Whether ``sentComment`` is what the row offered from its entries'
        /// notes, sent while the owner had written none of his own, as the
        /// app does by itself. It then follows the notes.
        public internal(set) var isCommentOffered = false
        /// The seconds of the row, or of the part of it, that the tracker
        /// holds in worklogs this app did not send, such as from a file with
        /// the hours, as found when the time was linked to the issue. The
        /// worklog holds only what goes beyond them.
        public internal(set) var elsewhereSeconds = 0
        /// The seconds of a change that went out and whose answer did not come
        /// yet, or was lost, so the worklog may hold these instead of
        /// ``sentSeconds``. 0 for a removal, and `nil` for no such change.
        public internal(set) var triedSeconds: Int?
        /// The comment that went with ``triedSeconds``.
        public internal(set) var triedComment: String?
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
}

/// What one row of the time review sent to its tracker. See ``SchemaV19/WorklogPush``.
public typealias WorklogPush = SchemaV19.WorklogPush

/// The issue of a tracker that an own task became. See ``SchemaV19/MovedOwnTask``.
public typealias MovedOwnTask = SchemaV19.MovedOwnTask
