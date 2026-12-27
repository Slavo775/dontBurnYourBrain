import Foundation
import SwiftData

// How an add goes out, and which worklog there is the one it made.

extension WorklogSender {
    /// Adds the worklog of `step`, and gives it.
    ///
    /// A tracker that keeps a stretch once gives back the one it has. When
    /// that is another row's, as after its removal failed, this one starts a
    /// minute later, so neither row's removal takes the other's hours along.
    /// Each start is saved before it goes out, so after a lost answer the
    /// look for it is at the right minute.
    func add(_ step: WorklogStep, through tracker: any IssueTracking) async throws -> Worklog {
        // A tracker that gives the same worklog each time is not asked for ever.
        for minutes in 0 ..< 5 {
            let start = step.start.addingTimeInterval(Double(minutes) * 60)
            // Read each time, since the tracker took a while to answer.
            try push(of: step.id, on: step.day)?.sentStart = start
            try save()
            let made = try await tracker.addWorklog(WorklogDraft(
                seconds: step.seconds, start: start, timeZone: step.timeZone, comment: step.comment,
                isAgents: step.isAgents,
            ), to: step.issueKey)
            if try takes(made, from: start, on: step.issueKey, in: step.accountID) {
                return made
            }
        }
        throw IssueTrackerError.unexpectedResponse
    }

    /// Whether `worklog`, which starts at `start` on the issue `key` of the
    /// account `accountID`, is the one of an add, and not another row's.
    ///
    /// Another row holds it when it was there already and that row's starts
    /// in the same minute. Any other row that names it is behind the times:
    /// a tracker may give a number again once its worklog was removed there,
    /// so that row's is gone.
    func takes(_ worklog: Worklog, from start: Date, on key: String, in accountID: UUID) throws -> Bool {
        let id = Optional(worklog.id)
        let others = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.trackerAccountID == accountID && $0.issueKey == key && $0.worklogID == id
        }))
        guard !worklog.wasThere || !others.contains(where: { $0.startsInMinute(of: start) }) else { return false }
        others.forEach { $0.loseWorklog() }
        return true
    }

    /// The ids of the worklogs that rows hold on the issue `key` of
    /// `account`, so a look for a lost add at `start` takes none of them. A
    /// row that has none of its own yet is not among them.
    func held(on key: String, in account: TrackerAccount, at start: Date) throws -> Set<String> {
        let accountID = account.id
        let pushes = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.trackerAccountID == accountID && $0.issueKey == key && $0.worklogID != nil
        }))
        return Set(pushes.filter { !account.kind.givesWorklogIDsAgain || $0.startsInMinute(of: start) }
            .compactMap(\.worklogID))
    }
}

private extension TrackerKind {
    /// Whether it may give the id of a removed worklog to a new one. There a
    /// row that names an id holds it only while its start is the worklog's.
    var givesWorklogIDsAgain: Bool {
        self == .tasksApp
    }
}
