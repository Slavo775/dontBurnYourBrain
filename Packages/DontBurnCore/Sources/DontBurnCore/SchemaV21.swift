import Foundation
import SwiftData

// Version 20 plus when a project's time stopped being copied because the
// tracker it goes to became the project's own. ``TimeCopyPlace`` is copied
// from version 20, as a new field needs, unchanged but that field. The other
// models of version 20 are listed as they are, so a version 20 store opens
// with its data intact. The sync rules hold, and every name is permanent once
// sync is live.

/// The twenty-first version of the data model, the current one.
public enum SchemaV21: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(21, 0, 0)

    /// Every model of this version: those of version 20, with ``TimeCopyPlace/becameOwnAt``.
    public static var models: [any PersistentModel.Type] {
        SchemaV19.models + [TimeCopyPlace.self, SchemaV20.TimeCopy.self]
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
        /// The instant the account became the project's own tracker, from
        /// which on nothing more is copied. `nil` while the project has
        /// another tracker or none, and when it changed before version 21.
        public internal(set) var becameOwnAt: Date?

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
}

/// Where a project's time is also written. See ``SchemaV21/TimeCopyPlace``.
public typealias TimeCopyPlace = SchemaV21.TimeCopyPlace
