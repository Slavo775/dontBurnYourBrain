import Foundation
import Observation
import SwiftData

/// One thing sending the day does in a tracker, as the sheet lists it
/// before anything goes out.
public struct WorklogStep: Identifiable, Sendable {
    /// What it does.
    public let action: WorklogAction
    /// The row's day, project and issue key.
    public let day: Date
    /// The identifier of the row's project.
    public let projectID: UUID
    /// The issue's key.
    public let issueKey: String
    /// Whether it is the agents' part of the row, for a tracker that keeps
    /// it apart from his.
    public let isAgents: Bool
    /// The identifier of the account it goes to.
    public let accountID: UUID
    /// The kind of the account's tracker.
    public let trackerKind: TrackerKind
    /// The address of the account's site, such as `https://acme.atlassian.net`.
    public let site: String
    /// The seconds it sends, or for a removal the seconds that were sent.
    public let seconds: Int
    /// The comment it sends, or for a removal the comment that was sent.
    public let comment: String
    /// What the tracker holds now, read before the sheet, when it differs
    /// from what was sent, as after a change by hand in the tracker. His
    /// values win.
    public let trackerHas: Worklog?
    /// When the work started, for an add.
    let start: Date
    /// The time zone `start` is written in.
    let timeZone: TimeZone
    /// The row's tracked seconds, or 0 for the agents' part.
    let trackedSeconds: Int
    /// The worklog it changes or removes, `nil` for an add.
    let worklogID: String?

    /// What tells the steps of a day apart.
    public struct StepID: Hashable, Sendable {
        /// The row's project and issue key.
        public let row: TimeReview.RowID
        /// Whether it is the agents' part of the row.
        public let isAgents: Bool
    }

    /// The row, and which part of it.
    public var id: StepID {
        StepID(row: TimeReview.RowID(projectID: projectID, issueKey: issueKey), isAgents: isAgents)
    }
}

/// Why a sender did not start.
public enum WorklogSenderError: Error, Equatable, Sendable {
    /// It is getting the day ready or sending it already. The two never
    /// overlap, so a look for a lost add never runs while that add may still
    /// be going out.
    case busy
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
    }

    /// What it does now, or `nil` while it waits for him.
    public private(set) var work: Work?
    let context: ModelContext
    private let timeZone: TimeZone
    private let tracker: (TrackerAccount) throws -> any IssueTracking
    /// Each account's tracker, or why it could not be made, by the account's
    /// identifier, made afresh by each call, so one press of Send reads an
    /// account's sign-in once, not once per row, even after a refusal.
    @ObservationIgnored private var made: [UUID: Result<any IssueTracking, any Error>] = [:]

    /// A sender over `context` that writes starts in `timeZone` and reaches
    /// each account through `tracker`.
    public init(
        context: ModelContext, timeZone: TimeZone, tracker: @escaping (TrackerAccount) throws -> any IssueTracking,
    ) {
        self.context = context
        self.timeZone = timeZone
        self.tracker = tracker
    }

    /// The steps that sending `review`'s day takes, after asking the
    /// trackers what they must tell first. Sends no change.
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
        var steps: [WorklogStep] = []
        for row in review.rows {
            for part in row.parts where row.action(of: part) != nil {
                guard !Task.isCancelled else { return steps }
                if let key = row.issue?.key, let step = await step(for: part, of: row, key: key) {
                    steps.append(step)
                }
                try context.save()
            }
        }
        return steps
    }

    /// Sends `steps`, one at a time, and saves each result as it arrives,
    /// with the time `now` gives. Stops before the next step when the task
    /// is cancelled, and throws when a result cannot be saved, or
    /// ``WorklogSenderError/busy`` while it prepares or sends already.
    /// Removals go first, so an entry that got another project is gone from
    /// its old row before a tracker that keeps a stretch once gets it again.
    ///
    /// An add is skipped when its row holds a worklog by then, or may, as
    /// after an earlier send of the same steps. Before an add goes out, its
    /// row is saved as maybe sent, so a quit before the answer leaves an add
    /// that the next try looks for first, and its comment is kept as his
    /// own, so a comment the row offered from its entries' notes stays what
    /// was sent. A failure that proves nothing was made undoes both in the
    /// save of its result: the row's comment is as it was before, unless he
    /// changed it while the add was out.
    public func send(_ steps: [WorklogStep], at now: () -> Date) async throws {
        try start(.sending)
        defer { work = nil }
        for step in steps.filter({ $0.action == .remove }) + steps.filter({ $0.action != .remove }) {
            guard !Task.isCancelled else { break }
            let push = try push(of: step)
            var restoreComment: (() throws -> Void)?
            if step.action == .add {
                // In the tracker, or maybe, since the sheet: another add could make a second worklog.
                guard push.worklogID == nil, !push.isOutcomeUnknown else { continue }
                push.markAdding(step)
                restoreComment = try keepComment(of: step)
                try context.save()
            }
            do {
                let tracker = try tracker(for: account(step.accountID))
                switch step.action {
                case .add:
                    let made = try await add(step, through: tracker, as: push)
                    push.record(step, worklogID: made.id, at: now())
                case .update:
                    let id = step.worklogID ?? ""
                    _ = try await tracker.updateWorklog(
                        id, on: step.issueKey, seconds: step.seconds, comment: step.comment,
                    )
                    push.record(step, worklogID: id, at: now())
                case .remove:
                    try await tracker.removeWorklog(step.worklogID ?? "", from: step.issueKey)
                    context.delete(push)
                }
            } catch IssueTrackerError.notFound where step.action != .add {
                // Gone in the tracker: nothing is left to change or remove.
                context.delete(push)
            } catch {
                push.fail(WorklogFailure(error), afterAdd: step.action == .add)
                if !push.isOutcomeUnknown {
                    try restoreComment?()
                }
            }
            try context.save()
        }
    }

    /// Starts `next`, or throws ``WorklogSenderError/busy`` while other work
    /// runs. Each call makes its trackers afresh, so a refusal in one call is
    /// asked again in the next.
    private func start(_ next: Work) throws {
        guard work == nil else { throw WorklogSenderError.busy }
        work = next
        made = [:]
    }

    /// The tracker of `account`, made at most once in the call that runs,
    /// or the failure that making it threw the first time.
    private func tracker(for account: TrackerAccount) throws -> any IssueTracking {
        if let result = made[account.id] {
            return try result.get()
        }
        let result = Result { try tracker(account) }
        made[account.id] = result
        return try result.get()
    }

    // MARK: - Preparing

    /// The step `part` of `row` takes, once its tracker told what it must, or
    /// `nil` when it takes none or failed, which its push then keeps.
    private func step(for part: TimeReview.Part, of row: TimeReview.Row, key: String) async -> WorklogStep? {
        var push = part.sent.push
        if let lost = push, lost.isOutcomeUnknown, let account = part.sent.account {
            do {
                let held = try held(on: key, in: account, at: lost.sentStart)
                let found = try await tracker(for: account)
                    .worklog(matching: lost.draft(in: timeZone), on: key, besides: held)
                if let found, try takes(found, from: lost.sentStart, on: key, in: account.id) {
                    lost.adopt(found)
                } else {
                    context.delete(lost)
                    push = nil
                }
            } catch {
                lost.fail(WorklogFailure(error))
                return nil
            }
        }
        if let sent = push, let id = sent.worklogID, let account = part.sent.account {
            let action: WorklogAction? = row.isLeftOut || part.seconds < 60 ? .remove
                : part.differs(from: sent) ? .update : nil
            guard let action else {
                sent.failure = nil
                return nil
            }
            do {
                if let found = try await tracker(for: account).worklog(id, on: key) {
                    let differs = found.seconds != sent.sentSeconds || found.comment != sent.sentComment
                    return step(action, for: part, of: row, in: account, over: (sent, differs ? found : nil))
                }
                // Gone in the tracker: the row is not sent any longer.
                context.delete(sent)
                push = nil
            } catch {
                sent.fail(WorklogFailure(error))
                return nil
            }
        }
        return await addStep(for: part, of: row, key: key, push: push)
    }

    /// The add of `part` of `row`, once the project's tracker knows `key`, or
    /// `nil` when it sends nothing, or the key is unknown or the lookup
    /// failed, which a push then keeps.
    private func addStep(
        for part: TimeReview.Part, of row: TimeReview.Row, key: String, push: WorklogPush?,
    ) async -> WorklogStep? {
        guard row.isSendable, part.seconds >= 60, row.isLinkedThroughProjectAccount,
              let account = row.project.trackerAccount
        else { return nil }
        let failure: WorklogFailure
        do {
            if try await tracker(for: account).issue(for: key) != nil {
                return step(.add, for: part, of: row, in: account, over: (push, nil))
            }
            failure = .unknownIssue
        } catch {
            // A lookup that failed says nothing about the key.
            failure = WorklogFailure(error)
        }
        let failed = push ?? insertedPush(
            day: row.day, projectID: row.project.id, key: key, accountID: account.id, isAgents: part.isAgents,
        )
        failed.trackerAccountID = account.id
        failed.fail(failure)
        return nil
    }

    /// The step that does `action` for `part` of `row` in `account`, over
    /// what `earlier` says was sent, and what the tracker has now when it differs.
    private func step(
        _ action: WorklogAction, for part: TimeReview.Part, of row: TimeReview.Row, in account: TrackerAccount,
        over earlier: (push: WorklogPush?, trackerHas: Worklog?),
    ) -> WorklogStep {
        let sends = action != .remove
        return WorklogStep(
            action: action, day: row.day, projectID: row.project.id, issueKey: row.issue?.key ?? "",
            isAgents: part.isAgents, accountID: account.id, trackerKind: account.kind, site: account.baseAddress,
            seconds: sends ? part.seconds : earlier.push?.sentSeconds ?? 0,
            comment: sends ? part.comment : earlier.push?.sentComment ?? "", trackerHas: earlier.trackerHas,
            start: part.start, timeZone: timeZone, trackedSeconds: part.isAgents ? 0 : Int(row.time.tracked),
            worklogID: earlier.push?.worklogID,
        )
    }

    // MARK: - The store

    /// The push of `step`'s row, made when it has none yet.
    private func push(of step: WorklogStep) throws -> WorklogPush {
        let (day, projectID, key, isAgents) = (step.day, step.projectID, step.issueKey, step.isAgents)
        // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
        let found = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key && $0.isAgents == isAgents
        })).first
        return found ?? insertedPush(
            day: day, projectID: projectID, key: key, accountID: step.accountID, isAgents: isAgents,
        )
    }

    /// Keeps the comment `step` sends as the row's own, see
    /// ``TimeReview/Row/keep(comment:in:)``, and gives what puts the row
    /// back as it was, read again when it runs: its earlier comment, or no
    /// change when it had none and holds no minutes and is not left out
    /// since, else an empty comment. A comment he changed meanwhile stays.
    /// An empty one keeps nothing.
    private func keepComment(of step: WorklogStep) throws -> (() throws -> Void)? {
        guard !step.comment.isEmpty else { return nil }
        let found = try reviewChange(of: step)
        let change = found ?? ReviewChange(day: step.day, projectID: step.projectID, issueKey: step.issueKey)
        let earlier = found?.comment
        if found == nil {
            context.insert(change)
        }
        change.comment = step.comment
        return { [self] in
            guard let change = try reviewChange(of: step), change.comment == step.comment else { return }
            if let earlier {
                change.comment = earlier
            } else if change.minutes == nil, !change.isLeftOut {
                context.delete(change)
            } else {
                change.comment = ""
            }
        }
    }

    /// The stored change of the row `step` is for, or `nil` for none.
    private func reviewChange(of step: WorklogStep) throws -> ReviewChange? {
        let (day, projectID, key) = (step.day, step.projectID, Optional(step.issueKey))
        // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
        return try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key
        })).first
    }

    private func insertedPush(
        day: Date, projectID: UUID, key: String, accountID: UUID, isAgents: Bool,
    ) -> WorklogPush {
        let push = WorklogPush(
            day: day, projectID: projectID, issueKey: key, trackerAccountID: accountID, isAgents: isAgents,
        )
        context.insert(push)
        return push
    }

    /// The account `id`. Throws ``TrackerAccountError/signInMissing`` when it is gone.
    private func account(_ id: UUID) throws -> TrackerAccount {
        let accounts = try context.fetch(FetchDescriptor<TrackerAccount>(predicate: #Predicate { $0.id == id }))
        guard let account = accounts.first else { throw TrackerAccountError.signInMissing }
        return account
    }
}
