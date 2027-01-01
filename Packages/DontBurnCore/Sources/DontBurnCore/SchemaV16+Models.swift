import Foundation
import SwiftData

// The models of version 16 that come after ``SchemaV16/TimeBlock``, copied
// from version 15 unchanged, the new ``SchemaV16/OwnTask``, and two that are
// the same in every version a store can come from, so the older versions list
// them too: ``SchemaV16/ReviewChange`` and ``SchemaV16/TimeOff``. In a file of
// their own only for the length of SchemaV16.swift. The extension declares
// the conformance, so it takes no access level of its own and each class
// says `public` itself, as the @Model macro needs.

extension SchemaV16: VersionedSchema {
    /// One real interval of tracked time.
    @Model
    public final class TimeEntry {
        /// The entry's own identifier, kept across devices.
        public var id = UUID()
        /// When the entry started, as an absolute instant.
        public var start = ModelDefaults.unsetDate
        /// When the entry ended, or `nil` while it runs.
        public var end: Date?
        /// The stored form of ``kind``.
        public var kindRaw = TimeEntryKind.work.rawValue
        /// The stored form of ``source``.
        public var sourceRaw = TimeEntrySource.timer.rawValue
        /// A free note.
        public var note = ""
        /// How long the entry is planned to last, in minutes, or `nil` when it
        /// has no planned length.
        ///
        /// Set on break entries, so a break ends at the right moment even after
        /// the app was restarted.
        public var plannedMinutes: Int?
        /// The ``CalendarEvent/key`` of the meeting the entry was made from, or
        /// `nil`. While an entry carries it, the meeting counts as taken.
        public internal(set) var calendarEventKey: String?

        /// The workspace the entry belongs to.
        public var workspace: Workspace?
        /// The project the entry is for. Set it with ``assign(_:)``.
        public internal(set) var project: Project?
        /// The block the entry was tracked in.
        public var block: TimeBlock?
        /// The issue the entry is for, its own link. Set it with
        /// ``link(_:from:)``. Deleting the entry deletes the link.
        @Relationship(deleteRule: .cascade, inverse: \IssueLink.entry)
        public internal(set) var issueLink: IssueLink?

        /// The entry's kind, or work when the stored value is unknown.
        public var kind: TimeEntryKind {
            get { TimeEntryKind(rawValue: kindRaw) ?? .work }
            set { kindRaw = newValue.rawValue }
        }

        /// Where the entry came from, or the timer when the stored value is unknown.
        public var source: TimeEntrySource {
            get { TimeEntrySource(rawValue: sourceRaw) ?? .timer }
            set { sourceRaw = newValue.rawValue }
        }

        /// An entry in `workspace` from `start` to `end`, or still running when `end` is `nil`.
        public init(
            workspace: Workspace?,
            start: Date,
            end: Date?,
            kind: TimeEntryKind = .work,
            source: TimeEntrySource = .timer,
            block: TimeBlock? = nil,
            note: String = "",
        ) {
            self.workspace = workspace
            self.start = start
            self.end = end
            kindRaw = kind.rawValue
            sourceRaw = source.rawValue
            self.block = block
            self.note = note
        }
    }

    /// A rhythm of focus intervals and breaks that a block can follow.
    ///
    /// Deleting a preset clears it from its workspaces and blocks. A block
    /// keeps its own copy of the rhythm, so it runs on unchanged.
    @Model
    public final class FocusPreset {
        /// The preset's own identifier, kept across devices. The presets the
        /// app comes with have fixed ones. See ``seedDefaults(into:)``.
        public var id = UUID()
        /// The name shown in the interface.
        public var name = ""
        /// The minutes of each focus interval.
        public var focusMinutes = 25
        /// The minutes of a short break.
        public var breakMinutes = 5
        /// The minutes of a long break, or 0 for none.
        public var longBreakMinutes = 0
        /// Every how many breaks the long one comes, or 0 for none.
        public var roundsBeforeLongBreak = 0
        /// Whether work goes on by itself when a break ends, or the block waits paused for Resume.
        public var resumesAfterBreak = true

        /// The workspaces whose new blocks follow this preset.
        @Relationship(deleteRule: .nullify, inverse: \Workspace.focusPreset)
        public var workspaces: [Workspace]?
        /// The blocks whose rhythm was copied from this preset.
        @Relationship(deleteRule: .nullify, inverse: \TimeBlock.focusPreset)
        public var blocks: [TimeBlock]?

        /// A preset of `focusMinutes` of focus and `breakMinutes` of break,
        /// with a long break of `longBreakMinutes` every `roundsBeforeLongBreak`
        /// breaks when both are above zero.
        public init(
            name: String,
            focusMinutes: Int,
            breakMinutes: Int,
            longBreakMinutes: Int = 0,
            roundsBeforeLongBreak: Int = 0,
            resumesAfterBreak: Bool = true,
        ) {
            self.name = name
            self.focusMinutes = focusMinutes
            self.breakMinutes = breakMinutes
            self.longBreakMinutes = longBreakMinutes
            self.roundsBeforeLongBreak = roundsBeforeLongBreak
            self.resumesAfterBreak = resumesAfterBreak
        }
    }

    /// One account in an issue tracker, such as a Jira site.
    ///
    /// It holds no secret. The token lives in the Keychain item named by
    /// ``keychainItemID``. Deleting the account clears it from its projects and
    /// issue links, so their history stays readable.
    @Model
    public final class TrackerAccount {
        /// The account's own identifier, kept across devices.
        public var id = UUID()
        /// The stored form of ``kind``.
        public var kindRaw = TrackerKind.jira.rawValue
        /// The tracker's web address, such as `https://acme.example`.
        public var baseAddress = ""
        /// The name shown in the interface.
        public var displayName = ""
        /// The account name of the Keychain item that holds the token. Never
        /// the token itself.
        public var keychainItemID = UUID().uuidString

        /// The projects whose issues come from this account.
        @Relationship(deleteRule: .nullify, inverse: \Project.trackerAccount)
        public var projects: [Project]?
        /// The issue links taken from this account.
        ///
        /// Read-only outside the package, because setting this side would
        /// link an issue without ``TimeBlock/link(_:from:)``.
        @Relationship(deleteRule: .nullify, inverse: \IssueLink.trackerAccount)
        public internal(set) var issueLinks: [IssueLink]?

        /// The tracker's kind, or Jira when the stored value is unknown.
        public var kind: TrackerKind {
            get { TrackerKind(rawValue: kindRaw) ?? .jira }
            set { kindRaw = newValue.rawValue }
        }

        /// An account of `kind` at `baseAddress`, with a new Keychain item name.
        public init(kind: TrackerKind, baseAddress: String, displayName: String) {
            kindRaw = kind.rawValue
            self.baseAddress = baseAddress
            self.displayName = displayName
        }
    }

    /// One block's or one entry's link to an issue, with the issue's fields
    /// as they were when it was linked.
    ///
    /// Each block and entry has its own, deleted with it. A link without a
    /// tracker account is an issue typed by hand, one whose account was
    /// deleted since, or an own task, whose kind says so.
    @Model
    public final class IssueLink {
        /// The link's own identifier, kept across devices.
        public var id = UUID()
        /// The stored form of ``trackerKind``, or `nil` for an issue typed by hand.
        public internal(set) var trackerKindRaw: String?
        /// The issue's key or id in its tracker, such as `ACM-412`.
        public internal(set) var key = ""
        /// The issue's title when it was linked.
        public internal(set) var title = ""
        /// The issue's web address as text, or `nil` for none.
        public internal(set) var webAddress: String?

        /// The account the issue came from, or `nil` for an issue typed by hand
        /// or one whose account was deleted since.
        public internal(set) var trackerAccount: TrackerAccount?
        /// The block the link belongs to, or `nil` when it belongs to an entry.
        public internal(set) var block: TimeBlock?
        /// The entry the link belongs to, or `nil` when it belongs to a block.
        public internal(set) var entry: TimeEntry?

        /// The tracker's kind, or `nil` for an issue typed by hand and for a
        /// stored value this build does not know, such as a kind a newer one
        /// added, so it is never taken for another tracker's issue.
        public var trackerKind: TrackerKind? {
            trackerKindRaw.flatMap(TrackerKind.init(rawValue:))
        }

        /// The issue as a plain value.
        public var issue: Issue {
            Issue(trackerKind: trackerKind, key: key, title: title, webAddress: webAddress.flatMap(URL.init(string:)))
        }

        /// A link to `issue` from `account`, or typed by hand when `account` is `nil`.
        init(_ issue: Issue, from account: TrackerAccount?) {
            take(issue, from: account)
        }

        /// Keeps `issue` and `account` as the link's snapshot.
        func take(_ issue: Issue, from account: TrackerAccount?) {
            trackerKindRaw = issue.trackerKind?.rawValue
            key = issue.key
            title = issue.title
            webAddress = issue.webAddress?.absoluteString
            trackerAccount = account
        }
    }

    /// One task of a project's own, which lives in the app rather than in a
    /// tracker, for work without a ticket.
    ///
    /// Blocks and entries name it as an issue of ``TrackerKind/ownTasks``,
    /// keyed by its ``id``, see ``issue``, with no tracker account. Its
    /// fields change through ``OwnTaskRoster``. Two devices that each make
    /// one make two, so nothing is merged.
    @Model
    public final class OwnTask {
        /// The task's own identifier, kept across devices. Links name the
        /// task by it, and the interface never shows it.
        public var id = UUID()
        /// What the task is, such as "Fix the footer", trimmed and never
        /// empty once made.
        public internal(set) var title = ""
        /// Where the task comes from, free text such as a number in another
        /// system or an `https` address, trimmed, or `nil` for none.
        public internal(set) var reference: String?
        /// A free note of one or more lines, or empty for none.
        public internal(set) var note = ""
        /// The stored form of ``state``.
        public internal(set) var stateRaw = OwnTaskState.open.rawValue

        /// The project the task belongs to, and through it its workspace.
        public internal(set) var project: Project?

        /// Whether the task is open or done, or open when the stored value
        /// is unknown.
        public var state: OwnTaskState {
            OwnTaskState(rawValue: stateRaw) ?? .open
        }

        /// An open task of `project` named `title`.
        init(title: String, reference: String?, note: String, project: Project) {
            self.title = title
            self.reference = reference
            self.note = note
            self.project = project
        }
    }

    /// What he changed in one row of the time review: one project's time on
    /// one issue, or on none, on one day.
    ///
    /// The project is named by its identifier, not by a relationship, so no
    /// other model changes. A change whose project is gone names
    /// nothing any longer and is never shown. Change it through
    /// ``TimeReview/Row``.
    @Model
    public final class ReviewChange {
        /// The change's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day reviewed.
        public internal(set) var day = ModelDefaults.unsetDate
        /// The identifier of the project the row is for, see ``SchemaV16/Project/id``.
        public internal(set) var projectID = UUID()
        /// The key of the row's issue, or `nil` for the project's time without one.
        public internal(set) var issueKey: String?
        /// His own number of minutes for the tracker, or `nil` while he has
        /// not changed the rounded one. Stored time is never rounded.
        public internal(set) var minutes: Int?
        /// His comment for the tracker.
        public internal(set) var comment = ""
        /// Whether he left the row out of what goes to the tracker.
        public internal(set) var isLeftOut = false

        /// No change yet to the row of `projectID`'s time on `issueKey` on `day`.
        init(day: Date, projectID: UUID, issueKey: String?) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
        }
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
    /// named by its identifier, not by a relationship, so no other
    /// model changes, and a sync can never drop the link and leave one
    /// workspace's day off reading as every workspace's. Time off is never
    /// an entry and never time worked. Change it through ``TimeOffPlanner``.
    @Model
    public final class TimeOff {
        /// The record's own identifier, kept across devices.
        public var id = UUID()
        /// When the time off starts, as an absolute instant.
        public internal(set) var start = ModelDefaults.unsetDate
        /// When the time off ends, as an absolute instant.
        public internal(set) var end = ModelDefaults.unsetDate
        /// The identifier of the workspace that is off, see
        /// ``SchemaV16/Workspace/id``, or `nil` when every workspace is,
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
