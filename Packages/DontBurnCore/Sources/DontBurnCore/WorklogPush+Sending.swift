import Foundation

// What the sender keeps of a row's worklog as it goes out, and as its answer
// comes, beside what every worklog keeps, see ``SentWorklog``.

extension WorklogPush {
    /// Keeps that the tracker holds `worklogID` with `step`'s values, sent at `now`.
    func record(_ step: WorklogStep, worklogID: String, at now: Date) {
        self.worklogID = worklogID
        trackerAccountID = step.accountID
        sentSeconds = step.seconds
        sentComment = step.comment
        isCommentOffered = step.isCommentOffered
        trackedSeconds = step.trackedSeconds
        sentAt = now
        isOutcomeUnknown = false
        (triedSeconds, triedComment) = (nil, nil)
        failure = nil
    }

    /// Keeps that the tracker has `found`, just what `part` of `row` sends.
    func settle(as found: Worklog, for part: TimeReview.Part, of row: TimeReview.Row, byItself: Bool) {
        adopt(found)
        isCommentOffered = row.isCommentOffered && (byItself || isCommentOffered)
        trackedSeconds = part.isAgents ? 0 : Int(row.time.tracked)
    }

    /// Keeps that `step`, an add, goes out now, see ``SentWorklog/markAdding(seconds:comment:start:)``.
    func markAdding(_ step: WorklogStep) {
        markAdding(seconds: step.seconds, comment: step.comment, start: step.start)
        trackerAccountID = step.accountID
        isCommentOffered = step.isCommentOffered
        trackedSeconds = step.trackedSeconds
    }

    /// Forgets the worklog, and nothing of what is there from elsewhere.
    func clear() {
        worklogID = nil
        isOutcomeUnknown = false
        (triedSeconds, triedComment) = (nil, nil)
        failure = nil
        sentSeconds = 0
        sentComment = ""
        isCommentOffered = false
    }
}
