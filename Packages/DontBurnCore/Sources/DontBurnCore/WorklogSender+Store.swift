import Foundation
import SwiftData

// What the sender keeps in the store of the rows it sends, and reads back.

extension WorklogSender {
    /// What was sent of the part `id` of a row on `day`, or `nil` when nothing was tried.
    func push(of id: WorklogStep.StepID, on day: Date) throws -> WorklogPush? {
        let (projectID, key, isAgents) = (id.row.projectID, id.row.issueKey ?? "", id.isAgents)
        // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
        return try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key && $0.isAgents == isAgents
        })).first
    }

    /// Keeps the comment `step` sends as the row's own, see
    /// ``TimeReview/Row/keep(comment:in:)``, and gives what puts the row
    /// back as it was, read again when it runs: its earlier comment, or no
    /// change when it had none and holds no minutes and is not left out
    /// since, else an empty comment. A comment he changed meanwhile stays.
    /// An empty one keeps nothing.
    func keepComment(of step: WorklogStep) throws -> (() throws -> Void)? {
        guard !step.comment.isEmpty else { return nil }
        let found = try reviewChange(of: step.id.row, on: step.day)
        let change = found ?? ReviewChange(day: step.day, projectID: step.projectID, issueKey: step.issueKey)
        let earlier = found?.comment
        if found == nil {
            context.insert(change)
        }
        change.comment = step.comment
        return { [self] in
            guard let change = try reviewChange(of: step.id.row, on: step.day), change.comment == step.comment
            else { return }
            if let earlier {
                change.comment = earlier
            } else if change.minutes == nil, !change.isLeftOut {
                context.delete(change)
            } else {
                change.comment = ""
            }
        }
    }

    /// Forgets the worklog of `push`, which the tracker holds no longer, and
    /// gives what is left of it: `nil`, or the record of what is there from elsewhere.
    @discardableResult
    func forget(_ push: WorklogPush) -> WorklogPush? {
        guard push.elsewhereSeconds > 0 else {
            context.delete(push)
            return nil
        }
        push.clear()
        return push
    }

    /// Forgets what is kept of the row of `id` on `day`, whose time is gone,
    /// once its tracker holds nothing of it that was sent, also the number he
    /// typed, so it does not stand for what he tracks on the issue later that
    /// day. What is there from elsewhere is still there, and stays kept.
    func forgetOver(_ id: WorklogStep.StepID, on day: Date) throws {
        let push = try push(of: id, on: day)
        guard push?.mayHoldWorklog != true, push?.failure == nil else { return }
        if let push {
            forget(push)
        }
        try reviewChange(of: id.row, on: day)?.minutes = nil
    }

    /// The stored change of `row` on `day`, or `nil` for none.
    private func reviewChange(of row: TimeReview.RowID, on day: Date) throws -> ReviewChange? {
        let (projectID, key) = (row.projectID, row.issueKey)
        // ponytail: the first of several. Only sync can make a second one; merge them when it arrives.
        return try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key
        })).first
    }

    func insertedPush(
        day: Date, projectID: UUID, key: String, accountID: UUID, isAgents: Bool,
    ) -> WorklogPush {
        let push = WorklogPush(
            day: day, projectID: projectID, issueKey: key, trackerAccountID: accountID, isAgents: isAgents,
        )
        context.insert(push)
        return push
    }

    /// The account `id`. Throws ``TrackerAccountError/signInMissing`` when it is gone.
    func account(_ id: UUID) throws -> TrackerAccount {
        let accounts = try context.fetch(FetchDescriptor<TrackerAccount>(predicate: #Predicate { $0.id == id }))
        guard let account = accounts.first else { throw TrackerAccountError.signInMissing }
        return account
    }
}
