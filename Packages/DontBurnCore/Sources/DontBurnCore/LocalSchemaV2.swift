import Foundation
import SwiftData

// Version 1 plus the user's choice for each calendar. Calendar identifiers
// belong to one Mac, so the choices live here and never sync. The folders of
// version 1 are listed as they are, unchanged, so a version 1 store opens
// with its folders intact. Model and property names are permanent once a
// user has the store.

/// The second version of the local data model, kept on this Mac and never synced.
public enum LocalSchemaV2: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(2, 0, 0)

    /// Every model of this version: those of version 1 and ``CalendarChoice``.
    public static var models: [any PersistentModel.Type] {
        LocalSchemaV1.models + [CalendarChoice.self]
    }

    /// The user's choice for one calendar on this Mac: whether its meetings
    /// count, and the workspace they belong to.
    ///
    /// It keeps the calendar's identifier only, never its title or an event.
    /// A calendar with no choice does not count. Read the choices through
    /// ``CalendarChoices``.
    @Model
    public final class CalendarChoice {
        /// The choice's own identifier.
        public var id = UUID()
        /// The ``EventCalendar/id`` of the calendar.
        public var calendarID = ""
        /// Whether the calendar's meetings count.
        public var isCounted = false
        /// The ``SchemaV3/Workspace/id`` of the workspace the calendar
        /// belongs to, or `nil` for none.
        public var workspaceID: UUID?

        /// The choice for the calendar `calendarID`: counted or not, in the
        /// workspace `workspaceID` or in none.
        public init(calendarID: String, isCounted: Bool, workspaceID: UUID?) {
            self.calendarID = calendarID
            self.isCounted = isCounted
            self.workspaceID = workspaceID
        }
    }
}

/// The user's choice for one calendar on this Mac. See ``LocalSchemaV2/CalendarChoice``.
public typealias CalendarChoice = LocalSchemaV2.CalendarChoice
