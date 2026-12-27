import Foundation
import SwiftData

public extension WorklogSender {
    /// Brings what goes by itself up to date without the sheet, see
    /// ``TimeReview/Row/goesByItself``: the rows of `days`, in their order,
    /// from the day `since` on, with the time `now` gives.
    ///
    /// An entry counts once it ended, so what came before a break is there
    /// when the break begins. What he typed goes as he typed it, a row he
    /// left out is taken back, and one he changed or removed in the tracker
    /// by hand is left as it is, with ``WorklogFailure/changedThere``. A
    /// failure stays on its row, and one that is not about that row alone,
    /// such as an app that is gone, ends the call, since the others would
    /// only fail after it.
    ///
    /// Each worklog is worked out from the store as it is then, since the one
    /// before took a while, and stands on its own, so a cut in the middle
    /// loses nothing. Throws when a result cannot be saved, or
    /// ``WorklogSenderError/busy`` while it does something else or the sheet
    /// asks him, and once he sends something himself, which goes first.
    func write(_ days: [Date], since: Date, calendar: Calendar, at now: () -> Date) async throws {
        try start(.writing)
        defer { work = nil }
        for day in days {
            // Reads a day at a time, so two weeks of them never hold up the window.
            await Task.yield()
            var tried: Set<WorklogStep.StepID> = []
            while !Task.isCancelled {
                guard !isWaitedFor else { throw WorklogSenderError.busy }
                let review = try TimeReview(
                    day: day, in: context, now: now(), calendar: calendar, writesSince: since, isFinished: true,
                    keepsTime: { $0.kind.capabilities.contains(.keepTime) },
                )
                guard let (row, part) = review.nextToWrite(after: tried) else { break }
                let id = WorklogStep.StepID(row: row.id, isAgents: part.isAgents)
                let isOver = row.isGone && !review.running.contains(row.id)
                tried.insert(id)
                if let step = await step(for: part, of: row, byItself: true) {
                    try await send(step, at: now)
                }
                let push = try push(of: id, on: day)
                if isOver, push == nil {
                    try forgetNumber(of: id.row, on: day)
                }
                try save()
                if let failure = push?.failure, !failure.isOfOneRow {
                    return
                }
            }
        }
    }
}

private extension TimeReview {
    /// The first part of a row that is to be written by itself and was not
    /// `tried`, one to remove before any other, as in ``WorklogSender/send(_:at:)``.
    func nextToWrite(after tried: Set<WorklogStep.StepID>) -> (row: Row, part: Part)? {
        let left: [(row: Row, part: Part)] = rows.filter(\.goesByItself).flatMap { row in
            row.parts.filter { part in
                row.action(of: part) != nil && !tried.contains(.init(row: row.id, isAgents: part.isAgents))
            }.map { (row, $0) }
        }
        return left.first(where: { $0.row.action(of: $0.part) == .remove }) ?? left.first
    }
}

private extension WorklogFailure {
    /// Whether it says something of its own row alone, so another row may
    /// still go: a file that can't be read may be that task's only.
    var isOfOneRow: Bool {
        switch self {
        case .unknownIssue, .changedThere, .noPermission, .appIsBroken, .unexpectedResponse: true
        default: false
        }
    }
}
