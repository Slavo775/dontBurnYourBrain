import Foundation
import SwiftData

// Version 6 plus time off. The models of version 6 are listed here as they
// are, unchanged, so a version 6 store opens with its data intact. The sync
// rules of version 1 hold here too, and every name here is permanent once
// sync goes live. No title of a calendar entry, and no calendar identifier.

/// The seventh version of the data model.
public enum SchemaV7: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(7, 0, 0)

    /// Every model of this version: those of version 6 and ``TimeOff``.
    public static var models: [any PersistentModel.Type] {
        SchemaV6.models + [TimeOff.self]
    }

    /// Time a workspace, or every workspace, is off: a day off taken by
    /// hand, or the mark that he worked anyway during an Out of office entry
    /// of a calendar.
    ///
    /// An Out of office entry itself is never stored: it is read from the
    /// calendar each time, as meetings are, so one removed there takes its
    /// mark with it. Only "worked anyway" is kept for one, for the one day
    /// he worked, with the entry's hours on that day, and that record stays
    /// when the entry is removed. Only those times, its workspace and its
    /// key are kept, never its title or its calendar. The workspace is
    /// named by its identifier, not by a relationship, so no model of
    /// version 6 changes, and a sync can never drop the link and leave one
    /// workspace's day off reading as every workspace's. Time off is never
    /// an entry and never time worked. Change it through ``TimeOffPlanner``.
    @Model
    public final class TimeOff {
        /// The record's own identifier, kept across devices.
        public var id = UUID()
        /// When the time off starts, as an absolute instant.
        public internal(set) var start = SchemaV1.unsetDate
        /// When the time off ends, as an absolute instant.
        public internal(set) var end = SchemaV1.unsetDate
        /// The identifier of the workspace that is off, see
        /// ``SchemaV6/Workspace/id``, or `nil` when every workspace is,
        /// which only a day off taken by hand can be.
        public internal(set) var workspaceID: UUID?
        /// The stored form of ``source``.
        public internal(set) var sourceRaw = TimeOffSource.manual.rawValue
        /// Whether he worked anyway. The time stays off.
        public internal(set) var isWorkedAnyway = false
        /// The ``CalendarEvent/key`` of the Out of office entry the record
        /// marks, or `nil` for a day off taken by hand.
        public internal(set) var calendarEventKey: String?

        /// Where the time off came from, or by hand when the stored value is unknown.
        public var source: TimeOffSource {
            TimeOffSource(rawValue: sourceRaw) ?? .manual
        }

        /// Time off from `start` to `end` in the workspace `workspaceID`, or
        /// every workspace, from `source`.
        init(
            workspaceID: UUID?, start: Date, end: Date, source: TimeOffSource, calendarEventKey: String? = nil,
        ) {
            self.workspaceID = workspaceID
            self.start = start
            self.end = end
            sourceRaw = source.rawValue
            self.calendarEventKey = calendarEventKey
        }
    }
}

/// Time a workspace, or every workspace, is off. See ``SchemaV7/TimeOff``.
public typealias TimeOff = SchemaV7.TimeOff

/// Where time off came from. The raw value is stored.
public enum TimeOffSource: String, CaseIterable, Sendable {
    /// An Out of office entry of a calendar.
    case calendar
    /// Taken by hand.
    case manual
}
