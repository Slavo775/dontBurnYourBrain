import Foundation

// What the sender keeps of a row's worklog as it goes out, and as its answer comes.

extension WorklogPush {
    /// Whether the tracker holds its worklog, or may, as after an add whose
    /// answer was lost. One that only keeps why a try failed holds none.
    var mayHoldWorklog: Bool {
        worklogID != nil || isOutcomeUnknown
    }

    /// What the add whose outcome is unknown sent, to look for it.
    func draft(in timeZone: TimeZone) -> WorklogDraft {
        WorklogDraft(
            seconds: sentSeconds, start: sentStart, timeZone: timeZone, comment: sentComment, isAgents: isAgents,
        )
    }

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

    /// Takes `found`, the worklog a lost add made, as sent.
    func adopt(_ found: Worklog) {
        worklogID = found.id
        holds(found)
        isOutcomeUnknown = false
        failure = nil
    }

    /// Keeps that the worklog has the values of `found` now.
    func holds(_ found: Worklog) {
        sentSeconds = found.seconds
        sentComment = found.comment
        (triedSeconds, triedComment) = (nil, nil)
    }

    /// Whether the app itself left the tracker with `found`, or with nothing:
    /// by what it last sent, or by a change whose answer was lost.
    func isOwn(_ found: Worklog?) -> Bool {
        guard let found else { return triedSeconds == 0 }
        return (found.seconds, found.comment) == (sentSeconds, sentComment)
            || (found.seconds, found.comment) == (triedSeconds ?? 0, triedComment ?? "")
    }

    /// Keeps that the tracker has `found`, just what `part` of `row` sends.
    func settle(as found: Worklog, for part: TimeReview.Part, of row: TimeReview.Row, byItself: Bool) {
        adopt(found)
        isCommentOffered = row.isCommentOffered && (byItself || isCommentOffered)
        trackedSeconds = part.isAgents ? 0 : Int(row.time.tracked)
    }

    /// Keeps that `step`, an add, goes out now, so until its answer comes
    /// the tracker may hold its worklog.
    func markAdding(_ step: WorklogStep) {
        isOutcomeUnknown = true
        failure = nil
        trackerAccountID = step.accountID
        sentSeconds = step.seconds
        sentComment = step.comment
        isCommentOffered = step.isCommentOffered
        sentStart = step.start
        trackedSeconds = step.trackedSeconds
    }

    /// Whether its worklog starts in the same minute as `start`, as a tracker
    /// that keeps no seconds has it.
    func startsInMinute(of start: Date) -> Bool {
        (sentStart.timeIntervalSince1970 / 60).rounded(.down) == (start.timeIntervalSince1970 / 60).rounded(.down)
    }

    /// Keeps that its worklog is gone in the tracker, which gave the number of it to another one.
    func loseWorklog() {
        worklogID = "gone"
    }

    /// Keeps that `step`, a change or a removal, goes out now, so until its
    /// answer comes the tracker may hold these values instead.
    func markChanging(_ step: WorklogStep) {
        triedSeconds = step.action == .remove ? 0 : step.seconds
        triedComment = step.comment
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

    /// Keeps `failure`, of `action` when that went out. What it sent may be
    /// there all the same, so the next try looks first, unless `failure`
    /// proves that it is not.
    func fail(_ failure: WorklogFailure, of action: WorklogAction? = nil) {
        self.failure = failure
        guard action != nil, !failure.mayHaveReachedTracker else { return }
        isOutcomeUnknown = false
        (triedSeconds, triedComment) = (nil, nil)
    }
}

private extension WorklogFailure {
    /// Whether what failed so may have been done all the same: no answer
    /// came, or one the app can't read, such as a `2xx` it can't decode or a
    /// `5xx`. Every other failure is a refusal, or nothing went out.
    var mayHaveReachedTracker: Bool {
        self == .noAnswer || self == .unexpectedResponse
    }
}
