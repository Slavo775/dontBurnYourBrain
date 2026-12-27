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
        trackedSeconds = step.trackedSeconds
        sentAt = now
        isOutcomeUnknown = false
        failure = nil
    }

    /// Takes `found`, the worklog a lost add made, as sent.
    func adopt(_ found: Worklog) {
        worklogID = found.id
        sentSeconds = found.seconds
        sentComment = found.comment
        isOutcomeUnknown = false
        failure = nil
    }

    /// Keeps that `step`, an add, goes out now, so until its answer comes
    /// the tracker may hold its worklog.
    func markAdding(_ step: WorklogStep) {
        isOutcomeUnknown = true
        failure = nil
        trackerAccountID = step.accountID
        sentSeconds = step.seconds
        sentComment = step.comment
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

    /// Keeps `failure`. After an add, the outcome stays unknown, so the next
    /// try looks for the worklog first, unless `failure` proves none was made.
    func fail(_ failure: WorklogFailure, afterAdd: Bool = false) {
        self.failure = failure
        if afterAdd {
            isOutcomeUnknown = failure.mayHaveMadeWorklog
        }
    }
}

private extension WorklogFailure {
    /// Whether an add that failed so may have made its worklog all the same:
    /// no answer came, or one the app can't read, such as a `2xx` it can't
    /// decode or a `5xx`. Every other failure is a refusal, or nothing went out.
    var mayHaveMadeWorklog: Bool {
        self == .noAnswer || self == .unexpectedResponse
    }
}
