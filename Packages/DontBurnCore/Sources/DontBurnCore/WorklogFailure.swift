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
