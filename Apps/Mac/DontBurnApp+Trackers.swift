import DontBurnCore
import SwiftData

// The issue trackers of a launch, and what brings time to the Tasks app by itself.

extension DontBurnApp {
    /// The trackers' connections of this launch, see
    /// ``TrackerConnections/current(samples:trelloStandIn:jiraStandIn:tasksFolder:)``.
    /// With `sample` and `-DontBurnJiraAddress`, the sample Jira account of
    /// `container` moves to the stand-in. Projects that were renamed in the
    /// Tasks app since the last launch get their new names.
    static func trackers(sample: (any SampleLaunching)?, container: ModelContainer?) -> TrackerConnections? {
        let trackers = TrackerConnections.current(
            samples: sample?.trackers, trelloStandIn: launchArgument("DontBurnTrelloAddress"),
            jiraStandIn: launchArgument("DontBurnJiraAddress"), tasksFolder: launchArgument("DontBurnTasksFolder"),
        )
        #if DEBUG
        if sample != nil, let context = container?.mainContext {
            trackers?.useJiraStandIn(in: context)
        }
        #endif
        if let trackers, let context = container?.mainContext {
            // Of its own, since the launch waits for no other program.
            Task { await trackers.followNames(in: context) }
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
