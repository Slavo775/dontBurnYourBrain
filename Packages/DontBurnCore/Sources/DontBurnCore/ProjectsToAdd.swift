import Foundation
import Observation
import SwiftData

/// The owner's choice of which projects of a tracker come here, each into
/// its workspace, see ``TrackerKind/holdsProjects``. It lists those that are
/// not here yet, see ``ProjectRoster/holders(of:)``. Nothing changes before
/// ``add()``, and nothing ever there.
@MainActor
@Observable
public final class ProjectsToAdd: Identifiable {
    /// Where the choice stands.
    public enum Stage {
        /// It asks the tracker for its projects.
        case loading
        /// It waits for him.
        case ready
        /// The tracker did not answer, for this reason.
        case failed(any Error)
    }

    /// A project there that is not here yet.
    public struct Row: Identifiable {
        /// Its scope in the tracker.
        public let id: String
        /// What it is called there, and will be here.
        public let name: String
        /// Whether he ticked it.
        public var isChosen = false
        /// The workspace it goes to.
        public var workspaceID: UUID
    }

    /// Where the choice stands.
    public private(set) var stage = Stage.loading
    /// The projects to choose from, as the tracker orders them.
    public var rows: [Row] = []
    /// Whether the tracker has no project at all.
    public private(set) var hasNoneThere = false
    /// The projects here that are linked to one there and archived, or their workspace is.
    public private(set) var archived: [Project] = []
    /// The workspaces to choose from, in their order.
    public private(set) var workspaces: [Workspace] = []
    /// Why the last ``add()`` saved nothing, or `nil`.
    public private(set) var saveError: (any Error)?

    private let workspace: Workspace
    private let account: TrackerAccount
    private let context: ModelContext
    private let names: ProjectNames
    private let tracker: () throws -> any IssueTracking

    /// A choice among the projects of `account`, which `tracker` reaches,
    /// that starts on `workspace`, one in everyday use, and is kept in
    /// `context`. Their names are followed from then on in `names`.
    public init(
        from account: TrackerAccount, startingIn workspace: Workspace, in context: ModelContext, names: ProjectNames,
        tracker: @escaping () throws -> any IssueTracking,
    ) {
        self.account = account
        self.workspace = workspace
        self.context = context
        self.names = names
        self.tracker = tracker
    }

    /// How many he ticked.
    public var chosenCount: Int {
        rows.count(where: \.isChosen)
    }

    /// Asks the tracker for its projects, none of them ticked.
    public func load() async {
        stage = .loading
        do {
            let scopes = try await tracker().scopes()
            guard !Task.isCancelled else { return }
            try names.follow(scopes, of: account, in: context)
            workspaces = try WorkspaceRoster(context: context).activeWorkspaces()
            let holders = try ProjectRoster(context: context).holders(of: account)
            hasNoneThere = scopes.isEmpty
            rows = scopes.filter { holders[$0.id] == nil }.map {
                Row(id: $0.id, name: $0.projectName, workspaceID: workspace.id)
            }
            archived = scopes.compactMap { holders[$0.id] }.filter {
                $0.isPutAway && $0.trackerAccount?.id == account.id
            }
            stage = .ready
        } catch {
            guard !Task.isCancelled else { return }
            stage = .failed(error)
        }
    }

    /// The workspace chosen for `row` when it has a project of the same name
    /// already, archived or not, or `nil`. That project is another one, so both can exist.
    public func workspaceWithSameName(as row: Row) -> Workspace? {
        workspaces.first { workspace in
            workspace.id == row.workspaceID && workspace.projects?.contains { $0.name == row.name } == true
        }
    }

    /// Makes what he ticked, all at once, each last in its workspace, and
    /// returns it, without what came here meanwhile. `nil` when nothing could
    /// be saved, see ``saveError``, or before it is ready.
    public func add() -> [Project]? {
        guard case .ready = stage else { return nil }
        do {
            let roster = ProjectRoster(context: context)
            let holders = try roster.holders(of: account)
            let drafts = rows.compactMap { row in
                row.isChosen && holders[row.id] == nil ? workspaces.first { $0.id == row.workspaceID }.map {
                    ProjectRoster.Draft(name: row.name, scope: row.id, workspace: $0)
                } : nil
            }
            let added = try roster.add(drafts, from: account)
            added.forEach(names.made)
            saveError = nil
            return added
        } catch {
            saveError = error
            return nil
        }
    }
}
