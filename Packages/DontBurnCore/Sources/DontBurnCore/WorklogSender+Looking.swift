import Foundation
import SwiftData

// What the sender asks the trackers before a change goes out, so nothing is
// added twice, sent to an issue that is not there, or written over a change
// made by hand unseen.

extension WorklogSender {
    /// What a tracker holds of something that was sent.
    private enum Look {
        /// The worklog, and the step that is left for it, or `nil` for none or a failure.
        case held(WorklogStep?)
        /// Nothing, so it is not sent any longer.
        case gone
    }

    /// The step `part` of `row` takes, once its tracker told what it must, or
    /// `nil` when it takes none or failed, which its push then keeps. One he
    /// changed or removed in the tracker by hand takes none `byItself`: his
    /// click decides about that.
    func step(for part: TimeReview.Part, of row: TimeReview.Row, byItself: Bool = false) async -> WorklogStep? {
        guard let key = row.issue?.key else { return nil }
        var push = part.sent.push
        if let lost = push, lost.isOutcomeUnknown, let account = part.sent.account {
            guard let isThere = await find(lost, in: account, while: row.models) else { return nil }
            push = isThere ? lost : forget(lost)
        }
        if let sent = push, sent.worklogID != nil, let account = part.sent.account {
            switch await look(at: sent, in: account, for: part, of: row, byItself: byItself) {
            case let .held(step): return step
            case .gone: push = forget(sent)
            }
        }
        return await add(part, of: row, key: key, over: push, byItself: byItself)
    }

    /// Looks for the worklog of `lost`, an add whose answer was lost, and
    /// takes it as sent when `account`'s tracker holds it. Returns whether it
    /// is there, or `nil` when that is not known, which `lost` then keeps, or
    /// when one of `models` is gone meanwhile.
    func find(
        _ lost: WorklogPush, in account: TrackerAccount, while models: [any PersistentModel] = [],
    ) async -> Bool? {
        let (draft, key) = (lost.draft(in: timeZone), lost.issueKey)
        let accountID = account.id
        switch await answer(while: models + [lost, account], to: {
            // One that another row holds is not the lost one.
            let held = try held(on: key, in: account, at: draft.start)
            let found = try await tracker(for: account).worklog(matching: draft, on: key, besides: held)
            return try found.flatMap { try takes($0, from: draft.start, on: key, in: accountID) ? $0 : nil }
        }) {
        case let .success(found?):
            lost.adopt(found)
            return true
        case .success(nil): return false
        case let .failure(error):
            lost.fail(WorklogFailure(error))
            return nil
        case nil: return nil
        }
    }

    /// Reads the worklog `sent` keeps from `account`'s tracker, when `part`
    /// of `row` changes or removes it, and gives the step.
    private func look(
        at sent: WorklogPush, in account: TrackerAccount, for part: TimeReview.Part, of row: TimeReview.Row,
        byItself: Bool,
    ) async -> Look {
        let action: WorklogAction? = row.isLeftOut || part.seconds < 60 ? .remove
            : part.differs(from: sent) ? .update : nil
        guard let action else {
            sent.failure = nil
            return .held(nil)
        }
        let (id, key) = (sent.worklogID ?? "", sent.issueKey)
        switch await answer(while: row.models + [sent, account], to: {
            try await tracker(for: account).worklog(id, on: key)
        }) {
        case let .success(found):
            if isDone(action, of: part, with: found) {
                if let found {
                    sent.settle(as: found, for: part, of: row, byItself: byItself)
                } else {
                    forget(sent)
                }
                return .held(nil)
            }
            let isOwn = sent.isOwn(found)
            guard isOwn || !byItself else {
                sent.fail(.changedThere)
                return .held(nil)
            }
            guard let found else { return .gone }
            if isOwn {
                sent.holds(found)
            }
            return .held(WorklogStep(
                action, for: part, of: row, in: account, over: sent, trackerHas: isOwn ? nil : found,
                timeZone: timeZone, byItself: byItself,
            ))
        case let .failure(error):
            sent.fail(WorklogFailure(error))
            return .held(nil)
        case nil: return .held(nil)
        }
    }

    /// Whether the tracker is as `action` would leave it, as after a change
    /// whose answer was lost, or one he made there by hand too: `found` holds
    /// what `part` sends, or nothing is there for a removal. No step is left
    /// then, and nobody changed anything against his values.
    private func isDone(_ action: WorklogAction, of part: TimeReview.Part, with found: Worklog?) -> Bool {
        guard let found else { return action == .remove }
        return action == .update && found.seconds == part.seconds && found.comment == part.comment
    }

    /// The add of `part` of `row`, once the project's tracker knows `key`, or
    /// `nil` when it sends nothing, another tracker sends it, or the key is
    /// unknown or the lookup failed, which a push then keeps.
    private func add(
        _ part: TimeReview.Part, of row: TimeReview.Row, key: String, over push: WorklogPush?, byItself: Bool,
    ) async -> WorklogStep? {
        guard row.isSendable, part.seconds >= 60, row.isLinkedThroughProjectAccount,
              let account = row.project.trackerAccount, !byItself || !account.kind.isShared,
              mayAdd(timeOf: row.project.id, on: row.day, to: account)
        else { return nil }
        let models = row.models + [account] + (push.map { [$0] } ?? [])
        let failure: WorklogFailure
        switch await answer(while: models, to: { () -> Date? in
            let tracker = try tracker(for: account)
            return try await tracker.issue(for: key) == nil ? nil : freeStart(of: part, on: key, in: tracker)
        }) {
        case let .success(start?):
            return WorklogStep(
                .add, for: part, of: row, in: account, over: push, start: start, timeZone: timeZone,
                byItself: byItself,
            )
        case .success(nil): failure = .unknownIssue
        // A lookup that failed says nothing about the key.
        case let .failure(error): failure = WorklogFailure(error)
        case nil: return nil
        }
        let failed = push ?? insertedPush(
            day: row.day, projectID: row.project.id, key: key, accountID: account.id, isAgents: part.isAgents,
        )
        failed.trackerAccountID = account.id
        failed.fail(failure)
        return nil
    }

    /// When `part` starts in `tracker`: as here, unless time that is there
    /// from elsewhere has the same start and length. That time is no part of
    /// what goes, and a tracker that keeps a stretch once would only give it
    /// back, so `part` then starts at the first minute after it that is free.
    private func freeStart(
        of part: TimeReview.Part, on key: String, in tracker: any IssueTracking,
    ) async throws -> Date {
        guard part.sent.elsewhere > 0 else { return part.start }
        var start = part.start
        for _ in 0 ..< 5 {
            let draft = WorklogDraft(
                seconds: part.seconds, start: start, timeZone: timeZone, comment: part.comment, isAgents: part.isAgents,
            )
            guard try await tracker.worklog(matching: draft, on: key, besides: []) != nil else { return start }
            start += 60
        }
        return start
    }
}
