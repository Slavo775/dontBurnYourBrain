import Foundation
import SwiftData

// The agent time he accepted from a proposal, on a row of the time review.

public extension TimeReview.Row {
    /// Takes the time he accepted from a proposal off the row, and saves it.
    /// The proposal does not come back. Nothing happens when there is none.
    ///
    /// Where agents' time is kept apart, a number he typed held it too, so
    /// it goes off that number, and his part stays as it was. Elsewhere the
    /// two are one sum in the tracker, and his number stays what he typed.
    ///
    /// A row in its tracker with no tracked time would go back to what was
    /// sent, so nothing would change there. It keeps 0:00 as his number
    /// instead, as a sent row whose time is deleted does, so the next send
    /// removes the worklog. One that goes by itself has 0:00 then anyway, and
    /// counts what he tracks later that day.
    func clearProposed(in context: ModelContext) throws {
        guard let key = issue?.key, let accepted = try accepted(key, of: acceptedAccountID, in: context) else { return }
        let agents = accepted.minutes
        context.delete(accepted)
        if entries.isEmpty, !goesByItself, [sent, sentAgents].contains(where: \.mayHoldWorklog) {
            try keep(0, in: context)
        } else if let ownTime, account?.kind.capabilities.contains(.keepAgentTime) == true {
            // With nothing tracked, no row is left for a number to be of.
            let his = entries.isEmpty ? nil : max(0, Int(ownTime / 60) - agents)
            try change(in: context) { $0.minutes = his }
        }
        try context.save()
    }
}

extension TimeReview.Row {
    /// Moves the time he accepted for the row's issue to `key`, an issue of
    /// the project's tracker, as a relink does. Onto what was accepted for
    /// that issue already, it is added, from the earlier start. Taken off to
    /// no issue, it stays on the row's issue.
    func moveAccepted(to key: String?, in context: ModelContext) throws {
        guard let key, let from = issue?.key, let own = try accepted(from, of: acceptedAccountID, in: context) else {
            return
        }
        let accountID = project.trackerAccount?.acceptedID
        guard let other = try accepted(key, of: accountID, in: context) else {
            own.issueKey = key
            own.trackerAccountID = accountID
            return
        }
        other.minutes = min(other.minutes + own.minutes, Int(TimeReview.maximumTime / 60))
        other.start = min(other.start, own.start)
        context.delete(own)
    }

    /// What was accepted for the project's issue `key` in the account
    /// `accountID` on the row's day, or `nil` for none.
    private func accepted(_ key: String, of accountID: UUID?, in context: ModelContext) throws -> AcceptedProposal? {
        try AcceptedProposal.stored(day: day, projectID: project.id, key: key, accountID: accountID, in: context)
    }
}

extension AcceptedProposal {
    /// What was accepted on `day` for the issue `key` of the project
    /// `projectID` in the account `accountID`, or `nil` for none.
    static func stored(
        day: Date, projectID: UUID, key: String, accountID: UUID?, in context: ModelContext,
    ) throws -> AcceptedProposal? {
        // ponytail: the first of several. Only sync can make a second one;
        // merge them when it arrives.
        try context.fetch(FetchDescriptor<AcceptedProposal>(predicate: #Predicate {
            $0.day == day && $0.projectID == projectID && $0.issueKey == key
        })).first { $0.trackerAccountID == accountID }
    }
}

extension TrackerAccount {
    /// The account as time accepted onto one of its issues names it, see
    /// ``SchemaV17/AcceptedProposal/trackerAccountID``: `nil` where a key says enough.
    var acceptedID: UUID? {
        kind.hasKeysPerAccount ? id : nil
    }
}

extension [AcceptedProposal] {
    /// The one that the row of `project`'s issue `key` shows: that of the
    /// account that `holds` the row there, or else of the project's. One left
    /// from another account shows when there is no other, and its row says so
    /// and is not sent.
    func shown(for key: String?, of project: Project, in holder: TrackerAccount?) -> AcceptedProposal? {
        let ofRow = filter { $0.projectID == project.id && $0.issueKey == key }
        let accountID = (holder ?? project.trackerAccount)?.acceptedID
        return ofRow.first { $0.trackerAccountID == accountID } ?? ofRow.first
    }
}
