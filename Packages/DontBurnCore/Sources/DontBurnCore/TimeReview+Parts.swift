import Foundation

// What of a row goes to its tracker. Most trackers keep one worklog for the
// whole row. One that keeps agents' time apart gets up to two: the owner's
// tracked time, and the agent time he accepted from a proposal.

extension TimeReview {
    /// What was sent of a row, or of a part of it, and where to.
    struct Sent {
        /// The record of it, or `nil` when nothing was tried.
        var push: WorklogPush?
        /// The account whose tracker holds it, or may, or `nil` when that is
        /// gone. None for a try that failed, which is nowhere, so the row
        /// goes to its project's tracker, whatever that is by now.
        var account: TrackerAccount?

        /// Nothing was tried.
        init() {}

        /// What `push` keeps, which went to one of `accounts`.
        init(_ push: WorklogPush?, among accounts: [TrackerAccount]) {
            self.push = push
            account = mayHoldWorklog ? accounts.first { $0.id == push?.trackerAccountID } : nil
        }

        /// The seconds the tracker holds in worklogs this app did not send,
        /// see ``SchemaV19/WorklogPush/elsewhereSeconds``.
        var elsewhere: Int {
            push?.elsewhereSeconds ?? 0
        }

        /// The seconds the tracker holds, as far as the app knows: what was
        /// sent, and what is there from elsewhere.
        var seconds: Int {
            (mayHoldWorklog ? push?.sentSeconds ?? 0 : 0) + elsewhere
        }

        /// Whether the tracker holds it, or may, see ``WorklogPush/mayHoldWorklog``.
        var mayHoldWorklog: Bool {
            push?.mayHoldWorklog == true
        }
    }

    /// One worklog of a row: the whole row, or the owner's part of it or the
    /// agents', for a tracker that keeps them apart.
    struct Part {
        /// Whether it is the agents' part.
        let isAgents: Bool
        /// The seconds of it here.
        let whole: Int
        /// The comment that goes with them, as the tracker keeps it.
        let comment: String
        /// When it started.
        let start: Date
        /// What was sent of it.
        let sent: Sent

        /// The seconds that go to the tracker: what is not there from elsewhere.
        var seconds: Int {
            max(0, whole - sent.elsewhere)
        }

        /// Whether its hours or comment differ from what `push` holds, or
        /// may, as after a change whose answer was lost.
        func differs(from push: WorklogPush) -> Bool {
            push.triedSeconds != nil || seconds != push.sentSeconds || comment != push.sentComment
        }
    }
}

extension TimeReview.Row {
    /// The account the row goes to: the one something of it went to, or else its project's.
    var account: TrackerAccount? {
        sent.account ?? sentAgents.account ?? project.trackerAccount
    }

    /// The worklogs the row goes out as, each that has time or that the
    /// tracker may hold already.
    ///
    /// Where agents' time is kept apart, what he accepted is theirs and the
    /// rest is his. A number he typed changes his part, and theirs stays. A
    /// smaller number than theirs leaves him nothing, and theirs is the
    /// number. His comment goes with his part, or with theirs when it is the
    /// only one. Of each part goes what is not there from elsewhere.
    var parts: [TimeReview.Part] {
        let (total, comment) = (Int(toTracker), account?.kind.worklogComment(comment) ?? comment)
        guard account?.kind.capabilities.contains(.keepAgentTime) == true else {
            return [TimeReview.Part(isAgents: false, whole: total, comment: comment, start: start, sent: sent)]
        }
        // With no time left at all, each part goes with what was sent of it, unless the row goes by itself.
        let accepted = isGone && !goesByItself ? sentAgents.seconds : Int(proposed ?? 0)
        let agents = min(accepted, total)
        let isAgentsAlone = total - agents < 60
        return [
            TimeReview.Part(
                isAgents: false, whole: total - agents, comment: isAgentsAlone ? "" : comment, start: start,
                sent: sent,
            ),
            TimeReview.Part(
                isAgents: true, whole: agents, comment: isAgentsAlone ? comment : "", start: agentStart,
                sent: sentAgents,
            ),
        ].filter { $0.seconds >= 60 || $0.sent.push != nil }
    }

    /// Whether every entry of the row, and the time he accepted, names its
    /// issue through the project's current tracker account. A link kept from
    /// an account the project had before is not enough.
    var isLinkedThroughProjectAccount: Bool {
        guard let account = project.trackerAccount?.id else { return false }
        return entries.allSatisfy { $0.issueLink?.trackerAccount?.id == account }
            && (acceptedAccountID ?? account) == account
    }

    /// What sending the day does with `part` of the row, or `nil` for nothing.
    ///
    /// One with no worklog is added when the row is sendable, it is more than
    /// 0:00, the row is linked through the project's account and no other app
    /// sends the project's time. One with a
    /// worklog is removed when the row is left out or it is 0:00, updated
    /// when his hours or comment differ from what was sent, and left alone
    /// otherwise, all through the account it was sent with. An add with no
    /// answer is added again, once its worklog was looked for. Nothing for
    /// one whose account is gone.
    func action(of part: TimeReview.Part) -> WorklogAction? {
        guard issue != nil else { return nil }
        if let push = part.sent.push, push.mayHoldWorklog {
            guard part.sent.account != nil else { return nil }
            if isLeftOut || part.seconds < 60 {
                return .remove
            }
            if push.isOutcomeUnknown {
                return .add
            }
            return part.differs(from: push) ? .update : nil
        }
        return isSendable && forwarding == nil && part.seconds >= 60 && isLinkedThroughProjectAccount ? .add : nil
    }
}

public extension TimeReview.Row {
    /// What sending the day does for the row, a worklog at a time, with the
    /// seconds that go out: one step for most trackers, and up to two where
    /// agents' time is kept apart.
    var pendingSteps: [(action: WorklogAction, seconds: Int)] {
        parts.compactMap { part in action(of: part).map { ($0, part.seconds) } }
    }

    /// What sending the day does with the row, or `nil` for nothing: what it
    /// does with each worklog of it, or an update when that is not the same
    /// for all, as when one is added beside one that stays.
    var pendingAction: WorklogAction? {
        let actions = parts.map(action(of:))
        guard let first = actions.compactMap(\.self).first else { return nil }
        return actions.allSatisfy { $0 == first } ? first : .update
    }

    /// Where the row stands with its tracker. A failure shows while there is
    /// still something to do. An add that went out with no answer yet, and
    /// no reason kept, is still to send.
    var worklogState: WorklogState {
        guard issue != nil else { return .noIssue }
        let held = parts.map(\.sent).filter(\.mayHoldWorklog)
        if !held.isEmpty {
            return state(of: held)
        }
        if let forward {
            return .forwarded(forward)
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
        // All of it may be there from elsewhere.
        return pendingAction == nil ? .sent : failure.map(WorklogState.failed) ?? .toSend
    }

    /// Why the last try of something that is still to do failed, or `nil`.
    internal var failure: WorklogFailure? {
        parts.first { action(of: $0) != nil && $0.sent.push?.failure != nil }?.sent.push?.failure
    }

    /// The state of a row of which the tracker holds `held`, or may.
    private func state(of held: [TimeReview.Sent]) -> WorklogState {
        guard held.allSatisfy({ $0.account != nil }) else { return .accountGone }
        if let failure {
            return .failed(failure)
        }
        return switch pendingAction {
        case .remove: .toRemove
        case .update: .changed(trackerSeconds: held.reduce(0) { $0 + $1.seconds })
        // An add with no reason kept is going out now, or a quit cut it off
        // before its answer: the next send looks for it before adding.
        case .add: .toSend
        case nil: .sent
        }
    }
}
