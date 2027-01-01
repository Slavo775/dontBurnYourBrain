import Foundation
import SwiftData

// What belongs to this Mac only, such as folder paths and calendar
// identifiers, lives in a store of its own that never syncs. Nothing links it
// to the synced store but identifiers, since SwiftData has no relationship
// across two stores. Model and property names are permanent once a user has
// the store.
//
// The oldest version the app still opens, as 0.5.0 wrote it. The one before
// it, of folders alone, is gone since card #261.

/// The second version of the local data model, kept on this Mac and never
/// synced, the oldest one kept.
public enum LocalSchemaV2: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(2, 0, 0)

    /// Every model of this version.
    public static var models: [any PersistentModel.Type] {
        [ProjectFolder.self, CalendarChoice.self]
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
        /// The ``SchemaV16/Workspace/id`` of the workspace the calendar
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
