import Foundation

public extension IssuePicker {
    /// What taking a line of the picker does to the issue it is picked for.
    enum Choice: Hashable, Sendable {
        /// Opens the current issue at this address, and the picker stays.
        case open(URL)
        /// Takes this issue, or with `nil` takes the current one off, and the picker closes.
        case take(Issue?)
    }
}

public extension IssuePicker.Row {
    /// What taking the line does, or `nil` for a heading, a status line, and
    /// a line that only leads to another page of the picker: the form of a
    /// new task, or of an ``IssueStep``.
    var choice: IssuePicker.Choice? {
        switch self {
        case let .open(_, address): .open(address)
        case .takeOff: .take(nil)
        case let .use(issue), let .issue(issue): .take(issue)
        case .step, .newTask, .heading, .loading, .failed, .noMatch, .noIssues: nil
        }
    }
}
