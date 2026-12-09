import DontBurnCore
import Foundation
import SwiftData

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
