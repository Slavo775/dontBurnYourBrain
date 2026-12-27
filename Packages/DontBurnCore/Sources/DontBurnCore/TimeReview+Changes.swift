import Foundation
import SwiftData

// What the owner changes of a row: his number, his comment, whether it goes
// at all, and its issue. Each change is saved at once.

public extension TimeReview.Row {
    /// Keeps `time` as his own number for the tracker, in whole minutes from
    /// 0:00 to ``TimeReview/maximumTime``, and saves it.
    func keep(_ time: TimeInterval, in context: ModelContext) throws {
        try change(in: context) { $0.minutes = Int(TimeReview.held(time) / 60) }
    }

    /// Keeps `comment` as his comment for the tracker, as
    /// ``TimeReview/comment(typed:over:limit:)`` says over the notes the row
    /// offers, and saves it.
    func keep(comment: String, in context: ModelContext) throws {
        let own = TimeReview.comment(
            typed: comment, over: TimeReview.prefill(from: entries, push: sent.push, goesByItself: goesByItself),
            limit: account?.kind.commentLimit ?? TimeReview.commentLimit,
        )
        try change(in: context) { $0.comment = own }
    }

    /// Keeps whether he left the row out, and saves it.
    func keep(isLeftOut: Bool, in context: ModelContext) throws {
        try change(in: context) { $0.isLeftOut = isLeftOut }
    }

    /// Links the row's entries to `issue`, or to none with `nil`, as the
    /// entry sheet links an entry's issue, and carries his changes along. The
    /// same key as the row's changes nothing.
    ///
    /// Nothing changes for a row whose time is in the tracker, see
    /// ``TimeReviewError/inTracker``, unless it goes there by itself, see
    /// ``goesByItself``: then the app takes the time off the issue before. It
    /// never takes off what is there from elsewhere, so a row with such time
    /// keeps its issue, see ``TimeReviewError/thereFromElsewhere``. A failed
    /// send of the row is forgotten, since it named the issue before.
    ///
    /// Every entry is checked first, and nothing changes when one is refused:
    /// with ``EntryChangeError/runningBlock`` when it runs or its block runs,
    /// as ``EntryEditor/update(_:to:at:)`` refuses, or with an
    /// ``IssueLinkError`` when its project cannot link `issue`. An entry that
    /// crosses midnight is stored once, so it takes the issue on both days.
    ///
    /// When the project has no row on `issue` that day, his changes move with
    /// the row. When it has one, the two rows are one from then on, and the
    /// merged row starts fresh, as the owner asked: both rows lose his number
    /// and his left-out choice, so it goes with the rounded time and is sent.
    /// Both comments stay, the other row's first, then "; " and the moved
    /// row's, cut to ``TimeReview/commentLimit``. Accepted agent time moves
    /// too, see ``moveAccepted(to:in:)``.
    func relink(to issue: Issue?, in context: ModelContext, at now: Date) throws {
        guard issue?.key != self.issue?.key else { return }
        let pushes = [sent.push, sentAgents.push].compactMap(\.self)
        try checkRelinkable(with: pushes)
        try TimerEngine(context: context).settle(at: now)
        for entry in entries {
            guard !EntryEditor.isNoteOnly(entry) else { throw EntryChangeError.runningBlock }
            try issue?.checkLinkable(for: entry.project)
        }
        for entry in entries {
            try entry.link(fitting: issue)
        }
        let own = try stored(id, in: context)
        let other = try stored(TimeReview.RowID(projectID: project.id, issueKey: issue?.key), in: context)
        let merges = projectKeys.contains(issue?.key)
        let comments = [other?.comment, own?.comment].compactMap(\.self).filter { !$0.isEmpty }
        // With no row on `issue` that day, a change kept for it belongs to no
        // row, so it goes, and the moved row's changes take its place.
        if let other {
            context.delete(other)
        }
        if merges {
            if let own {
                context.delete(own)
            }
            if !comments.isEmpty {
                let merged = ReviewChange(day: day, projectID: project.id, issueKey: issue?.key)
                merged.comment = TimeReview.capped(comments.joined(separator: "; "))
                context.insert(merged)
            }
        } else {
            own?.issueKey = issue?.key
        }
        try moveAccepted(to: issue?.key, in: context)
        for push in pushes where !push.mayHoldWorklog {
            context.delete(push)
        }
        try context.save()
    }
}

extension TimeReview.Row {
    /// Throws a ``TimeReviewError`` when the tracker holds time of the row,
    /// by `pushes`, that can't follow it to another issue.
    private func checkRelinkable(with pushes: [WorklogPush]) throws(TimeReviewError) {
        guard !pushes.contains(where: { $0.elsewhereSeconds > 0 }) else { throw .thereFromElsewhere }
        guard goesByItself || !pushes.contains(where: \.mayHoldWorklog) else { throw .inTracker }
    }

    /// Applies `edit` to the row's stored change, made first when it has
    /// none, and saves it.
    func change(in context: ModelContext, _ edit: (ReviewChange) -> Void) throws {
        try edited(in: context, edit)
        try context.save()
    }

    /// Applies `edit` to the row's stored change, made first when it has
    /// none, and leaves the save to the caller.
    func edited(in context: ModelContext, _ edit: (ReviewChange) -> Void) throws {
        let change = try stored(id, in: context) ?? {
            let change = ReviewChange(day: day, projectID: project.id, issueKey: issue?.key)
            context.insert(change)
            return change
        }()
        edit(change)
    }

    /// The stored change of the row `id` on the row's day, or `nil` for none.
    private func stored(_ id: TimeReview.RowID, in context: ModelContext) throws -> ReviewChange? {
        let (day, projectID, key) = (day, id.projectID, id.issueKey)
        // ponytail: the first of several. Only sync can make a second one;
        // merge them when it arrives.
        return try context.fetch(FetchDescriptor<ReviewChange>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key
        })).first
    }
}
