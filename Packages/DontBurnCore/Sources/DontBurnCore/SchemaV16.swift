import Foundation
import SwiftData

// Version 15 plus own tasks, a tracker that lives in the app: the model
// ``OwnTask``, and on ``Project`` the switch ``Project/usesOwnTasks`` and its
// tasks. The models of version 15 are copied, as a new field needs,
// unchanged but those two of ``Project``. The sync rules hold, and
// every name is permanent once sync is live.

/// The sixteenth version of the data model, a step on the way to version 17.
public enum SchemaV16 {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(16, 0, 0)

    /// Every model of this version: those of version 15, with ``OwnTask``,
    /// ``Project/usesOwnTasks`` and ``Project/ownTasks``.
    public static var models: [any PersistentModel.Type] {
        [
            Workspace.self, Project.self, TimeBlock.self, TimeEntry.self, FocusPreset.self,
            TrackerAccount.self, IssueLink.self, ReviewChange.self, SchemaV9.WorklogPush.self, TimeOff.self,
            SchemaV9.AcceptedProposal.self, OwnTask.self,
        ]
    }

    /// A separate area of work, such as one client, with its own settings.
    @Model
    public final class Workspace {
        /// The workspace's own identifier, kept across devices.
        public var id = UUID()
        /// The name shown in the interface.
        public var name = ""
        /// The key into the palette of six, `a` to `f`. See ``color``.
        public var colorKey = WorkspaceColor.teal.rawValue
        /// The position among the workspaces, lowest first.
        public var sortOrder = 0
        /// Whether the workspace is hidden from everyday use.
        public var isArchived = false
        /// The length a new block gets, in minutes.
        public var defaultBlockMinutes = 60
        /// The step the review screen rounds to, in minutes. Stored time is never rounded.
        public var roundingStepMinutes = 15
        /// Whether a break inside a block counts toward the hours sent on.
        public var breaksCount = true
        /// When its own working day starts, in minutes after midnight, or
        /// `nil` for none. Read it through ``workingHours``.
        public internal(set) var workingHoursStart: Int?
        /// When its own working day ends, in minutes after midnight, or
        /// `nil` for none. Read it through ``workingHours``.
        public internal(set) var workingHoursEnd: Int?

        /// The workspace's projects. Deleting the workspace deletes them.
        @Relationship(deleteRule: .cascade, inverse: \Project.workspace)
        public var projects: [Project]?
        /// The workspace's blocks. Deleting the workspace deletes them.
        @Relationship(deleteRule: .cascade, inverse: \TimeBlock.workspace)
        public var blocks: [TimeBlock]?
        /// The workspace's entries. Deleting the workspace deletes them.
        @Relationship(deleteRule: .cascade, inverse: \TimeEntry.workspace)
        public var entries: [TimeEntry]?
        /// The rhythm a new block follows, or `nil` for none, so its blocks
        /// run as they did before presets.
        public var focusPreset: FocusPreset?

        /// The palette color, or the first one when the stored key is unknown.
        public var color: WorkspaceColor {
            get { WorkspaceColor(rawValue: colorKey) ?? .teal }
            set { colorKey = newValue.rawValue }
        }

        /// A workspace with a name and a palette color.
        public init(name: String, color: WorkspaceColor, sortOrder: Int = 0) {
            self.name = name
            colorKey = color.rawValue
            self.sortOrder = sortOrder
        }
    }

    /// A piece of work inside one workspace that blocks and entries can name.
    @Model
    public final class Project {
        /// The project's own identifier, kept across devices.
        public var id = UUID()
        /// The name shown in the interface.
        public var name = ""
        /// The position among the workspace's projects, lowest first.
        public var sortOrder = 0
        /// Whether the project is hidden from everyday use.
        public var isArchived = false
        /// Whether time is tracked for this project. Blocks and entries may
        /// name only a tracked project.
        public var isTimeTracked = true
        /// Where listing and search start in the project's tracker, such as a
        /// Jira project key or a Trello board id, or `nil` for nowhere in particular.
        public var trackerScope: String?
        /// Whether the project has tasks of its own, alone or beside its
        /// tracker account, so its blocks and entries may name them. Off
        /// hides its tasks and keeps them, and the links to them, see
        /// ``Issue/linkable(for:)``.
        public var usesOwnTasks = false

        /// The workspace the project belongs to.
        public var workspace: Workspace?
        /// The tracker account the project's issues come from, or `nil` when
        /// the project has none, so its blocks and entries name only issues
        /// typed by hand, or its own tasks. See ``TimeBlock/link(_:from:)``.
        public var trackerAccount: TrackerAccount?
        /// The project's own tasks, whether ``usesOwnTasks`` is on or not.
        /// Deleting the project deletes them. Read-only outside the package:
        /// a task is made with ``OwnTaskRoster/create(title:reference:note:in:)``.
        @Relationship(deleteRule: .cascade, inverse: \OwnTask.project)
        public internal(set) var ownTasks: [OwnTask]?
        /// The blocks naming this project. Deleting the project keeps them.
        ///
        /// Read-only outside the package, because setting this side would name
        /// the project without ``TimeBlock/assign(_:)``.
        @Relationship(deleteRule: .nullify, inverse: \TimeBlock.project)
        public internal(set) var blocks: [TimeBlock]?
        /// The entries naming this project. Deleting the project keeps them.
        ///
        /// Read-only outside the package, because setting this side would name
        /// the project without ``TimeEntry/assign(_:)``.
        @Relationship(deleteRule: .nullify, inverse: \TimeEntry.project)
        public internal(set) var entries: [TimeEntry]?

        /// A project inside `workspace`.
        public init(name: String, workspace: Workspace?, isTimeTracked: Bool = true, sortOrder: Int = 0) {
            self.name = name
            self.workspace = workspace
            self.isTimeTracked = isTimeTracked
            self.sortOrder = sortOrder
        }
    }

    /// One item placed on the day plan: planned time for one workspace, a
    /// planned break, or a meeting slot, as ``kind`` says.
    ///
    /// The plan holds what was meant, and ``TimeEntry`` what happened: a
    /// block never counts as time, and an entry is never planned. A block
    /// with a rhythm keeps its own copy of it, made when it starts, so a
    /// later change to the preset never rewrites it. The copy is read-only
    /// outside the package for the same reason. A block whose focus or break
    /// minutes are zero has no rhythm, as every block from before presets.
    ///
    /// A planned break names no workspace and is never time worked. Starting
    /// it starts a break with nothing running, ``IdleBreak``, which is never
    /// stored, and marks it done, never running, so it stays on the plan
    /// and is offered no more. Two devices that both start it before they
    /// sync both mark it the same way, which counts nothing twice. A block
    /// of a kind this version does not know, which a newer one may write
    /// once sync is live, is skipped everywhere: never counted, due,
    /// offered, started or made running.
    ///
    /// A meeting slot counts one meeting of a calendar toward its
    /// workspace's plan, the meeting it names by ``calendarEventKey``, at the
    /// meeting's current times. Its own start and minutes are only what the
    /// meeting had when it was counted. It is never due, offered, started,
    /// moved or resized, and the plan reads it apart from the blocks and the
    /// breaks, see ``MeetingSlots``.
    ///
    /// A planned block or break that meetings made room in is in parts, each
    /// a block of its own that remembers the block it is a part of, its
    /// original, by ``roomOriginalID``, ``roomOriginalStart`` and
    /// ``roomOriginalMinutes``, and the meetings, by ``roomMeetingKeys``, see
    /// ``DayPlanner/makeRoom(for:now:)``. The original's own record keeps its
    /// identifier, and is hidden while no part of it is left.
    @Model
    public final class TimeBlock {
        /// The block's own identifier, kept across devices.
        public var id = UUID()
        /// When the block is planned to start, as an absolute instant.
        public var plannedStart = ModelDefaults.unsetDate
        /// How long the block is planned to last, in minutes.
        public var plannedMinutes = 0
        /// The stored form of ``state``.
        public var stateRaw = TimeBlockState.planned.rawValue
        /// The minutes of each focus interval, or 0 when the block has no rhythm.
        public internal(set) var focusMinutes = 0
        /// The minutes of a short planned break, or 0 when the block has no rhythm.
        public internal(set) var breakMinutes = 0
        /// The minutes of a long planned break, or 0 for none.
        public internal(set) var longBreakMinutes = 0
        /// Every how many breaks the long one comes, or 0 for none.
        public internal(set) var roundsBeforeLongBreak = 0
        /// Whether work goes on by itself when a break ends, or the block
        /// waits paused for Resume. Read only when the block has a rhythm.
        public internal(set) var resumesAfterBreak = true
        /// Where the block was planned to start right before it was started
        /// from the plan, or `nil` for a block started by hand, one that is
        /// still planned, and every block started before version 9. Set only
        /// by ``TimerEngine/start(planned:at:)``, and never changed after.
        public internal(set) var keptPlannedStart: Date?
        /// How many minutes the block was planned for right before it was
        /// started from the plan, or `nil` as with ``keptPlannedStart``.
        public internal(set) var keptPlannedMinutes: Int?
        /// The stored form of ``kind``: work for a workspace's block, the
        /// default, so every block of version 11 is one, break, or meeting
        /// for a meeting slot. Set when the item is made, never after.
        public internal(set) var kindRaw = TimeEntryKind.work.rawValue
        /// A free note, such as a break's name, or empty for none. Each work
        /// entry the block opens starts with the note it has then. Editing
        /// either later leaves the other alone. Never written to a log. The
        /// block's own note is never sent to a tracker, but the copies on its
        /// work entries may be offered as the worklog comment, which he sees
        /// before Send.
        public internal(set) var note = ""
        /// The ``CalendarEvent/key`` of the meeting a meeting slot counts, or
        /// `nil` for every other block. Set when the slot is made, never after.
        public internal(set) var calendarEventKey: String?
        /// The identifier of the block this one is a part of since meetings
        /// made room in it, its own for the original's record, or `nil` for
        /// a block in no parts. Every part forgets it once he changes any
        /// part by hand.
        public internal(set) var roomOriginalID: UUID?
        /// Where the block this one is a part of was planned to start before
        /// meetings made room in it, or `nil` as with ``roomOriginalID``.
        public internal(set) var roomOriginalStart: Date?
        /// How many minutes the block this one is a part of was planned for
        /// before meetings made room in it, or `nil` as with ``roomOriginalID``.
        public internal(set) var roomOriginalMinutes: Int?
        /// The ``CalendarEvent/key`` of each meeting that made room in the
        /// block this one is a part of, one per line, by key, or `nil` as
        /// with ``roomOriginalID``. Never a title.
        public internal(set) var roomMeetingKeys: String?
        /// The ``CalendarEvent/key`` of each meeting whose room he undid on
        /// this block, one per line, by key, so it never makes room in it
        /// again, or `nil` for none. Never a title.
        public internal(set) var roomUndoneKeys: String?

        /// The workspace the block belongs to.
        public var workspace: Workspace?
        /// The project the block is for. Set it with ``assign(_:)``.
        public internal(set) var project: Project?
        /// The entries tracked during the block. Deleting the block keeps them.
        @Relationship(deleteRule: .nullify, inverse: \TimeEntry.block)
        public var entries: [TimeEntry]?
        /// The preset the block's rhythm was copied from, or `nil` when it had
        /// none or the preset was deleted since.
        public internal(set) var focusPreset: FocusPreset?
        /// The issue the block is for, its own link. Set it with
        /// ``link(_:from:)``. Deleting the block deletes the link.
        @Relationship(deleteRule: .cascade, inverse: \IssueLink.block)
        public internal(set) var issueLink: IssueLink?

        /// The block's state, or planned when the stored value is unknown.
        public var state: TimeBlockState {
            get { TimeBlockState(rawValue: stateRaw) ?? .planned }
            set { stateRaw = newValue.rawValue }
        }

        /// The item's kind: work for a workspace's block, break for a
        /// planned break, meeting for a meeting slot, or `nil` when the
        /// stored value is unknown. Unlike
        /// ``TimeEntry/kind`` it never falls back to work.
        public var kind: TimeEntryKind? {
            TimeEntryKind(rawValue: kindRaw)
        }

        /// A planned block in `workspace`.
        public init(workspace: Workspace?, plannedStart: Date, plannedMinutes: Int, state: TimeBlockState = .planned) {
            self.workspace = workspace
            self.plannedStart = plannedStart
            self.plannedMinutes = plannedMinutes
            stateRaw = state.rawValue
        }

        /// A planned item of `kind` with no workspace, such as a break, from
        /// `plannedStart` for `plannedMinutes`, with `note`.
        init(_ kind: TimeEntryKind, plannedStart: Date, plannedMinutes: Int, note: String) {
            kindRaw = kind.rawValue
            self.plannedStart = plannedStart
            self.plannedMinutes = plannedMinutes
            self.note = note
        }
    }
}

// The names the rest of the package and the app use for the models of
// version 16, the current one.

/// A separate area of work. See ``SchemaV16/Workspace``.
public typealias Workspace = SchemaV16.Workspace
/// A piece of work inside a workspace. See ``SchemaV16/Project``.
public typealias Project = SchemaV16.Project
/// One item on the day plan, a workspace's block, a break or a meeting slot. See ``SchemaV16/TimeBlock``.
public typealias TimeBlock = SchemaV16.TimeBlock
/// One real interval of tracked time. See ``SchemaV16/TimeEntry``.
public typealias TimeEntry = SchemaV16.TimeEntry
/// A rhythm of focus intervals and breaks. See ``SchemaV16/FocusPreset``.
public typealias FocusPreset = SchemaV16.FocusPreset
/// One account in an issue tracker. See ``SchemaV16/TrackerAccount``.
public typealias TrackerAccount = SchemaV16.TrackerAccount
/// A block's or an entry's link to one issue. See ``SchemaV16/IssueLink``.
public typealias IssueLink = SchemaV16.IssueLink
/// What he changed in one row of the time review. See ``SchemaV16/ReviewChange``.
public typealias ReviewChange = SchemaV16.ReviewChange
/// Time a workspace, or every workspace, is off. See ``SchemaV16/TimeOff``.
public typealias TimeOff = SchemaV16.TimeOff
/// One task of a project's own, in the app. See ``SchemaV16/OwnTask``.
public typealias OwnTask = SchemaV16.OwnTask
