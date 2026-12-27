import Foundation
import SwiftData

// How an add goes out, and which worklog there is the one it made.

extension WorklogSender {
    /// Adds the worklog of `step`, and gives it.
    func add(_ step: WorklogStep, through tracker: any IssueTracking) async throws -> Worklog {
        let (draft, key) = (WorklogDraft(
            seconds: step.seconds, start: step.start, timeZone: step.timeZone, comment: step.comment,
            isAgents: step.isAgents,
        ), step.issueKey)
        return try await addApart(draft, in: step.accountID, keeping: { start in
            // Read each time, since the tracker took a while to answer.
            try push(of: step.id, on: step.day)?.sentStart = start
        }, by: { draft in
            try await CopiedWorklog(issueKey: key, worklog: tracker.addWorklog(draft, to: key))
        }).worklog
    }

    /// Adds `draft` to the account `accountID` as `add` does it, and gives what that made.
    ///
    /// A tracker that keeps a stretch once gives back the one it has. When
    /// that is another row's or copy's, as after its removal failed, this one
    /// starts a minute later, so neither's removal takes the other's hours
    /// along. `keep` gets each start, which is saved before it goes out, so
    /// after a lost answer the look for it is at the right minute.
    func addApart(
        _ draft: WorklogDraft, in accountID: UUID, keeping keep: (Date) throws -> Void,
        by add: (WorklogDraft) async throws -> CopiedWorklog,
    ) async throws -> CopiedWorklog {
        // A tracker that gives the same worklog each time is not asked for ever.
        for minutes in 0 ..< 5 {
            let start = draft.start.addingTimeInterval(Double(minutes) * 60)
            try keep(start)
            try save()
            let made = try await add(WorklogDraft(
                seconds: draft.seconds, start: start, timeZone: draft.timeZone, comment: draft.comment,
                isAgents: draft.isAgents,
            ))
            if try takes(made.worklog, from: start, on: made.issueKey, in: accountID) {
                return made
            }
        }
        throw IssueTrackerError.unexpectedResponse
    }

    /// Whether `worklog`, which starts at `start` on the issue `key` of the
    /// account `accountID`, is the one of an add, and not another row's or copy's.
    ///
    /// Another one holds it when it was there already and that one's starts
    /// in the same minute. Any other that names it is behind the times: a
    /// tracker may give a number again once its worklog was removed there, so
    /// that one's is gone.
    func takes(_ worklog: Worklog, from start: Date, on key: String, in accountID: UUID) throws -> Bool {
        let id = Optional(worklog.id)
        let pushes = try context.fetch(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.trackerAccountID == accountID && $0.issueKey == key && $0.worklogID == id
        }))
        let copies = try context.fetch(FetchDescriptor<TimeCopy>(predicate: #Predicate {
            $0.trackerAccountID == accountID && $0.issueKey == key && $0.worklogID == id
        }))
        let others: [any SentWorklog] = pushes + copies
        guard !worklog.wasThere || !others.contains(where: { $0.startsInMinute(of: start) }) else { return false }
        others.forEach { $0.loseWorklog() }
        return true
    }

    /// The ids of the worklogs that rows hold on the issue `key` of
    /// `account`, so a look for a lost add at `start` takes none of them. A
    /// row that has none of its own yet is not among them. What a copy holds
    /// is told apart by ``takes(_:from:on:in:)``.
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
