import Foundation
import Observation
import SwiftData

/// Why a sender did not start.
public enum WorklogSenderError: Error, Equatable, Sendable {
    /// It is getting the day ready, sending it or writing by itself already.
    /// They never overlap, so a look for a lost add never runs while that add
    /// may still be going out.
    case busy
    /// Others read the tracker's time, so nothing reaches it without his click.
    case needsHisClick
}

/// Sends a day of the time review to the trackers that keep time, only
/// after he confirmed the sheet that lists each step.
///
/// ``prepare(_:)`` asks the trackers what the sheet needs, and
/// ``send(_:at:)`` sends the steps he confirmed, one at a time. Each result
/// is saved as soon as it arrives, so a cut in the middle leaves the rows
/// that went out marked sent and the rest not, and one failure never stops
/// the others. Nothing is tried again by itself, but a `429` as the adapter
/// waits for it. A row that was sent is updated, never added again, and an
/// add whose answer was lost is looked for before it goes again.
///
/// The one exception is a row that goes by itself, see
/// ``TimeReview/Row/goesByItself``, which the owner switched on for a
/// tracker nobody else reads: ``write(_:since:calendar:at:)`` brings it up to
/// date without the sheet, and ``prepare(_:)`` leaves it out.
///
/// One sender serves one store for as long as the app runs, and does one
/// thing at a time, ``work``, so a send that outlives the view that started
/// it still holds off another.
@MainActor
@Observable
public final class WorklogSender {
    /// What a sender does while it runs.
    public enum Work: Sendable {
        /// Asks the trackers what the sheet needs.
        case checking
        /// Sends what he confirmed.
        case sending
        /// Brings up to date what goes by itself.
        case writing
        /// Moves a project's own tasks and their time, see ``OwnTaskMove``.
        case moving
    }

    /// What it does now, or `nil` while it waits for him.
    public internal(set) var work: Work? {
        didSet {
            guard work == nil else { return }
            // His click goes first, and tells once it is done.
            guard waiting.isEmpty else {
                let clicks = waiting
                waiting = []
                return clicks.forEach { $0.resume() }
            }
            tellIfFree()
        }
    }

    /// Whether the sheet asks him now, so nothing is written by itself under it.
    public var isAsking = false {
        didSet { tellIfFree() }
    }

    /// Called each time it could write by itself again: its work ended, or the sheet closed.
    @ObservationIgnored public var onFree: (() -> Void)?
    /// His clicks on Send that came while it wrote by itself, each until that ends.
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []
    /// Whether he waits for what it writes by itself, so it stops after the worklog that is on its way.
    var isWaitedFor: Bool {
        !waiting.isEmpty
    }

    /// Whether it saves what the trackers answered right now. Such a save is no change of his.
    @ObservationIgnored public private(set) var isSaving = false
    /// The account of each project's own tracker, by the project's identifier,
    /// whose copies there were all looked at since the app started, so only
    /// those of days that change are left to look at, see ``ownCopyDays(_:calendar:at:)``.
    @ObservationIgnored var lookedAtCopies: [UUID: UUID] = [:]
    /// The days whose copies in the project's own tracker may still hold too much.
    @ObservationIgnored var ownCopyDaysLeft: Set<Date> = []
    /// Which projects' time another tracker sends on, so none of it is added
    /// from here, or `nil` when none does.
    @ObservationIgnored let forwarding: TimeForwarding?
    /// The store it sends from.
    public let context: ModelContext
    let timeZone: TimeZone
    private let tracker: (TrackerAccount) throws -> any IssueTracking
    /// Each account's tracker, or why it could not be made, by the account's
    /// identifier, made afresh by each call, so one press of Send reads an
    /// account's sign-in once, not once per row, even after a refusal.
    @ObservationIgnored private var made: [UUID: Result<any IssueTracking, any Error>] = [:]

    /// A sender over `context` that writes starts in `timeZone` and reaches
    /// each account through `tracker`. It adds no time that another tracker
    /// sends on, as `forwarding` says.
    public init(
        context: ModelContext, timeZone: TimeZone, forwarding: TimeForwarding? = nil,
        tracker: @escaping (TrackerAccount) throws -> any IssueTracking,
    ) {
        self.context = context
        self.timeZone = timeZone
        self.forwarding = forwarding
        self.tracker = tracker
    }

    /// The steps that sending `review`'s day takes, after asking the
    /// trackers what they must tell first. Sends no change. A row that is
    /// left to the app, see ``TimeReview/Row/isLeftToApp``, takes none.
    ///
    /// For an add it looks the issue up in the project's tracker: a key the
    /// tracker does not know is not sent, and the row says so. For a change
    /// or a removal it reads the worklog: one that is gone turns the row back
    /// to not sent, and one changed in the tracker shows its values beside
    /// his. An add whose answer was lost is looked for, and taken as sent when
    /// it is there. What it learns is saved, and a failure stays on its row.
    /// Throws ``WorklogSenderError/busy`` while it prepares or sends already.
    public func prepare(_ review: TimeReview) async throws -> [WorklogStep] {
        try start(.checking)
        defer { work = nil }
        try await askForwarding()
        // Its rows read what it finds from the store.
        _ = try await recount(review)
        var steps: [WorklogStep] = []
        for row in review.rows where !row.isLeftToApp {
            for part in row.parts where row.action(of: part) != nil {
                guard !Task.isCancelled else { return steps }
                if let step = await step(for: part, of: row) {
                    steps.append(step)
                }
                try save()
            }
        }
        return steps
    }

    /// Sends `steps`, one at a time, and saves each result as it arrives,
    /// with the time `now` gives. Stops before the next step when the task
    /// is cancelled, and throws when a result cannot be saved, or
    /// ``WorklogSenderError/busy`` while it prepares or sends already. What
    /// it writes by itself makes way first, so his click is never lost to it.
    /// Removals go first, so an entry that got another project is gone from
    /// its old row before a tracker that keeps a stretch once gets it again.
    ///
    /// An add is skipped when its row holds a worklog by then, or may, as
    /// after an earlier send of the same steps, or when another tracker sends
    /// the project's time by then, which it asks first. Before an add goes
    /// out, its row is saved as maybe sent, so a quit before the answer leaves an add
    /// that the next try looks for first, and its comment is kept as his
    /// own, so a comment the row offered from its entries' notes stays what
    /// was sent. A failure that proves nothing was made undoes both in the
    /// save of its result: the row's comment is as it was before, unless he
    /// changed it while the add was out.
    public func send(_ steps: [WorklogStep], at now: () -> Date) async throws {
        while work == .writing {
            await withCheckedContinuation { waiting.append($0) }
        }
        try start(.sending)
        defer { work = nil }
        // It may have changed while the sheet asked him.
        try await askForwarding()
        for step in steps.filter({ $0.action == .remove }) + steps.filter({ $0.action != .remove }) {
            guard !Task.isCancelled else { break }
            try await send(step, at: now)
        }
    }

    /// Sends `step` and saves its result, with the time `now` gives. One that
    /// only sends what the row's notes offer keeps no comment as his own.
    func send(_ step: WorklogStep, at now: () -> Date) async throws {
        var restoreComment: (() throws -> Void)?
        if step.action == .add {
            // An account that is gone is for the add to say, on its row.
            let account = try? account(step.accountID)
            guard account.map({ mayAdd(timeOf: step.projectID, on: step.day, to: $0) }) != false else { return }
            let push = try push(of: step.id, on: step.day) ?? insertedPush(
                day: step.day, projectID: step.projectID, key: step.issueKey, accountID: step.accountID,
                isAgents: step.isAgents,
            )
            // In the tracker, or maybe, since the sheet: another add could make a second worklog.
            guard push.worklogID == nil, !push.isOutcomeUnknown else { return }
            push.markAdding(step)
            restoreComment = step.isCommentOffered ? nil : try keepComment(of: step)
            try save()
        } else {
            // It is about that worklog alone, which may be gone since the sheet, or another one's by now.
            guard let push = try push(of: step.id, on: step.day), push.worklogID == step.worklogID else { return }
            push.markChanging(seconds: step.action == .remove ? 0 : step.seconds, comment: step.comment)
            try save()
        }
        let result = await answer { try await carryOut(step) }
        // Read again, since he may have changed what the row was while the tracker answered.
        guard let push = try push(of: step.id, on: step.day) else { return }
        switch result {
        case let .success(worklogID?):
            push.record(step, worklogID: worklogID, at: now())
        case .success(nil):
            forget(push)
        case .failure(IssueTrackerError.notFound) where step.action != .add:
            // Gone in the tracker: nothing is left to change or remove.
            forget(push)
        case let .failure(error):
            push.fail(WorklogFailure(error), of: step.action)
            if !push.isOutcomeUnknown {
                try restoreComment?()
            }
        }
        try save()
    }

    /// Does what `step` says in its tracker, and gives the worklog's id, or `nil` once it is removed.
    private func carryOut(_ step: WorklogStep) async throws -> String? {
        let tracker = try tracker(for: account(step.accountID))
        switch step.action {
        case .add:
            return try await add(step, through: tracker).id
        case .update:
            let id = step.worklogID ?? ""
            _ = try await tracker.updateWorklog(id, on: step.issueKey, seconds: step.seconds, comment: step.comment)
            return id
        case .remove:
            try await tracker.removeWorklog(step.worklogID ?? "", from: step.issueKey)
            return nil
        }
    }

    /// Starts `next`, or throws ``WorklogSenderError/busy`` while other work
    /// runs, or while the sheet asks him for one that writes by itself. Each
    /// call makes its trackers afresh, so a refusal in one call is asked
    /// again in the next.
    func start(_ next: Work) throws {
        guard work == nil, ![.writing, .moving].contains(next) || !isAsking else { throw WorklogSenderError.busy }
        work = next
        made = [:]
    }

    private func tellIfFree() {
        if work == nil, !isAsking {
            onFree?()
        }
    }

    /// Saves what the trackers answered, see ``isSaving``.
    func save() throws {
        isSaving = true
        defer { isSaving = false }
        try context.save()
    }

    /// What `question` gave, or the error it threw.
    private func answer<Value: Sendable>(to question: () async throws -> Value) async -> Result<Value, any Error> {
        do {
            return try await .success(question())
        } catch {
            return .failure(error)
        }
    }

    /// What `question` gave, or the error it threw, or `nil` once one of
    /// `models` is gone from the store, as after he deleted an entry or
    /// removed the account while the tracker answered. Nothing may be read
    /// from it then, and that change is a moment to try again.
    func answer<Value: Sendable>(
        while models: [any PersistentModel], to question: () async throws -> Value,
    ) async -> Result<Value, any Error>? {
        let result = await answer(to: question)
        return models.allSatisfy { $0.modelContext != nil } ? result : nil
    }

    /// The tracker of `account`, made at most once in the call that runs,
    /// or the failure that making it threw the first time. Every call to a
    /// tracker takes it from here, so while it writes by itself, or moves tasks,
    /// none reaches one that others read, whatever a row says.
    func tracker(for account: TrackerAccount) throws -> any IssueTracking {
        guard work != .writing && work != .moving || !account.kind.isShared else {
            throw WorklogSenderError.needsHisClick
        }
        if let result = made[account.id] {
            return try result.get()
        }
        let result = Result { try tracker(account) }
        made[account.id] = result
        return try result.get()
    }
}
