import Foundation
import Observation
import SwiftData

/// Moves a project's own tasks into a tracker that takes them with their
/// past, see ``TrackerCapability/takeTasks``, once he confirmed it.
///
/// ``count(at:)`` only reads, here and there, and says what would happen.
/// ``move(at:)`` takes each task into the tracker, links its time here to the
/// issue it is there, and brings that time there day by day, as Time review
/// sends it. Not a minute, a start or a note changes here. At the end the
/// project works with the tracker alone: its own tasks are switched off, and
/// never deleted.
///
/// The tracker knows an issue made for a task by the task's identifier, and
/// this app keeps which issue each task is. Each task and each worklog is
/// saved as soon as it is done. So a move that was cut off, anywhere, goes on
/// where it stopped, and nothing is there twice.
@MainActor
@Observable
public final class OwnTaskMove {
    /// Where the move stands.
    public enum Stage {
        /// It counts what there is, here and there.
        case counting
        /// It counted, and waits for him.
        case ready(Plan)
        /// It moves, from 0 to 1.
        case moving(Double)
        /// It ended, with what is left to do.
        case moved(Rest)
        /// It could not count, or stopped for this reason. What it moved stays moved.
        case failed(any Error)
    }

    /// What a move that ended left to do. Each is empty after a whole one.
    public struct Rest: Equatable, Sendable {
        /// How many worklogs failed, which wait in Time review.
        public let failures: Int
        /// The titles of the tasks that wait for a block to end.
        public let waiting: [String]
    }

    /// Where the move stands.
    public private(set) var stage = Stage.counting
    /// The scopes of the tracker to choose from, by name. Empty before it counted.
    public private(set) var scopes: [TrackerScope] = []
    /// The scope the tasks go into, or `nil` for a new one named after the
    /// project. Count again after a change.
    public var scope: String?
    /// Whether a new scope is private, see ``IssueTracking/makeScope(named:isPrivate:)``.
    public var isPrivate = false

    /// The project whose tasks move.
    public let project: Project
    let account: TrackerAccount
    let calendar: Calendar
    let writesSince: Date?
    let sender: WorklogSender
    private let tracker: () throws -> any IssueTracking
    /// Whether he stopped it.
    @ObservationIgnored private var isStopped = false

    /// A move of `project`'s own tasks into `account`, which `tracker`
    /// reaches, that sends time through `sender`, with days in `calendar`.
    /// `writesSince` is the first day whose time goes there by itself, or
    /// `nil` while none does.
    public init(
        of project: Project, into account: TrackerAccount, sender: WorklogSender, calendar: Calendar,
        writesSince: Date?, tracker: @escaping () throws -> any IssueTracking,
    ) {
        self.project = project
        self.account = account
        self.sender = sender
        self.calendar = calendar
        self.writesSince = writesSince
        self.tracker = tracker
        scope = project.trackerAccount?.id == account.id ? project.trackerScope : nil
    }

    var context: ModelContext {
        sender.context
    }

    /// Whether a scope of the project's name would be new there, so it can be chosen, and be private.
    public var canMakeScope: Bool {
        !scopes.contains { $0.isNamed(as: project.name) }
    }

    /// Reads what there is here and there, as of `now`, and says what the
    /// move would do. Writes nothing. The first time it chooses the scope
    /// that takes the project's time already, or else the one of its name.
    /// Cancelled, as when the choice changed again, it leaves the answer to
    /// the next one. Does nothing while it moves.
    public func count(at now: Date) async {
        if case .moving = stage {
            return
        }
        stage = .counting
        do {
            let tracker = try tracker()
            // Read each time, since a move that was cut off may have made one.
            scopes = try await tracker.scopes()
            let copied = try copiedScope()
            scope = scope ?? (scopes.first { $0.id == copied } ?? scopes.first { $0.isNamed(as: project.name) })?.id
            let plan = try await plan(through: tracker, at: now)
            guard !Task.isCancelled else { return }
            stage = .ready(plan)
        } catch {
            guard !Task.isCancelled else { return }
            stage = .failed(error)
        }
    }

    /// Moves what ``count(at:)`` found, with the time `now` gives. Does
    /// nothing before it counted. Fails with ``WorklogSenderError/busy``
    /// while the sender does something else.
    public func move(at now: () -> Date) async {
        guard case .ready = stage else { return }
        do {
            try sender.start(.moving)
        } catch {
            stage = .failed(error)
            return
        }
        defer { sender.work = nil }
        isStopped = false
        stage = .moving(0)
        do {
            let tracker = try tracker()
            let scope = try await chosenScope(through: tracker, at: now)
            // Time whose add got no answer would pass for time from elsewhere.
            try await sender.settle(in: account)
            let keys = try await takeTasks(into: scope, through: tracker, at: now)
            let failures = try await bringTime(on: keys, at: now)
            let waiting = try ownTasks.filter { try !links(to: $0).isEmpty }.map(\.title)
            if waiting.isEmpty {
                project.usesOwnTasks = false
                try context.save()
            }
            stage = .moved(Rest(failures: failures, waiting: waiting))
        } catch {
            stage = .failed(error)
        }
    }

    /// Stops the move after what it does now. It then fails with a `CancellationError`.
    public func stop() {
        isStopped = true
    }

    /// The project's own tasks, open and done, by title.
    var ownTasks: [OwnTask] {
        (project.ownTasks ?? []).filter { $0.modelContext != nil }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: - Private

    /// The scope the tasks go into, made when it is new. From then on the
    /// project's entries may name the tracker's issues, and own tasks stay on beside it until the end.
    private func chosenScope(through tracker: any IssueTracking, at now: () -> Date) async throws -> String {
        let chosen: String
        if let scope {
            chosen = scope
        } else {
            let made = try await tracker.makeScope(named: project.name, isPrivate: isPrivate)
            // So it can be shown and chosen, also when the move stops later on.
            scopes.append(made)
            chosen = made.id
        }
        scope = chosen
        project.useTracker(account, at: now())
        project.trackerScope = chosen
        try context.save()
        return chosen
    }

    /// Takes each task into `scope` and links its time here to it, and gives
    /// the keys. One whose block runs waits.
    private func takeTasks(
        into scope: String, through tracker: any IssueTracking, at now: () -> Date,
    ) async throws -> Set<String> {
        var keys: Set<String> = []
        let tasks = ownTasks
        for (index, task) in tasks.enumerated() {
            guard !isStopped else { throw CancellationError() }
            stage = .moving(Double(index) / Double(2 * tasks.count))
            // Read again each time: he may have deleted it, or begun a block on it, while the tracker answered.
            guard task.modelContext != nil, try !isRunning(task),
                  let place = try await take(task, into: scope, through: tracker, at: now),
                  task.modelContext != nil, try !isRunning(task)
            else { continue }
            try link(task, to: place, at: now())
            keys.insert(place.issue.key)
        }
        return keys
    }

    /// The issue in `scope` that `task` is from now on, or `nil` when he
    /// deleted it meanwhile, with what is left there of its time elsewhere.
    /// Two own tasks whose hours came there as those of one task, by their
    /// ticket or their title, are that one: it stays open while one of them
    /// is, and has the notes of both.
    private func take(
        _ task: OwnTask, into scope: String, through tracker: any IssueTracking, at now: () -> Date,
    ) async throws -> TaskPlace? {
        var place = try await place(of: task, through: tracker, at: now()).place
        if place?.owner != .another {
            var (key, twins): (String?, [OwnTask]) = (nil, [])
            if let known = place, known.owner == .nobody {
                key = known.issue.key
                twins = try await self.twins(of: task, on: known.issue.key, through: tracker, at: now())
            }
            guard task.modelContext != nil else { return nil }
            place = try await tracker.take(moved(task, with: twins, at: now()), into: scope, as: key)
        }
        guard let place, task.modelContext != nil else { return nil }
        return try await takeBackCopies(of: task, besides: place)
    }

    /// Brings the time on `keys` to the tracker, a day at a time, and gives
    /// how many worklogs failed on their own. Any other failure ends it.
    private func bringTime(on keys: Set<String>, at now: () -> Date) async throws -> Int {
        let days = try days(on: keys, at: now())
        let projectID = project.id
        var failures = 0
        for (index, day) in days.enumerated() {
            guard !isStopped else { throw CancellationError() }
            stage = .moving(0.5 + Double(index) / Double(2 * days.count))
            let failed = try await sender.bring([day], since: writesSince, calendar: calendar, at: now) { row in
                row.project.id == projectID && row.issue.map { keys.contains($0.key) } == true
            }
            if let last = failed.last, !last.isOfOneRow {
                throw last
            }
            failures += failed.count
        }
        return failures
    }
}

extension WorklogFailure: Error {}
