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

    // ponytail: marks are never pruned, so one whose meeting was deleted stays
    // stored and matches nothing. Prune marks no event matched for a while if they pile up.

    /// One "Not going" mark: a meeting's occurrence, or with ``isSeries``
    /// every occurrence of a repeating meeting, which the app treats as free
    /// time. Read the marks through ``MeetingSkips``.
    ///
    /// It keeps a key only, never a title, an attendee or a time, and nothing
    /// is written to the calendar.
    @Model
    public final class SkippedMeeting {
        /// The mark's own identifier.
        public var id = UUID()
        /// The ``CalendarEvent/key`` of the occurrence, or with ``isSeries``
        /// the ``CalendarEvent/seriesKey`` of the repeating meeting.
        public var key = ""
        /// Whether it marks every occurrence of a repeating meeting.
        public var isSeries = false

        /// The mark of the occurrence whose key is `key`, or with `isSeries`
        /// of every occurrence of the meeting whose series key is `key`.
        public init(key: String, isSeries: Bool) {
            self.key = key
            self.isSeries = isSeries
        }
    }
}

/// One "Not going" mark on this Mac. See ``LocalSchemaV3/SkippedMeeting``.
public typealias SkippedMeeting = LocalSchemaV3.SkippedMeeting
