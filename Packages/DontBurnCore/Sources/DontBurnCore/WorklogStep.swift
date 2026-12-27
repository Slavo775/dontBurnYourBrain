import Foundation

/// One thing sending the day does in a tracker, as the sheet lists it
/// before anything goes out.
public struct WorklogStep: Identifiable, Sendable {
    /// What it does.
    public let action: WorklogAction
    /// The row's day, project and issue key.
    public let day: Date
    /// The identifier of the row's project.
    public let projectID: UUID
    /// The issue's key.
    public let issueKey: String
    /// Whether it is the agents' part of the row, for a tracker that keeps
    /// it apart from his.
    public let isAgents: Bool
    /// The identifier of the account it goes to.
    public let accountID: UUID
    /// The kind of the account's tracker.
    public let trackerKind: TrackerKind
    /// The address of the account's site, such as `https://acme.atlassian.net`.
    public let site: String
    /// The seconds it sends, or for a removal the seconds that were sent.
    public let seconds: Int
    /// The comment it sends, or for a removal the comment that was sent.
    public let comment: String
    /// What the tracker holds now, read before the sheet, when it differs
    /// from what was sent, as after a change by hand in the tracker. His
    /// values win.
    public let trackerHas: Worklog?
    /// When the work started, for an add.
    let start: Date
    /// The time zone `start` is written in.
    let timeZone: TimeZone
    /// The row's tracked seconds, or 0 for the agents' part.
    let trackedSeconds: Int
    /// The worklog it changes or removes, `nil` for an add.
    let worklogID: String?
    /// Whether `comment` is only what the row's notes offer, and stays that, see ``WorklogPush/isCommentOffered``.
    let isCommentOffered: Bool

    /// What tells the steps of a day apart.
    public struct StepID: Hashable, Sendable {
        /// The row's project and issue key.
        public let row: TimeReview.RowID
        /// Whether it is the agents' part of the row.
        public let isAgents: Bool
    }

    /// The row, and which part of it.
    public var id: StepID {
        StepID(row: TimeReview.RowID(projectID: projectID, issueKey: issueKey), isAgents: isAgents)
    }
}

extension WorklogStep {
    /// The step that does `action` for `part` of `row` in `account`, over
    /// `push`, what was sent of it, with what the tracker has now when that
    /// differs, and its start in `timeZone`. A comment that is only offered
    /// stays so when it goes `byItself`, or went so before.
    init(
        _ action: WorklogAction, for part: TimeReview.Part, of row: TimeReview.Row, in account: TrackerAccount,
        over push: WorklogPush?, trackerHas: Worklog? = nil, start: Date? = nil, timeZone: TimeZone, byItself: Bool,
    ) {
        let sends = action != .remove
        self.init(
            action: action, day: row.day, projectID: row.project.id, issueKey: row.issue?.key ?? "",
            isAgents: part.isAgents, accountID: account.id, trackerKind: account.kind, site: account.baseAddress,
            seconds: sends ? part.seconds : push?.sentSeconds ?? 0,
            comment: sends ? part.comment : push?.sentComment ?? "", trackerHas: trackerHas, start: start ?? part.start,
            timeZone: timeZone, trackedSeconds: part.isAgents ? 0 : Int(row.time.tracked), worklogID: push?.worklogID,
            isCommentOffered: row.isCommentOffered && (byItself || push?.isCommentOffered == true),
        )
    }
}
