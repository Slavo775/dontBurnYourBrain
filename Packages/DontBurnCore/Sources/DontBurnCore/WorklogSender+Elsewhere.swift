import Foundation
import SwiftData

// Time that the tracker holds and this app did not send, as after he brought
// a file of hours in there, see ``SchemaV19/WorklogPush/elsewhereSeconds``.

extension WorklogSender {
    /// Of `time`, all there is on the issue `key` of the account `accountID`,
    /// what this app did not send, for no project.
    func fromElsewhere(
        _ time: [TaskPlace.Stretch], on key: String, in accountID: UUID,
    ) throws -> [TaskPlace.Stretch] {
        let sent = try Set(context.fetch(FetchDescriptor<WorklogPush>(
            predicate: #Predicate { $0.trackerAccountID == accountID && $0.issueKey == key },
        )).compactMap(\.worklogID))
        return time.filter { !sent.contains($0.id) }
    }

    /// Learns what became of every add to `account` whose answer was lost, of
    /// any project and day. Until then nobody knows which time there it is, and
    /// it would pass for time from elsewhere. One whose issue alone could not
    /// be read stays as it is.
    func settle(in account: TrackerAccount) async throws {
        let accountID = account.id
        for lost in try context.fetch(FetchDescriptor<WorklogPush>(
            predicate: #Predicate { $0.trackerAccountID == accountID && $0.isOutcomeUnknown },
        )) where lost.modelContext != nil {
            let isThere = await find(lost, in: account)
            if isThere == false {
                forget(lost)
            }
            try save()
            guard isThere == nil, lost.modelContext != nil else { continue }
            let failure = lost.failure ?? .noAnswer
            guard failure.isOfOneRow else { throw failure }
        }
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

    /// Whether an add got no answer on the issue of `push`. Its time there
    /// would count as from elsewhere until the next look for it.
    private func isLost(on push: WorklogPush) throws -> Bool {
        let (accountID, key) = (push.trackerAccountID, push.issueKey)
        return try context.fetchCount(FetchDescriptor<WorklogPush>(predicate: #Predicate {
            $0.trackerAccountID == accountID && $0.issueKey == key && $0.isOutcomeUnknown
        })) > 0
    }
}
