import DontBurnCore
import Foundation
import os
import SwiftData

/// The project each agent session works in, found once and kept until a
/// project or a folder is saved.
///
/// A working session sends an event with every tool, and a few busy ones many
/// a minute. Finding the project reads every project and every folder and
/// resolves a path on the disk, all on the thread the interface draws on, so
/// an event looks it up here instead. A session in another folder is found again.
@MainActor
final class SessionProjects {
    /// One session in one folder.
    private struct Place: Hashable {
        let session: AgentSession.ID
        let folder: String
    }

    /// The most places that are kept. More only come in a run of months, and then it starts anew.
    private static let most = 500

    private let find: (AgentSession) throws -> UUID?
    private let findKeepsTime: (UUID) throws -> Bool
    /// The project of each place, `nil` for one in no project.
    private var projects: [Place: UUID?] = [:]
    /// Whether each project keeps agent time without an issue.
    private var keepsTime: [UUID: Bool] = [:]
    private var watches: [SaveWatch] = []
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "sessions")

    /// The projects `find` finds and what `keepsTimeWithoutIssue` says of
    /// them, each asked once until `stores` save a project, its workspace or
    /// its tracker account, or a folder.
    init(
        stores: (synced: ModelContext?, local: ModelContext?), find: @escaping (AgentSession) throws -> UUID?,
        keepsTimeWithoutIssue: @escaping (UUID) throws -> Bool,
    ) {
        self.find = find
        findKeepsTime = keepsTimeWithoutIssue
        let forget: @MainActor () -> Void = { [weak self] in
            self?.projects = [:]
            self?.keepsTime = [:]
        }
        watches = [
            stores.synced.map { synced in
                SaveWatch(synced, for: { $0 is Project || $0 is Workspace || $0 is TrackerAccount }, onSave: forget)
            },
            stores.local.map { SaveWatch($0, for: { $0 is ProjectFolder }, onSave: forget) },
        ].compactMap(\.self)
    }

    /// The identifier of the project whose folder holds `session`'s folder,
    /// or `nil` for none, or once the reason it could not be read is logged.
    func project(of session: AgentSession) -> UUID? {
        let place = Place(session: session.id, folder: session.folder)
        if let known = projects[place] {
            return known
        }
        do {
            let found = try find(session)
            if projects.count >= Self.most {
                projects = [:]
            }
            projects[place] = .some(found)
            return found
        } catch {
            // The error may name a path, so only its code is logged. With no project no stretch is kept.
            log.error("A session's project could not be read, error \((error as NSError).code)")
            return nil
        }
    }

    /// Whether the project `id` keeps agent time without an issue, see
    /// ``DontBurnCore/SchemaV16/Project/keepsAgentTimeWithoutIssue(keepsTime:)``,
    /// or `false` when there is no such project, or it could not be read.
    func keepsTimeWithoutIssue(_ id: UUID) -> Bool {
        if let known = keepsTime[id] {
            return known
        }
        do {
            let keeps = try findKeepsTime(id)
            keepsTime[id] = keeps
            return keeps
        } catch {
            // As for a session's project, only the error's code is logged. Without an answer no stretch is kept.
            log.error("A project's tracker could not be read, error \((error as NSError).code)")
            return false
        }
    }
}

extension SessionProjects {
    /// The projects of `stores`, whose trackers keep time as `keepsTime` says.
    convenience init(
        stores: (synced: ModelContainer?, local: ModelContainer?), keepsTime: @escaping (TrackerAccount) -> Bool,
    ) {
        let (synced, local) = (stores.synced?.mainContext, stores.local?.mainContext)
        self.init(stores: (synced, local)) { session in
            guard let synced, let local else { return nil }
            let all = try synced.fetch(FetchDescriptor<Project>())
            return try session.project(in: ProjectFolders(context: local), among: all)?.id
        } keepsTimeWithoutIssue: { id in
            let project = try synced?.fetch(FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })).first
            return project?.keepsAgentTimeWithoutIssue(keepsTime: keepsTime) == true
        }
    }
}
