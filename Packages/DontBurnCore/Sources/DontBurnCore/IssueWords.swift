import Foundation

/// How an issue reads where the interface shows a block's or an entry's
/// issue: what stands in the key's place, and the title.
public struct IssueWords: Equatable, Sendable {
    /// What stands where an issue's key stands, such as `ACM-412` or an own
    /// task's reference, or `nil` for an own task with no reference or one
    /// that is gone, which reads by its title alone.
    public let key: String?
    /// The issue's title, or empty for none.
    public let title: String

    /// Words of `key` and `title`.
    public init(key: String?, title: String) {
        self.key = key
        self.title = title
    }
}

public extension Issue {
    /// How this issue reads for a block or an entry naming `project`.
    ///
    /// An own task is looked up by its identifier among the project's own
    /// tasks, so it reads with its current fields: its reference in the
    /// key's place, or none, and its title. One that is not found, such as
    /// a task deleted on another device, reads by the title the link saved.
    /// The task's identifier is never shown. Every other issue reads by its
    /// key and title as they are.
    func words(in project: Project?) -> IssueWords {
        guard trackerKind == .ownTasks else { return IssueWords(key: key, title: title) }
        let id = UUID(uuidString: key)
        guard let task = project?.ownTasks?.first(where: { $0.id == id }) else {
            return IssueWords(key: nil, title: title)
        }
        return IssueWords(key: task.reference, title: task.title)
    }
}
