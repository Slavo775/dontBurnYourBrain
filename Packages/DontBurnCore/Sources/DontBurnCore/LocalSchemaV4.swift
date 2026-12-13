import Foundation
import SwiftData

// Version 3 plus where each calendar's meetings are logged: its mode, its one
// issue, and the issue of each month. Like every choice for a calendar it
// lives on this Mac only and never syncs. An entry keeps the issue it got when
// it was added, so a later change here rewrites nothing. The models of
// version 3 are listed as they are, but ``CalendarChoice``, which is copied
// with three new fields. Model and property names are permanent once a user
// has the store.

/// The fourth version of the local data model, kept on this Mac and never synced.
public enum LocalSchemaV4: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(4, 0, 0)

    /// Every model of this version: those of version 3, with the meetings
    /// issue on ``CalendarChoice``, and ``MeetingsMonth``.
    public static var models: [any PersistentModel.Type] {
        LocalSchemaV1.models + [CalendarChoice.self, SkippedMeeting.self, MeetingsMonth.self]
    }

    /// The user's choice for one calendar on this Mac: whether its meetings
    /// count, the workspace they belong to, and where they are logged.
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
        /// The stored form of ``meetingsMode``. Ask each time by default, so
        /// every choice of version 3 asks.
        public var meetingsModeRaw = MeetingsIssueMode.askEachTime.rawValue
        /// The ``SchemaV14/Project/id`` of the project of the calendar's one
        /// issue, or `nil` for none.
        public var meetingsProjectID: UUID?
        /// The key of the calendar's one issue, such as `ACM-100`, or `nil` for none.
        public var meetingsIssueKey: String?

        /// How the calendar names its meetings' issue, or Ask each time when
        /// the stored value is unknown.
        public var meetingsMode: MeetingsIssueMode {
            get { MeetingsIssueMode(rawValue: meetingsModeRaw) ?? .askEachTime }
            set { meetingsModeRaw = newValue.rawValue }
        }

        /// The choice for the calendar `calendarID`: counted or not, in the
        /// workspace `workspaceID` or in none, its meetings asked each time.
        public init(calendarID: String, isCounted: Bool, workspaceID: UUID?) {
            self.calendarID = calendarID
            self.isCounted = isCounted
            self.workspaceID = workspaceID
        }
    }

    /// The issue one calendar's meetings of one month are logged to, while
    /// the calendar's mode is An issue per month. Read it through ``CalendarChoices``.
    @Model
    public final class MeetingsMonth {
        /// The row's own identifier.
        public var id = UUID()
        /// The ``EventCalendar/id`` of the calendar.
        public var calendarID = ""
        /// The month's year, such as 2026.
        public var year = 0
        /// The month, 1 for January to 12 for December.
        public var month = 0
        /// The ``SchemaV14/Project/id`` of the issue's project, or `nil` for none.
        public var projectID: UUID?
        /// The issue's key, such as `ACM-120`.
        public var issueKey = ""

        /// The issue `issue` for the meetings of `month` of the calendar `calendarID`.
        public init(calendarID: String, month: YearMonth, issue: MeetingsIssue) {
            self.calendarID = calendarID
            year = month.year
            self.month = month.month
            projectID = issue.projectID
            issueKey = issue.key
        }
    }
}

/// The user's choice for one calendar on this Mac. See ``LocalSchemaV4/CalendarChoice``.
public typealias CalendarChoice = LocalSchemaV4.CalendarChoice

/// The issue of one month of a calendar's meetings. See ``LocalSchemaV4/MeetingsMonth``.
public typealias MeetingsMonth = LocalSchemaV4.MeetingsMonth
