import DontBurnCore
import os
import SwiftData

// The owner's projects that are made in a tracker, see ``DontBurnCore/TrackerKind/holdsProjects``.

extension TrackerConnections {
    private static let log = Logger.app("projects")

    /// The account of `accounts` that holds the owner's projects and can be
    /// reached on this Mac, so new projects come from it, or `nil` for none.
    func projectSource(among accounts: [TrackerAccount]) -> TrackerAccount? {
        isTasksAppHere ? accounts.first(where: \.kind.holdsProjects) : nil
    }

    /// Asks that account of `context` for its projects, and has those here
    /// follow their names. Without it, nothing is asked.
    func followNames(in context: ModelContext) async {
        do {
            guard let account = try projectSource(among: context.fetch(FetchDescriptor<TrackerAccount>())) else {
                return
            }
            let scopes = try await tracker(for: account, in: context).scopes()
            // He may have removed it while it answered.
            guard account.modelContext != nil else { return }
            follow(scopes, of: account, in: context)
        } catch {
            // Every name stays. Why it did not answer is said where he asks it for something.
            Self.log.info("Could not read the names of the projects: \(error.localizedDescription)")
        }
    }

    /// Has the projects of `account` follow their names in `scopes`.
    func follow(_ scopes: [TrackerScope], of account: TrackerAccount, in context: ModelContext) {
        keepingNames { try projectNames.follow(scopes, of: account, in: context) }
    }

    /// Runs `change`, which may rename projects, and logs when that could not be saved.
    func keepingNames(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            Self.log.error("Could not save the new name of a project: \(error.localizedDescription)")
        }
    }

    /// The choice of which projects of `account` come here, starting on `workspace`.
    func projectsToAdd(
        from account: TrackerAccount, startingIn workspace: Workspace, in context: ModelContext,
    ) -> ProjectsToAdd {
        ProjectsToAdd(from: account, startingIn: workspace, in: context, names: projectNames) { [self] in
            try tracker(for: account, in: context)
        }
    }

    /// A new project for `workspace`, made in `account` too unless he chooses another of `accounts`.
    func newProject(
        in workspace: Workspace, trackedBy account: TrackerAccount, among accounts: [TrackerAccount],
        context: ModelContext,
    ) -> NewProject {
        NewProject(
            in: workspace, trackedBy: account, among: accounts, context: context, names: projectNames,
        ) { [self] in
            try tracker(for: $0, in: context)
        }
    }
}
