extension BarRefusal {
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
