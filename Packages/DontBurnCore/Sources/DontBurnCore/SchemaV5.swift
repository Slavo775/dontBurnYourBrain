import Foundation
import SwiftData

// Version 4 plus what was sent to the trackers that keep time. The models of
// version 4 are listed here as they are, unchanged, so a version 4 store
// opens with its data intact. The sync rules of version 1 hold here too, and
// every name here is permanent once sync goes live.

/// The fifth version of the data model.
public enum SchemaV5: VersionedSchema {
    /// The version number of this schema.
    public static let versionIdentifier = Schema.Version(5, 0, 0)

    /// Every model of this version: those of version 4 and ``WorklogPush``.
    public static var models: [any PersistentModel.Type] {
        SchemaV4.models + [WorklogPush.self]
    }

    /// What one row of the time review sent to its tracker as a worklog, or
    /// tried to: one project's time on one issue on one day.
    ///
    /// The project and the tracker account are named by their identifiers,
    /// not by relationships, so no model of version 4 changes. Its comment
    /// is the user's own text, never written to a log. Change it through
    /// ``WorklogSender``.
    @Model
    public final class WorklogPush {
        /// The push's own identifier, kept across devices.
        public var id = UUID()
        /// Midnight at the start of the day reviewed.
        public internal(set) var day = SchemaV1.unsetDate
        /// The identifier of the project the row is for, see ``SchemaV3/Project/id``.
        public internal(set) var projectID = UUID()
        /// The key of the row's issue.
        public internal(set) var issueKey = ""
        /// The identifier of the tracker account the worklog went to, see
        /// ``SchemaV3/TrackerAccount/id``. Changes and removals go there.
        public internal(set) var trackerAccountID = UUID()
        /// The tracker's id of the worklog, or `nil` while the tracker holds none the app knows of.
        public internal(set) var worklogID: String?
        /// The tracked seconds of the row when it was last sent.
        public internal(set) var trackedSeconds = 0
        /// The seconds the worklog holds, as far as the app knows, or that an
        /// add whose outcome is unknown sent.
        public internal(set) var sentSeconds = 0
        /// The comment the worklog holds, as far as the app knows, or that an
        /// add whose outcome is unknown sent.
        public internal(set) var sentComment = ""
        /// The start the worklog was sent with.
        public internal(set) var sentStart = SchemaV1.unsetDate
        /// Whether an add went out, or is going out, and no answer the app
        /// could read came, so the tracker may hold a worklog the app does not
        /// know the id of.
        public internal(set) var isOutcomeUnknown = false
        /// The stored form of ``failure``.
        public internal(set) var failureRaw: String?
        /// When the worklog was last added or changed, or `nil` before that.
        public internal(set) var sentAt: Date?

        /// Why the last try failed, or `nil` when it did not. An unknown
        /// stored value reads as an answer the app could not read.
        public var failure: WorklogFailure? {
            get { failureRaw.map { WorklogFailure(rawValue: $0) ?? .unexpectedResponse } }
            set { failureRaw = newValue?.rawValue }
        }

        /// Nothing sent yet for the row of `projectID`'s time on `issueKey` on
        /// `day`, to the account `trackerAccountID`.
        init(day: Date, projectID: UUID, issueKey: String, trackerAccountID: UUID) {
            self.day = day
            self.projectID = projectID
            self.issueKey = issueKey
            self.trackerAccountID = trackerAccountID
        }
    }
}

/// Why sending a row's worklog failed. The raw value is stored.
public enum WorklogFailure: String, Sendable {
    /// The tracker does not know the issue, or the account cannot see it.
    case unknownIssue
    /// The tracker refused the sign-in.
    case signInRefused
    /// The account's sign-in is missing from the Keychain, or its address can't be used.
    case signInMissing
    /// The account's address is not the site its sign-in was kept for, so
    /// nothing went out.
    case siteMismatch
    /// The Keychain did not give the account's sign-in, as when he denied its
    /// prompt, so nothing went out. Sending again asks the Keychain again.
    case keychainRefused
    /// The account may not do this.
    case noPermission
    /// The tracker could not be reached, so nothing went out.
    case unreachable
    /// The tracker asked to wait, and kept asking.
    case busy
    /// The request went out and no answer came, so whether the tracker took
    /// it is unknown. The next try looks for it first.
    case noAnswer
    /// The tracker's answer could not be read. After an add, the next try
    /// looks for it first, since the tracker may have taken it.
    case unexpectedResponse
    /// The tracker holds other hours or another comment than the app sent, or
    /// none any longer, changed there by hand. What goes by itself never
    /// writes over that, see ``TimeReview/Row/goesByItself``: his click does.
    case changedThere
    /// The Tasks app is not on this Mac. See ``TasksAppError/notInstalled``.
    case appMissing
    /// The Tasks app is too old. See ``TasksAppError/tooOld``.
    case appTooOld
    /// The Tasks app lacks Node.js. See ``TasksAppError/needsNode``.
    case appNeedsNode
    /// The owner switched this app off there. See ``TasksAppError/disconnected``.
    case appDisconnected
    /// The Tasks app holds other tasks. See ``TasksAppError/otherTasks``.
    case appHasOtherTasks
    /// The Tasks app can't read a file of its own. See ``TasksAppError/broken``.
    case appIsBroken
    /// The tracker did not take the time. See ``IssueTrackerError/refused``.
    case refused

    /// The failure `error` means.
    init(_ error: any Error) {
        self = (error as? TasksAppError).map(Self.init(app:)) ?? Self(tracker: error)
    }

    /// The failure `error`, of a tracker or its account, means.
    private init(tracker error: any Error) {
        self = switch error {
        case IssueTrackerError.notFound: .unknownIssue
        case IssueTrackerError.refused: .refused
        case IssueTrackerError.unreachable: .unreachable
        case IssueTrackerError.busy: .busy
        // A cancelled request may have gone out already.
        case IssueTrackerError.noAnswer, is CancellationError: .noAnswer
        default: Self(signIn: error) ?? .unexpectedResponse
        }
    }

    /// The failure `error` means when the sign-in or its rights are the reason, else `nil`.
    private init?(signIn error: any Error) {
        switch error {
        case IssueTrackerError.signInRefused: self = .signInRefused
        case TrackerAccountError.signInMissing, TrackerAccountError.invalidSiteAddress: self = .signInMissing
        case TrackerAccountError.siteMismatch: self = .siteMismatch
        case is SecretStoreError: self = .keychainRefused
        case IssueTrackerError.noPermission: self = .noPermission
        default: return nil
        }
    }

    /// The failure of a Tasks app that could not be used at all, so nothing went out.
    private init(app error: TasksAppError) {
        self = switch error {
        case .notInstalled: .appMissing
        case .tooOld: .appTooOld
        case .needsNode: .appNeedsNode
        case .disconnected: .appDisconnected
        case .otherTasks: .appHasOtherTasks
        case .broken: .appIsBroken
        }
    }
}
