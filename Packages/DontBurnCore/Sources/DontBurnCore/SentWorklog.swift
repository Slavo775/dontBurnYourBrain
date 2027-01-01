import Foundation
import SwiftData

/// Some time that was sent as one worklog, or tried to be, and what became of
/// it: a row's to its tracker, see ``WorklogPush``, or a project's to a
/// second one, see ``TimeCopy``.
protocol SentWorklog: PersistentModel {
    /// Whether it is agents' time, which the tracker keeps apart from the owner's.
    var isAgents: Bool { get }
    /// The tracker's id of the worklog, or `nil` while the tracker holds none the app knows of.
    var worklogID: String? { get set }
    /// The seconds the worklog holds, as far as the app knows, or that an add
    /// whose outcome is unknown sent.
    var sentSeconds: Int { get set }
    /// The comment that goes with ``sentSeconds``.
    var sentComment: String { get set }
    /// The start the worklog was sent with.
    var sentStart: Date { get set }
    /// The seconds of a change whose answer did not come, 0 for a removal, or `nil` for no such change.
    var triedSeconds: Int? { get set }
    /// The comment that went with ``triedSeconds``.
    var triedComment: String? { get set }
    /// Whether an add went out and no answer the app could read came.
    var isOutcomeUnknown: Bool { get set }
    /// Why the last try failed, or `nil` when it did not.
    var failure: WorklogFailure? { get set }
}

extension WorklogPush: SentWorklog {}
extension TimeCopy: SentWorklog {}

extension SentWorklog {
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

    /// Whether its worklog starts in the same minute as `start`, as a tracker
    /// that keeps no seconds has it.
    func startsInMinute(of start: Date) -> Bool {
        (sentStart.timeIntervalSince1970 / 60).rounded(.down) == (start.timeIntervalSince1970 / 60).rounded(.down)
    }

    /// Keeps that its worklog is gone in the tracker, which gave the number of it to another one.
    func loseWorklog() {
        worklogID = "gone"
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

    /// Keeps that an add of these values goes out now, so until its answer
    /// comes the tracker may hold its worklog.
    func markAdding(seconds: Int, comment: String, start: Date) {
        isOutcomeUnknown = true
        failure = nil
        sentSeconds = seconds
        sentComment = comment
        sentStart = start
    }

    /// Keeps that a change to these values goes out now, with 0 seconds for a
    /// removal, so until its answer comes the tracker may hold them instead.
    func markChanging(seconds: Int, comment: String) {
        triedSeconds = seconds
        triedComment = comment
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
