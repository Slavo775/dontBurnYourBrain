#if DEBUG
import Foundation

/// The sample Tasks app: what it shows once it is connected with the sample
/// data. Nothing of it starts a program.
public extension SampleData {
    /// The open tasks of the sample Tasks app, for Globex's data platform.
    static let tasksAppTasks = [
        Issue(trackerKind: .tasksApp, key: "T-42", title: "Fix the footer of the monthly report"),
        Issue(trackerKind: .tasksApp, key: "T-38", title: "Move the nightly import to the new queue"),
        Issue(trackerKind: .tasksApp, key: "T-45", title: "Write down how the import retries"),
    ]

    /// Tasks of the sample Tasks app that only search and lookup find, as they are done.
    static let doneTasksAppTasks = [
        Issue(trackerKind: .tasksApp, key: "T-31", title: "Import skips rows with an empty date"),
    ]

    /// The projects of the sample Tasks app, by name, which its sample
    /// tracker lists as its scopes.
    static let tasksAppProjects = [
        TrackerScope(id: "data-platform", name: "Data platform"),
        TrackerScope(id: "photo-archive", name: "Photo archive"),
        TrackerScope(id: "reading-list", name: "Reading list"),
    ]

    /// The address of the sample Tasks app's account, once it is connected.
    static let tasksAppAddress = "tasks-app://5a00000000000001"

    /// A new tracker that serves these, with worklogs of its own.
    internal static var tasksAppTracker: SampleIssueTracker {
        SampleIssueTracker(
            capabilities: TrackerKind.tasksApp.capabilities, issues: tasksAppTasks, others: doneTasksAppTasks,
            scopes: tasksAppProjects,
        )
    }
}
#endif
