import DontBurnCore
import Foundation
import SwiftData

#if DEBUG
@MainActor
extension ModelContainer {
    /// The sample data in memory, for previews, or `nil` when it could not be made.
    static var sample: ModelContainer? {
        do {
            let container = try ModelStore.inMemory()
            // 2026-01-15 08:41:30 UTC, as in the clock's preview.
            let now = Date(timeIntervalSince1970: 1_768_466_490)
            try SampleData.seed(into: container.mainContext, now: now, calendar: .current)
            try SampleData.seedHistory(into: container.mainContext, now: now, calendar: .current)
            try SampleData.seedReview(into: container.mainContext, now: now, calendar: .current)
            try SampleData.seedWorklogs(into: container.mainContext, now: now, calendar: .current)
            try SampleData.seedOwnTasks(into: container.mainContext)
            try SampleData.seedTaskSources(into: container.mainContext, now: now, calendar: .current)
            return container
        } catch {
            return nil
        }
    }

    /// A local store in memory with the sample folders of the projects in
    /// `projects`, and the sample calendar choices for its workspaces, for
    /// previews, or `nil` when it could not be made.
    ///
    /// The folders are made in a temporary folder named after the bundle
    /// identifier, as the app's own sample folders are. Without a bundle
    /// identifier there is none to name it after, so nothing is made.
    static func sampleFolders(for projects: ModelContainer?) -> ModelContainer? {
        guard let projects, let root = Bundle.main.sampleRoot else { return nil }
        do {
            let container = try ModelStore.localInMemory()
            try SampleData.seedFolders(into: container.mainContext, projects: projects.mainContext, root: root)
            try SampleData.seedCalendarChoices(into: container.mainContext, workspaces: projects.mainContext)
            return container
        } catch {
            return nil
        }
    }
}

extension Countdown {
    /// A countdown over the sample data in `scenario`, frozen at the sample's time, for previews.
    static func preview(_ scenario: TimerScenario) -> Countdown {
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        let container = ModelContainer.sample
        if let context = container?.mainContext {
            // A preview without the scenario still shows the panel, so failing is fine here.
            try? scenario.apply(to: context, now: now)
        }
        return Countdown(
            container: container,
            fixedTime: now,
            idleBreak: scenario.idleBreak(at: now),
            timeAway: scenario.timeAway(at: now),
        )
    }
}
#endif
