import Foundation
import Observation
import SwiftData

/// The owner's choice of where a project's time is also written, see
/// ``TimeCopyPlace``, until he confirmed it: a scope that is there, or a new
/// one named after the project. Nothing changes before ``start(at:)``.
@MainActor
@Observable
public final class TimeCopyChoice {
    /// Where the choice stands.
    public enum Stage {
        /// It asks the tracker for its scopes.
        case loading
        /// It waits for him.
        case ready
        /// It makes what he chose.
        case starting
        /// The project's time goes there from now on.
        case started
        /// The tracker did not do what was asked, for this reason, so no time goes there.
        case failed(any Error)
    }

    /// Where the choice stands.
    public private(set) var stage = Stage.loading
    /// The scopes of the tracker to choose from. Empty before they are loaded.
    public private(set) var scopes: [TrackerScope] = []
    /// The scope the time goes into, or `nil` for a new one named after the project.
    public var scope: String?
    /// Whether a new scope is private, see ``IssueTracking/makeScope(named:isPrivate:)``.
    /// At first it is for a project whose tracker is likely a company's.
    public var isPrivate: Bool

    /// The project whose time it is.
    public let project: Project
    private let account: TrackerAccount
    private let context: ModelContext
    private let calendar: Calendar
    private let tracker: () throws -> any IssueTracking

    /// A choice for the time of `project`, kept in `context`, with days in
    /// `calendar`, among the scopes of `account`, which `tracker` reaches.
    public init(
        for project: Project, into account: TrackerAccount, in context: ModelContext, calendar: Calendar,
        tracker: @escaping () throws -> any IssueTracking,
    ) {
        self.project = project
        self.account = account
        self.context = context
        self.calendar = calendar
        self.tracker = tracker
        isPrivate = project.trackerAccount?.kind.isLikelyCompanys == true
    }

    /// Whether a scope of the project's name would be new there, so it can be chosen, and be private.
    public var canMakeScope: Bool {
        !scopes.contains { $0.isNamed(as: project.name) }
    }

    /// Whether the titles of its issues, likely a company's, would go into a
    /// scope that is not private, so others may see them.
    public var mayShowTitles: Bool {
        !willBePrivate && project.trackerAccount?.kind.isLikelyCompanys == true
    }

    /// The site of the project's own tracker when the chosen scope sends its
    /// time there, so it no longer goes from here, or `nil`.
    public var siteOfTime: String? {
        scopes.first { $0.id == scope }?.siteOfTime(of: project)
    }

    /// Whether the chosen scope is private, or the new one will be.
    private var willBePrivate: Bool {
        guard let scope else { return isPrivate }
        return scopes.first { $0.id == scope }?.isPrivate == true
    }

    /// Asks the tracker for its scopes, and chooses the one of the project's name.
    public func load() async {
        stage = .loading
        do {
            let scopes = try await tracker().scopes()
            guard !Task.isCancelled else { return }
            self.scopes = scopes
            scope = scope ?? scopes.first { $0.isNamed(as: project.name) }?.id
            stage = .ready
        } catch {
            guard !Task.isCancelled else { return }
            stage = .failed(error)
        }
    }

    /// Has the project's time go to the chosen scope from the day of `now`
    /// on. A new scope is made first, and private at once when it should be,
    /// so no title is ever there before. Does nothing before it is ready.
    public func start(at now: Date) async {
        guard case .ready = stage else { return }
        stage = .starting
        do {
            let place: String = if let scope {
                scope
            } else {
                try await tracker().makeScope(named: project.name, isPrivate: isPrivate).id
            }
            try TimeCopyRoster(context: context).start(
                project, in: place, isPrivate: willBePrivate, of: account, at: now, calendar: calendar,
            )
            stage = .started
        } catch {
            stage = .failed(error)
        }
    }
}

extension TrackerKind {
    /// Whether the titles of its issues are likely a company's, so a scope
    /// for them in another tracker is better private: Jira's.
    var isLikelyCompanys: Bool {
        self == .jira
    }
}
