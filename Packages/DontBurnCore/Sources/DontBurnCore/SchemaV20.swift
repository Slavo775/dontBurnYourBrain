import Foundation
import SwiftData

// Version 19 plus two models for a project's time that is also written to a
// second tracker: where it goes, and what was written there. The models of
// version 19 are listed as they are, so a version 19 store opens with its
// data intact. The sync rules hold, and every name is permanent once
// sync is live.

/// The twentieth version of the data model, the current one.
public enum SchemaV20: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(20, 0, 0)

    /// Every model of this version: those of version 19, with ``TimeCopyPlace`` and ``TimeCopy``.
    public static var models: [any PersistentModel.Type] {
        SchemaV19.models + [TimeCopyPlace.self, TimeCopy.self]
    }

    /// Where a project's time is also written, beside its own tracker: a
    /// scope of a tracker that keeps time on any work, see
    /// ``TrackerCapability/keepAnyTime``. A project with none has no such place.
    ///
    /// The project and the tracker account are named by their identifiers,
    /// not by relationships. Change it through ``TimeCopyRoster``.
    @Model
    public final class TimeCopyPlace {
        /// The place's own identifier, kept across devices.
        public var id = UUID()
        /// The identifier of the project, see ``SchemaV16/Project/id``.
        public internal(set) var projectID = UUID()
        /// The identifier of the tracker account, see ``SchemaV16/TrackerAccount/id``.
        public internal(set) var trackerAccountID = UUID()
        /// The scope there that takes the time, by its identifier.
        public internal(set) var scope = ""
        /// Whether the scope was private when he chose it, so only he sees the titles in it.
        public internal(set) var isPrivate = false
        /// Midnight at the start of the first day whose time goes there: the
        /// day the owner switched it on.
        public internal(set) var since = ModelDefaults.unsetDate
        /// Midnight at the start of the first day whose time may not be there
        /// as it is here: the day on which all of it was looked at last, or an
        /// earlier one after a try that ended early.
        public internal(set) var waitsSince = ModelDefaults.unsetDate

        /// The time of `projectID` from the day `since` on goes to `scope`,
        /// private or not, of the account `trackerAccountID`. All of it waits at first.
        init(projectID: UUID, trackerAccountID: UUID, scope: String, isPrivate: Bool = false, since: Date) {
            self.projectID = projectID
            self.trackerAccountID = trackerAccountID
            self.scope = scope
            self.isPrivate = isPrivate
            self.since = since
            waitsSince = since
        }
    }

    /// What was written to a ``TimeCopyPlace``, or tried to: one project's
    /// time on one thing on one day, the owner's or the agents'. It is kept
    /// apart from what was sent to the project's own tracker, see
    /// ``WorklogPush``, and neither changes the other.
    ///
    /// Its comment is the user's own text, never written to a log. Change it
    /// through ``WorklogSender``.
    @Model
    public final class TimeCopy {
        /// The copy's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day.
        public internal(set) var day = ModelDefaults.unsetDate
        /// The identifier of the project the time is for, see ``SchemaV16/Project/id``.
        public internal(set) var projectID = UUID()
        /// What the time was for, see ``TimeTopic/key``.
        public internal(set) var topicKey = ""
        /// Whether it is agents' time, which the tracker keeps apart from the owner's.
        public internal(set) var isAgents = false
        /// The identifier of the tracker account it went to.
        public internal(set) var trackerAccountID = UUID()
        /// The scope it went into.
        public internal(set) var scope = ""
        /// The key of the issue there that holds it, or empty before that is known.
        public internal(set) var issueKey = ""
        /// The tracker's id of the worklog, or `nil` while the tracker holds none the app knows of.
        public internal(set) var worklogID: String?
        /// The seconds the worklog holds, as far as the app knows, or that an
        /// add whose outcome is unknown sent.
        public internal(set) var sentSeconds = 0
        /// The comment the worklog holds, as far as the app knows, or that an
        /// add whose outcome is unknown sent.
        public internal(set) var sentComment = ""
        /// The seconds of a change that went out and whose answer did not come
        /// yet, or was lost, so the worklog may hold these instead of
        /// ``sentSeconds``. 0 for a removal, and `nil` for no such change.
        public internal(set) var triedSeconds: Int?
        /// The comment that went with ``triedSeconds``.
        public internal(set) var triedComment: String?
        /// The comment that was sent, when the tracker kept another one, such
        /// as without a key in it, so the same is not sent over and over.
        public internal(set) var askedComment: String?
        /// The start the worklog was sent with.
        public internal(set) var sentStart = ModelDefaults.unsetDate
        /// The title an add went out with, until its answer came, see
        /// ``TimeTopic/title``. By now it may have another one here.
        public internal(set) var sentTitle = ""
        /// The ticket an add went out with, until its answer came, see ``TimeTopic/link``.
        public internal(set) var sentLink: String?
        /// Whether an add went out and no answer the app could read came.
        public internal(set) var isOutcomeUnknown = false
        /// The stored form of ``failure``.
        public internal(set) var failureRaw: String?

        /// Why the last try failed, or `nil` when it did not. An unknown
        /// stored value reads as an answer the app could not read.
        public var failure: WorklogFailure? {
            get { failureRaw.map { WorklogFailure(rawValue: $0) ?? .unexpectedResponse } }
            set { failureRaw = newValue?.rawValue }
        }

        /// Whether he changed or removed it there by hand, so it stays as it is there.
        public var isChangedThere: Bool {
            failure == .changedThere || failure == .unknownIssue
        }

        /// Nothing written yet of the time on `topicKey` on `day`, the owner's or the agents', to `place`.
        init(day: Date, topicKey: String, isAgents: Bool, place: TimeCopyPlace) {
            self.day = day
            projectID = place.projectID
            self.topicKey = topicKey
            self.isAgents = isAgents
            trackerAccountID = place.trackerAccountID
            scope = place.scope
        }
    }
}

/// Where a project's time is also written. See ``SchemaV20/TimeCopyPlace``.
public typealias TimeCopyPlace = SchemaV20.TimeCopyPlace
/// What was written there. See ``SchemaV20/TimeCopy``.
public typealias TimeCopy = SchemaV20.TimeCopy
