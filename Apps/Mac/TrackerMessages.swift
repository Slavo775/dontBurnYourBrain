import DontBurnCore
import Foundation

extension Error {
    /// What the user reads about a tracker's error: what failed and what to do.
    var trackerMessage: String {
        switch self {
        case let error as IssueTrackerError: error.message
        case let error as TrackerAccountError: error.message
        case let error as TasksAppError: error.message
        case let error as SecretStoreError: error.message
        default: String(localized: "Something went wrong. Try again.")
        }
    }

    /// What the user reads about an error of a tracker of `kind`: Trello's
    /// and the Tasks app's own words where Jira's, which name a site and an
    /// email, would mislead.
    func trackerMessage(for kind: TrackerKind) -> String {
        switch kind {
        case .trello: trelloMessage
        case .tasksApp: tasksAppMessage
        case .jira, .ownTasks: trackerMessage
        }
    }

    private var trelloMessage: String {
        switch self as any Error {
        case IssueTrackerError.signInRefused:
            String(localized: "Trello refused the API key or the token. Check both, or get a new token.")
        case IssueTrackerError.unreachable:
            String(localized: "Trello could not be reached. Check the network, then try again.")
        case IssueTrackerError.unexpectedResponse:
            String(localized: "Trello sent an answer the app can't read. Try again later.")
        case TrackerAccountError.invalidToken:
            String(localized: "Enter the token, with letters and digits only.")
        default: trackerMessage
        }
    }

    private var tasksAppMessage: String {
        switch self as any Error {
        case IssueTrackerError.unreachable:
            String(localized: "The Tasks app did not answer. Try again.")
        case IssueTrackerError.busy:
            String(localized: "The Tasks app is busy. Try again in a moment.")
        case IssueTrackerError.notFound:
            String(localized: "The Tasks app has no such task any more.")
        case IssueTrackerError.noAnswer:
            String(localized: """
            The Tasks app did not answer, so it may have taken the change. Look there, then try again.
            """)
        case IssueTrackerError.refused:
            String(localized: "The Tasks app did not take this. A link that has a secret in it is one reason.")
        case IssueTrackerError.scopeNotPrivate:
            String(localized: """
            The Tasks app has a project of that name already, and agents in other projects see its tasks. \
            Nothing went there. Choose that project, or make it private there first.
            """)
        case IssueTrackerError.unexpectedResponse, TrackerAccountError.invalidSiteAddress:
            String(localized: "The Tasks app sent an answer this app can't read. Update both apps, then try again.")
        default: trackerMessage
        }
    }
}

private extension TasksAppError {
    var message: String {
        switch self {
        case .notInstalled:
            String(localized: "The Tasks app is not on this Mac. Install it, then try again.")
        case .tooOld:
            String(localized: "This version of the Tasks app is too old. Update it to 0.4.0 or newer.")
        case .needsNode:
            String(localized: "The Tasks app needs Node.js, version 22.13 or newer. Install it from nodejs.org.")
        case .disconnected:
            String(localized: "This app is switched off in the Tasks app. Switch it on there, in Settings.")
        case .otherTasks:
            String(localized: """
            These are not the tasks this app was connected to, so nothing is read or written. \
            Connect again in Settings, Trackers.
            """)
        case .broken:
            String(localized: "The Tasks app can't read one of its files. Open it to see which one.")
        }
    }
}

private extension SecretStoreError {
    var message: String {
        switch self {
        case let .keychain(status): String(localized: "The Keychain refused (error \(Int(status))). Try again.")
        }
    }
}

private extension IssueTrackerError {
    var message: String {
        switch self {
        case .unsupported: String(localized: "This tracker can't do that.")
        case .signInRefused:
            String(localized: "The site refused the email or the API token. Check both, or create a new token.")
        case .noPermission:
            String(localized: "This account has no permission for that. Ask the site's admin for access.")
        case .scopeNotVisible:
            String(localized: "This account can't see the project chosen for it, or it is gone. Choose another one.")
        case .notFound: String(localized: "No tracker answered at this address. Check the site address.")
        case .unreachable:
            String(localized: "The site could not be reached. Check the network and the site address, then try again.")
        case .busy: String(localized: "The site is busy. Try again in a few minutes.")
        case .refused: String(localized: "The tracker did not take this. Change it, then try again.")
        case .scopeNotPrivate:
            String(localized: "The tracker has a project of that name already, and it is not private.")
        case .noAnswer:
            String(
                localized: "The site did not answer, so it may have taken the change. Check it there, then try again.",
            )
        case .unexpectedResponse:
            String(localized: "The site sent an answer the app can't read. Check the site address, or try again later.")
        }
    }
}

private extension TrackerAccountError {
    var message: String {
        switch self {
        case .invalidSiteAddress: String(localized: "Enter the site's address, such as https://acme.atlassian.net.")
        case .invalidEmail: String(localized: "Enter the email you sign in to the site with.")
        case .invalidKey: String(localized: "Enter the API key, with letters and digits only.")
        case .invalidToken: String(localized: "Enter the API token, with no spaces.")
        case .signInMissing:
            String(localized: "The sign-in of this account is not in the Keychain. Remove it and add it again.")
        case .siteMismatch:
            String(localized: """
            This account's address isn't the one its sign-in was saved for, so nothing was sent. \
            Remove the account and add it again.
            """)
        }
    }
}
