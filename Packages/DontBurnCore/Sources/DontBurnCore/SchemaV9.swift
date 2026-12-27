import Foundation
import SwiftData

// The oldest version the app still opens, as 0.5.0 wrote it. The eight before
// it are gone since card #261, and a store of theirs gets a message instead,
// see ``ModelStoreError/tooOld``.
//
// The sync rules, which hold in every version: every attribute has a default
// or is optional, every relationship is optional with an inverse, and nothing
// is unique. Every name is permanent once sync goes live.

/// The ninth version of the data model, the oldest one kept.
public enum SchemaV9 {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(9, 0, 0)

    /// Every model of this version.
    public static var models: [any PersistentModel.Type] {
        [
            Workspace.self, Project.self, TimeBlock.self, TimeEntry.self, FocusPreset.self,
            TrackerAccount.self, IssueLink.self, ReviewChange.self, WorklogPush.self, TimeOff.self,
            AcceptedProposal.self,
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

        /// The workspace the project belongs to.
        public var workspace: Workspace?
        /// The tracker account the project's issues come from, or `nil` when
        /// the project has none, so its blocks and entries name only issues
        /// typed by hand. See ``TimeBlock/link(_:from:)``.
        public var trackerAccount: TrackerAccount?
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

    /// Planned time for one workspace.
    ///
    /// A block with a rhythm keeps its own copy of it, made when it starts, so
    /// a later change to the preset never rewrites it. The copy is read-only
    /// outside the package for the same reason. A block whose focus or break
    /// minutes are zero has no rhythm, as every block from before presets.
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

        /// A planned block in `workspace`.
        public init(workspace: Workspace?, plannedStart: Date, plannedMinutes: Int, state: TimeBlockState = .planned) {
            self.workspace = workspace
            self.plannedStart = plannedStart
            self.plannedMinutes = plannedMinutes
            stateRaw = state.rawValue
        }
    }
}
