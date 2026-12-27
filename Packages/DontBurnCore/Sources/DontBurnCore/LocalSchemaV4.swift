import Foundation
import SwiftData

// Version 3 plus where each calendar's meetings are logged: its mode, its one
// issue, and the issue of each month. Like every choice for a calendar it
// lives on this Mac only and never syncs. An entry keeps the issue it got when
// it was added, so a later change here rewrites nothing. The models of
// version 3 are listed as they are, but ``CalendarChoice``, which is copied
// with three new fields. ``ProjectFolder`` and ``SkippedMeeting`` never
// changed, so the older versions list them from here. Model and property names
// are permanent once a user has the store.

/// The fourth version of the local data model, kept on this Mac and never synced.
public enum LocalSchemaV4: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(4, 0, 0)

    /// Every model of this version: those of version 3, with the meetings
    /// issue on ``CalendarChoice``, and ``MeetingsMonth``.
    public static var models: [any PersistentModel.Type] {
        [ProjectFolder.self, CalendarChoice.self, SkippedMeeting.self, MeetingsMonth.self]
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
        /// The ``SchemaV16/Workspace/id`` of the workspace the calendar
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

    /// A folder on this Mac that belongs to one project.
    @Model
    public final class ProjectFolder {
        /// The folder's own identifier.
        public var id = UUID()
        /// The ``SchemaV16/Project/id`` of the project the folder belongs to.
        public var projectID = UUID()
        /// The folder's absolute path, with symlinks resolved when it was added.
        public var path = ""

        /// The folder at `path`, given to the project with `projectID`.
        public init(projectID: UUID, path: String) {
            self.projectID = projectID
            self.path = path
        }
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

/// The user's choice for one calendar on this Mac. See ``LocalSchemaV4/CalendarChoice``.
public typealias CalendarChoice = LocalSchemaV4.CalendarChoice

/// The issue of one month of a calendar's meetings. See ``LocalSchemaV4/MeetingsMonth``.
public typealias MeetingsMonth = LocalSchemaV4.MeetingsMonth
/// A folder on this Mac that belongs to one project. See ``LocalSchemaV4/ProjectFolder``.
public typealias ProjectFolder = LocalSchemaV4.ProjectFolder
/// One "Not going" mark on this Mac. See ``LocalSchemaV4/SkippedMeeting``.
public typealias SkippedMeeting = LocalSchemaV4.SkippedMeeting
