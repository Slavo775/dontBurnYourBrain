import Foundation
import SwiftData

/// Where one row of the time review stands with its tracker, for the view.
public enum WorklogState: Equatable, Sendable {
    /// The time without an issue, which is never sent.
    case noIssue
    /// Left out, with nothing of it in the tracker.
    case leftOut
    /// 0:00 goes to the tracker, so nothing is sent.
    case nothingToSend
    /// Some of its entries name the issue through another account than the
    /// project's, so it is not sent.
    case otherAccount
    /// Goes to the tracker when the day is sent.
    case toSend
    /// In the tracker as it is here.
    case sent
    /// In the tracker, but his hours or comment changed since. The tracker
    /// has `trackerSeconds`, and sending updates it.
    case changed(trackerSeconds: Int)
    /// In the tracker, and left out since, or 0:00, so sending removes it.
    case toRemove
    /// The last try failed for this reason. Sending tries again.
    case failed(WorklogFailure)
    /// The account its worklog went to is gone, so nothing here can change it.
    case accountGone
}

/// What sending the day does with one row in its tracker.
public enum WorklogAction: Sendable {
    /// Adds its worklog.
    case add
    /// Changes its worklog's hours and comment.
    case update
    /// Removes its worklog.
    case remove
}

extension TimeReview {
    /// A project and its day's items by issue key, `nil` for none.
    typealias ProjectItems = (project: Project, items: [String?: [DayLog.Item]])

    /// Gives each of `pushes` that may hold a worklog, and each time he
    /// `accepted` from a proposal, a row with no items when it has none, so a
    /// worklog whose time is gone can still be removed, and accepted time
    /// shows. Only for a project whose rows show. Time accepted onto an own
    /// task, whose key is an identifier, stays in the app and gets no row,
    /// even once the task is gone or its project stops using own tasks: no
    /// tracker's key is one.
    ///
    /// ponytail: a project whose rows no longer show, as after its time
    /// stopped being tracked, hides its worklogs too. Show them when someone
    /// needs to remove one that way.
    static func addRows(
        for pushes: [WorklogPush], _ accepted: [AcceptedProposal],
        to byProject: inout [PersistentIdentifier: ProjectItems], in context: ModelContext,
        keepsTime: (TrackerAccount) -> Bool,
    ) throws {
        let keys = pushes.filter { $0.worklogID != nil || $0.isOutcomeUnknown }.map { ($0.projectID, $0.issueKey) }
            + accepted.filter { UUID(uuidString: $0.issueKey) == nil }.map { ($0.projectID, $0.issueKey) }
        guard !keys.isEmpty else { return }
        let projects = try context.fetch(FetchDescriptor<Project>())
        for (projectID, issueKey) in keys {
            guard let project = projects.first(where: { $0.id == projectID }),
                  isReviewed(project, keepsTime: keepsTime)
            else { continue }
            let key: String? = issueKey
            if byProject[project.persistentModelID]?.items[key] == nil {
                byProject[project.persistentModelID, default: (project, [:])].items[key] = []
            }
        }
    }

    /// The comment a row offers before he writes one: the notes of its
    /// work and meeting `entries`, as ``Swift/String/savedNote`` gives them,
    /// each one that is not empty once, in the order of the entries' starts,
    /// joined by "; ", cut to ``commentLimit``. A meeting's note, its
    /// calendar title or what he typed in its place, so goes to the tracker
    /// only as the comment he sees and can change before sending. Breaks
    /// give none. A row whose `push` holds a worklog, or may, offers none,
    /// so nothing sent turns changed when a note changes.
    ///
    /// ponytail: what he typed and the offer share one field and one stored
    /// comment, so an unsent row whose work entries have notes cannot be
    /// sent with an empty comment: emptying the field offers the notes
    /// again. Keep a "cleared" flag on ``SchemaV4/ReviewChange`` if he needs that.
    static func prefill(from entries: [TimeEntry], push: WorklogPush?) -> String {
        if let push, push.worklogID != nil || push.isOutcomeUnknown {
            return ""
        }
        var notes: [String] = []
        let noted = entries.filter { $0.kind == .work || $0.kind == .meeting }
        for entry in noted.sorted(by: { $0.start < $1.start }) {
            let note = entry.note.savedNote
            if !note.isEmpty, !notes.contains(note) {
                notes.append(note)
            }
        }
        return capped(notes.joined(separator: "; "))
    }

    /// `text` cut to `limit` UTF-16 code units, whole characters only.
    static func capped(_ text: String, to limit: Int = commentLimit) -> String {
        var count = 0
        return String(text.prefix { character in
            count += character.utf16.count
            return count <= limit
        })
    }
}

public extension TimeReview {
    /// How many rows of the day of `now` wait for their tracker: to add, to
    /// update, to remove, or failed. Read from `context` at `now`, as the review is.
    static func waitingCount(
        in context: ModelContext, now: Date, calendar: Calendar, keepsTime: (TrackerAccount) -> Bool,
    ) throws -> Int {
        try TimeReview(day: now, in: context, now: now, calendar: calendar, keepsTime: keepsTime)
            .rows.count { $0.pendingAction != nil }
    }

    /// Whether the review can show `workspace`'s rows, so its rounding step
    /// matters: by the rule of ``isOffered(in:keepsTime:)``, for its own projects.
    static func isOffered(for workspace: Workspace, keepsTime: (TrackerAccount) -> Bool) -> Bool {
        (workspace.projects ?? []).contains { isReviewed($0, keepsTime: keepsTime) }
    }
}

public extension TimeReview.Row {
    /// What sending the day does with the row, or `nil` for nothing.
    ///
    /// A row with no worklog is added when it is sendable, more than 0:00
    /// and linked through the project's account. One with a worklog is
    /// removed when it is left out or 0:00, updated when his hours or comment
    /// differ from what was sent, and left alone otherwise, all through the
    /// account it was sent with. An add with no answer is added again, once
    /// its worklog was looked for. Nothing for a row whose account is gone.
    var pendingAction: WorklogAction? {
        guard issue != nil else { return nil }
        if let push, push.worklogID != nil || push.isOutcomeUnknown {
            guard pushAccount != nil else { return nil }
            if isLeftOut || toTracker < 60 {
                return .remove
            }
            if push.isOutcomeUnknown {
                return .add
            }
            return differs(from: push) ? .update : nil
        }
        return isSendable && toTracker >= 60 && isLinkedThroughProjectAccount ? .add : nil
    }

    /// Where the row stands with its tracker. A failure shows while there is
    /// still something to do. An add that went out with no answer yet, and
    /// no reason kept, is still to send.
    var worklogState: WorklogState {
        guard issue != nil else { return .noIssue }
        if let push, push.worklogID != nil || push.isOutcomeUnknown {
            return sentState(push)
        }
        if isLeftOut {
            return .leftOut
        }
        if !isLinkedThroughProjectAccount {
            return .otherAccount
        }
        if toTracker < 60 {
            return .nothingToSend
        }
        return push?.failure.map(WorklogState.failed) ?? .toSend
    }
}

extension TimeReview.Row {
    /// Whether every entry of the row names its issue through the project's
    /// current tracker account. A link kept from an account the project had
    /// before is not enough.
    var isLinkedThroughProjectAccount: Bool {
        let account = project.trackerAccount?.id
        return account != nil && entries.allSatisfy { $0.issueLink?.trackerAccount?.id == account }
    }

    /// The kind of the tracker the row goes to: that of the account its
    /// worklog went to, or else of its project's.
    var trackerKind: TrackerKind? {
        (pushAccount ?? project.trackerAccount)?.kind
    }

    /// ``comment`` as its tracker keeps it, which the sheet shows and sending sends.
    var commentToSend: String {
        trackerKind?.worklogComment(comment) ?? comment
    }

    /// Whether his hours or comment differ from what `push` holds.
    func differs(from push: WorklogPush) -> Bool {
        Int(toTracker) != push.sentSeconds || commentToSend != push.sentComment
    }

    /// The state of a row whose `push` holds a worklog, or may.
    private func sentState(_ push: WorklogPush) -> WorklogState {
        guard pushAccount != nil else { return .accountGone }
        let action = pendingAction
        if let failure = push.failure, action != nil {
            return .failed(failure)
        }
        return switch action {
        case .remove: .toRemove
        case .update: .changed(trackerSeconds: push.sentSeconds)
        // An add with no reason kept is going out now, or a quit cut it off
        // before its answer: the next send looks for it before adding.
        case .add: .toSend
        case nil: .sent
        }
    }
}

extension WorklogPush {
    /// The one of `accounts` whose tracker holds its worklog, or may. None
    /// for a push that only keeps why a try failed, so its row goes to the
    /// project's tracker, whatever that is by now.
    func holder(among accounts: [TrackerAccount]) -> TrackerAccount? {
        worklogID != nil || isOutcomeUnknown ? accounts.first { $0.id == trackerAccountID } : nil
    }
}

/// Why a row of the time review was not changed.
public enum TimeReviewError: Error, Equatable, Sendable {
    /// The row's time is in its tracker, or may be, as a worklog the tracker
    /// cannot move to another issue. Removing the worklog comes first.
    case inTracker
}
