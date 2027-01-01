import Foundation
import SwiftData

// The models of version 9 that come after ``SchemaV9/TimeBlock``, in a file of
// their own only for the length of SchemaV9.swift. The last two are what every
// version up to 16 has of them, before later ones added fields. The extension
// declares the conformance, so it takes no access level of its own and each
// class says `public` itself, as the @Model macro needs.

extension SchemaV9: VersionedSchema {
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
    /// tracker account is an issue typed by hand, or one whose account was
    /// deleted since.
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

        /// The tracker's kind, `nil` for an issue typed by hand, or Jira when
        /// the stored value is unknown.
        public var trackerKind: TrackerKind? {
            trackerKindRaw.map { TrackerKind(rawValue: $0) ?? .jira }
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

    /// What one row of the time review sent to its tracker as a worklog, or
    /// tried to: one project's time on one issue on one day.
    ///
    /// The project and the tracker account are named by their identifiers,
    /// not by relationships, so no other model changes. Its comment
    /// is the user's own text, never written to a log. Change it through
    /// ``WorklogSender``.
    @Model
    public final class WorklogPush {
        /// The push's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day reviewed.
        public internal(set) var day = ModelDefaults.unsetDate
        /// The identifier of the project the row is for, see ``SchemaV16/Project/id``.
        public internal(set) var projectID = UUID()
        /// The key of the row's issue.
        public internal(set) var issueKey = ""
        /// The identifier of the tracker account the worklog went to, see
        /// ``SchemaV16/TrackerAccount/id``. Changes and removals go there.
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
        /// The start the worklog was sent with.
        public internal(set) var sentStart = ModelDefaults.unsetDate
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
        /// `day`, to the account `trackerAccountID`.
        init(day: Date, projectID: UUID, issueKey: String, trackerAccountID: UUID) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
            self.trackerAccountID = trackerAccountID
        }
    }

    /// The time he accepted from a proposal for one row of the time review:
    /// one project's agent time on one issue on one day, with his own time
    /// added. The row shows it as proposed, beside the tracked time, and
    /// sends it with it.
    ///
    /// The project is named by its identifier, not by a relationship, so no
    /// other model changes. Only the hours and the start are kept,
    /// never the issue's title or what the agent did. Make it through
    /// ``ProposedTime/Proposal/accept(in:)``.
    @Model
    public final class AcceptedProposal {
        /// The record's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day.
        public internal(set) var day = ModelDefaults.unsetDate
        /// The identifier of the project the row is for, see ``SchemaV16/Project/id``.
        public internal(set) var projectID = UUID()
        /// The key of the row's issue, or, since card #214, the identifier
        /// of an own task, which the time review leaves out.
        public internal(set) var issueKey = ""
        /// The minutes accepted, already rounded by the workspace's step.
        public internal(set) var minutes = 0
        /// When the agent began working on the issue that day, where a
        /// worklog of a row with no tracked time starts.
        public internal(set) var start = ModelDefaults.unsetDate

        /// Nothing accepted yet for the row of `projectID`'s time on `issueKey` on `day`.
        init(day: Date, projectID: UUID, issueKey: String) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
        }
    }
}
