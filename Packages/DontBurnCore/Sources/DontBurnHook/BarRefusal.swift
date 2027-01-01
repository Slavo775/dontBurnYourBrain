/// Why the command bar cannot take an action in the timer's state now.
public enum BarRefusal: Equatable, Sendable {
    /// Nothing runs, so there is nothing to pause, resume, extend or end.
    case nothingRunning
    /// The block is paused, so a break cannot start: resume first.
    case paused
    /// Resume while the block is not paused.
    case notPaused
    /// A break already runs.
    case onBreak
    /// A break with no block runs, so there is no block to pause or end.
    case noBlock
    /// A break with nothing running would be longer than ``IdleBreak/maximumLength``.
    case tooLong
    /// A block of the typed length would be longer than ``IdleBreak/maximumLength``, a day.
    case blockTooLong
    /// No tracked Jira project of the workspace has `prefix`, a typed key's
    /// part before its dash, as its scope.
    case noProject(prefix: String)
    /// Two or more tracked Jira projects of the workspace have `prefix` as their scope.
    case severalProjects(prefix: String)
    /// A number was typed as the key, and the workspace has no tracked Jira project.
    case noJiraProject
    /// A number was typed as the key, and the workspace has several tracked
    /// Jira projects, so only a whole key says which.
    case severalJiraProjects
    /// A number was typed as the key, and the workspace's one tracked Jira
    /// project, named `project`, has no scope to put before it.
    case noScope(project: String)
    /// The number of an open issue was typed, `key`, and no tracked project
    /// of the workspace takes its issues from where it is.
    case noProjectForIssue(key: String)
    /// Two or more tracked projects of the workspace take their issues from
    /// where the open issue `key` is.
    case severalProjectsForIssue(key: String)
    /// The workspace is off all day by an Out of office entry, which only
    /// the calendar takes back.
    case offInCalendar
    /// Every workspace has today off by hand, which only `off` alone takes back.
    case offForEveryWorkspace
}

package extension BarRefusal {
    /// The command bar's reason, in English, for the terminal.
    var text: String {
        switch self {
        case .nothingRunning: "Nothing is running."
        case .paused: "The block is paused. Resume first."
        case .notPaused: "Nothing is paused."
        case .onBreak: "A break is already running."
        case .noBlock: "No block is running."
        case .tooLong: "A break can't be longer than a day."
        case .blockTooLong: "A block can't be longer than a day."
        case let .noProject(prefix): "No tracked project of the workspace uses \(prefix)."
        case let .severalProjects(prefix): "More than one project of the workspace uses \(prefix)."
        case .noJiraProject: "No tracked project of the workspace uses Jira."
        case .severalJiraProjects: "More than one project of the workspace uses Jira. Send the whole key."
        case let .noScope(project):
            "Choose a Jira project for \(project.isBlank ? "the project" : project) under Tracker in Settings."
        case let .noProjectForIssue(key): "No tracked project of the workspace has \(key)."
        case let .severalProjectsForIssue(key): "More than one project of the workspace has \(key)."
        case .offInCalendar: "The day off comes from an Out of office entry. Change it in the calendar."
        case .offForEveryWorkspace: "Every workspace has today off. Type off alone to take it back."
        }
    }
}
