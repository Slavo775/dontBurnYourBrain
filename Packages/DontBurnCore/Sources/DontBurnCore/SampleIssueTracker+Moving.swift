#if DEBUG
import Foundation

// Own tasks on their way into the sample tracker, which keeps them in memory
// and holds no time of theirs before.

public extension SampleIssueTracker {
    /// The scope named `name`, or a new one of that name.
    func makeScope(named name: String, isPrivate: Bool) async throws -> TrackerScope {
        try require(.takeTasks)
        if let known = (listedScopes + changes.scopes).first(where: { $0.isNamed(as: name) }) {
            return known
        }
        let scope = TrackerScope(id: name, name: name, isPrivate: isPrivate)
        changes.add(scope)
        return scope
    }

    /// The issue made for `task` before, in any scope, or none.
    func places(of task: MovedTask) async throws -> [TaskPlace] {
        try require(.takeTasks)
        return changes.issue(for: task.id).map { [TaskPlace(issue: $0, time: [])] } ?? []
    }

    /// Makes `task` an issue with the next number, done when it is done.
    func take(_ task: MovedTask, into _: String, as _: String?) async throws -> TaskPlace {
        try require(.takeTasks)
        let draft = IssueDraft(id: task.id, title: task.title, reference: task.reference)
        let issue = changes.create(draft, after: issues + others)
        if task.isDone {
            changes.set(issue.key, isDone: true)
        }
        return TaskPlace(issue: issue, time: [])
    }

    /// None, since it holds no time from elsewhere.
    func time(on _: String) async throws -> [TaskPlace.Stretch] {
        try require(.takeTasks)
        return []
    }
}
#endif
