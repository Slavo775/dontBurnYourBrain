import Foundation
import Observation
import SwiftData

/// A project he makes here, and, with a tracker that holds his projects, see
/// ``TrackerKind/holdsProjects``, there first. Nothing is here before it is
/// there.
///
/// It looks there before it makes one. So a project that is there already is
/// never taken without asking, and one that an earlier try made, whose answer
/// was lost or which could not be saved here, is found and linked.
@MainActor
@Observable
public final class NewProject: Identifiable {
    /// Where it stands.
    public enum Stage {
        /// It waits for him.
        case ready
        /// It makes the project.
        case making
        /// The tracker has this one of its name, which is not here.
        /// `isOpen` says that others see it though he asked for a private one.
        case there(TrackerScope, isOpen: Bool)
        /// The tracker has this one of its name, which a project here belongs to.
        case taken(TrackerScope, holder: Project)
        /// The tracker did not do what was asked, for this reason.
        case failed(any Error)
        /// It could not be saved here, for this reason.
        case notSaved(any Error)
    }

    /// Where it stands. Another name or tracker starts it over.
    public private(set) var stage = Stage.ready
    /// What he typed as its name.
    public var name = "" {
        didSet { startOver(if: name != oldValue) }
    }

    /// Its tracker: none, or an account. At first the one that holds his projects.
    public var tracker: TrackerChoice {
        didSet { startOver(if: tracker != oldValue) }
    }

    /// Whether the one made there is private, see ``IssueTracking/makeScope(named:isPrivate:)``.
    public var isPrivate = false

    /// Every tracker account, to choose from.
    public let accounts: [TrackerAccount]
    private let workspace: Workspace
    private let context: ModelContext
    private let names: ProjectNames
    private let adapter: (TrackerAccount) throws -> any IssueTracking
    /// The name that was last asked for there, and the scopes from before,
    /// so one that came since is the one made here.
    @ObservationIgnored private var asked: (name: String, before: Set<String>)?

    /// A project for `workspace`, kept in `context`, whose tracker is
    /// `account` until he chooses another of `accounts`, each reached through
    /// `adapter`. Its name is followed from then on in `names`.
    public init(
        in workspace: Workspace, trackedBy account: TrackerAccount, among accounts: [TrackerAccount],
        context: ModelContext, names: ProjectNames, adapter: @escaping (TrackerAccount) throws -> any IssueTracking,
    ) {
        self.workspace = workspace
        self.accounts = accounts
        self.context = context
        self.names = names
        self.adapter = adapter
        tracker = .account(account.id)
    }

    /// Whether it is made in its tracker too, so it can be private there.
    public var isMadeThere: Bool {
        account?.kind.holdsProjects == true
    }

    /// Whether ``confirm()`` has something to do.
    public var canConfirm: Bool {
        switch stage {
        case .making, .taken: false
        case .ready, .there, .failed, .notSaved: !name.isBlank
        }
    }

    /// Makes the project, or adds the one that is there once he was told of
    /// it, and returns it. `nil` when ``stage`` says what he has to do first.
    public func confirm() async -> Project? {
        guard canConfirm else { return nil }
        let told = stage
        stage = .making
        if case let .there(scope, _) = told {
            return save(scope)
        }
        guard let account, isMadeThere else { return save(nil) }
        do {
            return try await make(through: adapter(account))
        } catch {
            stage = .failed(error)
            return nil
        }
    }

    private var account: TrackerAccount? {
        accounts.first { tracker == .account($0.id) }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func startOver(if isChanged: Bool) {
        if case .making = stage {
            return
        }
        if isChanged {
            stage = .ready
        }
    }

    private func make(through tracker: any IssueTracking) async throws -> Project? {
        let (name, isPrivate) = (trimmedName, isPrivate)
        let scopes = try await tracker.scopes()
        if let asked, asked.name == name, let own = scopes.first(where: {
            !asked.before.contains($0.id) && $0.isNamed(as: name) && ($0.isPrivate ?? isPrivate) == isPrivate
        }) {
            return save(own)
        }
        if let known = scopes.first(where: { $0.isNamed(as: name) }) {
            return try tell(of: known)
        }
        let before = Set(scopes.map(\.id))
        // Before the call, since it may take effect whatever comes back.
        asked = (name, before)
        do {
            let scope = try await tracker.makeScope(named: name, isPrivate: isPrivate)
            // The tracker found one of that name where this app saw none.
            return try before.contains(scope.id) ? tell(of: scope) : save(scope)
        } catch IssueTrackerError.scopeNotPrivate {
            // Somebody made it since the look.
            asked = nil
            guard let other = try await tracker.scopes().first(where: { $0.isNamed(as: name) }) else {
                throw IssueTrackerError.scopeNotPrivate
            }
            return try tell(of: other)
        }
    }

    /// Says that `scope` was there already, and whether it is here too.
    private func tell(of scope: TrackerScope) throws -> Project? {
        stage = try holder(of: scope).map { .taken(scope, holder: $0) }
            ?? .there(scope, isOpen: isPrivate && scope.isPrivate != true)
        return nil
    }

    private func holder(of scope: TrackerScope) throws -> Project? {
        try account.flatMap { try ProjectRoster(context: context).holders(of: $0)[scope.id] }
    }

    /// Makes the project here, for `scope` or with a name of its own, unless
    /// one came here for that scope meanwhile.
    private func save(_ scope: TrackerScope?) -> Project? {
        do {
            if let scope, let holder = try holder(of: scope) {
                stage = .taken(scope, holder: holder)
                return nil
            }
            let draft = ProjectRoster.Draft(
                name: scope?.projectName ?? trimmedName, scope: scope?.id, workspace: workspace,
            )
            let project = try ProjectRoster(context: context).add([draft], from: account).first
            project.map(names.made)
            return project
        } catch {
            stage = .notSaved(error)
            return nil
        }
    }
}
