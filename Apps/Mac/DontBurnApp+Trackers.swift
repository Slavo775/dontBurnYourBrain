import DontBurnCore
import SwiftData

// The issue trackers of a launch, and what brings time to the Tasks app by itself.

extension DontBurnApp {
    /// The trackers' connections of this launch, see
    /// ``TrackerConnections/current(sampleData:trelloStandIn:jiraStandIn:tasksFolder:sampleState:)``.
    /// With the sample data and `-DontBurnJiraAddress`, the sample Jira
    /// account of `container` moves to the stand-in.
    static func trackers(sampleData: Bool, container: ModelContainer?) -> TrackerConnections? {
        let trackers = TrackerConnections.current(
            sampleData: sampleData, trelloStandIn: launchArgument("DontBurnTrelloAddress"),
            jiraStandIn: launchArgument("DontBurnJiraAddress"), tasksFolder: launchArgument("DontBurnTasksFolder"),
            sampleState: launchArgument("DontBurnTrackerState"),
        )
        if sampleData, let context = container?.mainContext {
            trackers?.useJiraStandIn(in: context)
        }
        return trackers
    }

    /// What brings time to the Tasks app by itself, from the store of
    /// `container` through `trackers`, or `nil` without either.
    static func timeWriting(container: ModelContainer?, trackers: TrackerConnections?) -> TimeWriting? {
        guard let context = container?.mainContext, let trackers else { return nil }
        return TimeWriting(
            context: context, sender: trackers.worklogSender(in: context), setting: trackers.writesTime,
            now: { fixedTime ?? .now },
        )
    }
}
