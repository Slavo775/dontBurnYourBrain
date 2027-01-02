import Foundation
import Observation
import SwiftData

/// The names of the projects that are made in their tracker, see
/// ``TrackerKind/holdsProjects``: a name that changes there is followed here,
/// unless he typed another one here.
///
/// A project follows while its name is the one last known from there, which
/// is kept for its account and its scope. At the first look, with nothing
/// known, it follows when both names are equal, and keeps its own otherwise.
/// Typing the name it has there makes it follow again. Nothing is renamed
/// without an answer of the tracker, nor while he types the name.
@MainActor
@Observable
public final class ProjectNames {
    /// The name a project had there at the last look.
    private struct Known: Codable, Equatable {
        let accountID: UUID
        let scope: String
        let name: String
    }

    /// What is known, by the project's identifier.
    private var known: [String: Known]
    /// The last answer of each account, for a project that is looked at again between two.
    @ObservationIgnored private var answers: [UUID: [TrackerScope]] = [:]
    /// The project whose name he types.
    @ObservationIgnored private var edited: UUID?
    @ObservationIgnored private let keep: (Data) -> Void

    /// What was `kept`, or nothing when that can't be read, with each change given to `keep`.
    public init(kept: Data?, keep: @escaping (Data) -> Void) {
        // What can't be read is as good as none: then only equal names follow.
        known = kept.flatMap { try? JSONDecoder().decode([String: Known].self, from: $0) } ?? [:]
        self.keep = keep
    }

    /// The name `project` had in its tracker at the last look, or `nil` while that is unknown.
    public func nameThere(of project: Project) -> String? {
        knownName(of: project)?.name
    }

    /// Has the projects of `account`, archived ones too, follow their names
    /// in `scopes`, all that the account has now.
    public func follow(_ scopes: [TrackerScope], of account: TrackerAccount, in context: ModelContext) throws {
        guard account.kind.holdsProjects else { return }
        answers[account.id] = scopes
        try follow(context.fetch(FetchDescriptor<Project>()).filter { $0.trackerAccount?.id == account.id })
    }

    /// Looks at `project` anew, once it has another scope. That alone never renames it.
    public func scopeChanged(of project: Project) throws {
        known[project.id.uuidString] = nil
        try follow([project])
    }

    /// Notes that `project` has the name of its scope, whose project it was made for.
    func made(_ project: Project) {
        guard let account = project.trackerAccount, account.kind.holdsProjects, let scope = project.trackerScope
        else { return }
        var known = known
        known[project.id.uuidString] = Known(accountID: account.id, scope: scope, name: project.name)
        store(known)
    }

    /// Notes that he types the name of `project`, which no name from there replaces meanwhile.
    public func beginEditing(_ project: Project) {
        edited = project.id
    }

    /// Notes that he typed the name of `project`, which now follows what came meanwhile.
    public func endEditing(_ project: Project) throws {
        guard edited == project.id else { return }
        edited = nil
        try follow([project])
    }

    private func knownName(of project: Project) -> Known? {
        known[project.id.uuidString].flatMap {
            $0.accountID == project.trackerAccount?.id && $0.scope == project.trackerScope ? $0 : nil
        }
    }

    private func follow(_ projects: [Project]) throws {
        var known = known
        var before: [(project: Project, name: String)] = []
        for project in projects where project.id != edited {
            guard let accountID = project.trackerAccount?.id, let scope = project.trackerScope,
                  let name = answers[accountID]?.first(where: { $0.id == scope })?.checkedName
            else { continue }
            if let last = knownName(of: project)?.name, last == project.name, last != name {
                before.append((project, last))
                project.name = name
            }
            known[project.id.uuidString] = Known(accountID: accountID, scope: scope, name: name)
        }
        if let context = before.first?.project.modelContext {
            do {
                try context.save()
            } catch {
                // As before, so the next look finds the same and tries again.
                before.forEach { $0.project.name = $0.name }
                throw error
            }
        }
        store(known)
    }

    private func store(_ known: [String: Known]) {
        guard known != self.known else { return }
        self.known = known
        // Names and identifiers always encode. Without it, they are only not known at the next launch.
        if let data = try? JSONEncoder().encode(known) {
            keep(data)
        }
    }
}

public extension TrackerKind {
    /// Whether its scopes are the owner's own projects, so one is made there
    /// once, and the project here is made from it and goes by its name.
    var holdsProjects: Bool {
        capabilities.isSuperset(of: [.listScopes, .takeTasks])
    }
}

extension TrackerScope {
    /// Its name held to the rule for titles from a tracker, or `nil` when it has none.
    var checkedName: String? {
        IssueReport.shownTitle(name)
    }

    /// What a project made for it is called.
    var projectName: String {
        checkedName ?? id
    }
}
