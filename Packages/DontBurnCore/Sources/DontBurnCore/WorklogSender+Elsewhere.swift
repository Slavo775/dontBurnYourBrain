import Foundation
import SwiftData

// Time that the tracker holds and this app did not write, as after he brought
// a file of hours in there, see ``SchemaV19/WorklogPush/elsewhereSeconds``.

extension WorklogSender {
    /// Of `time`, all there is on the issue `key` of the account `accountID`,
    /// what this app did not write, for no project.
    func fromElsewhere(
        _ time: [TaskPlace.Stretch], on key: String, in accountID: UUID,
    ) throws -> [TaskPlace.Stretch] {
        let sent = try context.fetch(FetchDescriptor<WorklogPush>(
            predicate: #Predicate { $0.trackerAccountID == accountID && $0.issueKey == key },
        ))
        let copied = try context.fetch(FetchDescriptor<TimeCopy>(
            predicate: #Predicate { $0.trackerAccountID == accountID && $0.issueKey == key },
        ))
        let own = Set((sent.map(\.worklogID) + copied.map(\.worklogID)).compactMap(\.self))
        return time.filter { !own.contains($0.id) }
    }

    /// Learns what became of every add to `account` whose answer was lost, a
    /// row's or a copy's, of any project and day. Until then nobody knows
    /// which time there it is, and it would pass for time from elsewhere. One
    /// whose issue alone could not be read stays as it is.
    func settle(in account: TrackerAccount) async throws {
        let accountID = account.id
        for lost in try context.fetch(FetchDescriptor<WorklogPush>(
            predicate: #Predicate { $0.trackerAccountID == accountID && $0.isOutcomeUnknown },
        )) where lost.modelContext != nil {
            _ = try await settle(lost, in: account)
        }
        for copy in try context.fetch(FetchDescriptor<TimeCopy>(
            predicate: #Predicate { $0.trackerAccountID == accountID && $0.isOutcomeUnknown },
        )) where copy.modelContext != nil {
            let isKnown = try await settle(copy, in: account)
            if isKnown, copy.worklogID == nil {
                context.delete(copy)
            }
            try save()
            guard !isKnown, copy.modelContext != nil else { continue }
            try goOn(after: copy.failure)
        }
    }

    /// Learns what became of `lost`, an add to `account` whose answer was
    /// lost, and forgets it when it is not there. Returns whether that is
    /// known now, or `lost` is gone. If not, `lost` keeps why, and a reason
    /// that is not about its issue alone is thrown as ``WorklogFailure``.
    func settle(_ lost: WorklogPush, in account: TrackerAccount) async throws -> Bool {
        let isThere = await find(lost, in: account)
        if isThere == false {
            forget(lost)
        }
        try save()
        guard isThere == nil, lost.modelContext != nil else { return true }
        try goOn(after: lost.failure)
        return false
    }

    /// Throws `failure`, why nothing is known of a lost add, unless it is about its issue alone.
    private func goOn(after failure: WorklogFailure?) throws(WorklogFailure) {
        let failure = failure ?? .noAnswer
        guard failure.isOfOneRow else { throw failure }
    }

    /// Asks how much of what came from elsewhere is still there, for what
    /// `review`'s day has of it, and keeps the smaller number. He may have
    /// removed it there to give the time here another issue, and time he
    /// tracks on the first one later has to go. Returns whether anything is less.
    ///
    /// It asks only where that can matter: for a row that has something to
    /// do, and for one with less time here than there. No answer changes nothing.
    func recount(_ review: TimeReview) async throws -> Bool {
        let day = review.day
        var isLess = false
        for push in try context.fetch(FetchDescriptor<WorklogPush>(
            predicate: #Predicate { $0.day == day && $0.elsewhereSeconds > 0 },
        )) where push.modelContext != nil {
            let row = review.rows.first { $0.project.id == push.projectID && $0.issue?.key == push.issueKey }
            let part = row?.parts.first { $0.isAgents == push.isAgents }
            if let row, let part, row.action(of: part) == nil, part.whole >= push.elsewhereSeconds {
                continue
            }
            guard let account = try? account(push.trackerAccountID), try !isLost(on: push) else { continue }
            let (key, name) = (push.issueKey, day.formatted(EntryExport.dayFormat(timeZone)))
            let time: [TaskPlace.Stretch]
            switch await answer(while: [push, account], to: { try await tracker(for: account).time(on: key) }) {
            case let .success(all): time = try fromElsewhere(all, on: key, in: account.id)
            // The others would only fail after it.
            case let .failure(error) where !WorklogFailure(error).isOfOneRow: return isLess
            case .failure, nil: continue
            }
            let left = time.filter { $0.day == name && $0.isAgents == push.isAgents }.reduce(0) { $0 + $1.seconds }
            guard left < push.elsewhereSeconds else { continue }
            push.elsewhereSeconds = left
            isLess = true
            // Without time here there is no row, and nothing left to keep.
            if row == nil, left == 0, !push.mayHoldWorklog, push.failure == nil {
                context.delete(push)
            }
            try save()
        }
        return isLess
    }

    /// Whether an add got no answer on the issue of `push`, or a copy's of
    /// that day, which may be there. Its time would count as from elsewhere
    /// until the next look for it.
    private func isLost(on push: WorklogPush) throws -> Bool {
        let (accountID, key, day) = (push.trackerAccountID, push.issueKey, push.day)
        return try context.fetchCount(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.trackerAccountID == accountID && $0.issueKey == key && $0.isOutcomeUnknown
        })) > 0 || context.fetchCount(FetchDescriptor<TimeCopy>(predicate: #Predicate {
            $0.trackerAccountID == accountID && $0.day == day && $0.isOutcomeUnknown
        })) > 0
    }
}
