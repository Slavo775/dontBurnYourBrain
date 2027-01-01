import Foundation
import SwiftData

/// Whether an own task is still to do. The raw value is stored.
public enum OwnTaskState: String, CaseIterable, Sendable {
    /// Still to do, so its project's tracker lists it.
    case open
    /// Finished. Search and lookup still find it.
    case done
}

/// Why an own task could not be made or changed.
public enum OwnTaskError: Error, Equatable, Sendable {
    /// The title is empty once trimmed.
    case emptyTitle
}

/// Creates, edits, finishes, reopens and deletes the own tasks of a
/// project. Every operation saves the context.
///
/// A title and a reference are kept on one line, as ``Swift/String/savedNote``
/// keeps a note, and a reference that is empty then is none. A note keeps its
/// lines and loses the white space at either end. Links already made keep the
/// snapshot they took, as links to a tracker's issues do, and looking a task
/// up gives its current fields.
public struct OwnTaskRoster {
    private let context: ModelContext

    /// A roster working on the tasks in `context`.
    public init(context: ModelContext) {
        self.context = context
    }

    /// Adds an open task named `title` to `project`, with `reference` and
    /// `note`, and returns it. Throws ``OwnTaskError/emptyTitle`` for a blank
    /// title, and adds nothing then.
    @discardableResult
    public func create(
        title: String, reference: String = "", note: String = "", in project: Project,
    ) throws -> OwnTask {
        let task = try OwnTask(
            title: Self.checkedTitle(title), reference: Self.kept(reference), note: Self.kept(note: note),
            project: project,
        )
        context.insert(task)
        try context.save()
        return task
    }

    /// Gives `task` the `title`, `reference` and `note`. Throws
    /// ``OwnTaskError/emptyTitle`` for a blank title, and changes nothing then.
    public func edit(_ task: OwnTask, title: String, reference: String, note: String) throws {
        task.title = try Self.checkedTitle(title)
        task.reference = Self.kept(reference)
        task.note = Self.kept(note: note)
        try context.save()
    }

    /// Marks `task` as `state`: done to finish it, open to reopen it.
    public func mark(_ task: OwnTask, as state: OwnTaskState) throws {
        task.stateRaw = state.rawValue
        try context.save()
    }

    /// Deletes `task`, and the link of every entry and block that names it,
    /// by the kind of own tasks and the task's identifier, see
    /// ``SchemaV16/OwnTask/links(in:)``.
    ///
    /// Each entry keeps its times, workspace, project, kind, note, source
    /// and block, so its time stays its project's, with no issue. A running
    /// block and its running entry run on with no task, and the block's
    /// later entries name none. A link that belongs to neither is deleted
    /// too, so none is left behind. A device that has not synced the
    /// deletion keeps its own links, which then read by their saved title,
    /// see ``Issue/words(in:)``.
    public func delete(_ task: OwnTask) throws {
        for link in try task.links(in: context) {
            if let entry = link.entry {
                try entry.link(nil)
            } else if let block = link.block {
                try block.link(nil)
            } else {
                context.delete(link)
            }
        }
        context.delete(task)
        try context.save()
    }

    private static func checkedTitle(_ title: String) throws(OwnTaskError) -> String {
        let title = title.savedNote
        guard !title.isEmpty else { throw .emptyTitle }
        return title
    }

    private static func kept(_ reference: String) -> String? {
        let reference = reference.savedNote
        return reference.isEmpty ? nil : reference
    }

    private static func kept(note: String) -> String {
        note.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public extension OwnTask {
    /// The task as an issue that blocks and entries link: of
    /// ``TrackerKind/ownTasks``, keyed by the task's identifier, with its
    /// title, and its reference as the web address when that is an `https`
    /// address that may be opened in the browser.
    var issue: Issue {
        Issue(
            trackerKind: .ownTasks, key: id.uuidString, title: title,
            webAddress: reference.flatMap(IssueReport.address(from:)),
        )
    }
}

extension OwnTask {
    /// Every link to the task, of entries, of blocks and of neither: those
    /// of the kind of own tasks whose key is the task's identifier.
    func links(in context: ModelContext) throws -> [IssueLink] {
        try IssueLink.links(to: id.uuidString, of: .ownTasks, in: context)
    }
}

extension IssueLink {
    /// Every link to the issue `key` of a tracker of `kind`, of entries, of blocks and of neither.
    static func links(to key: String, of kind: TrackerKind, in context: ModelContext) throws -> [IssueLink] {
        let kind: String? = kind.rawValue
        return try context.fetch(FetchDescriptor<IssueLink>(
            predicate: #Predicate { $0.trackerKindRaw == kind && $0.key == key },
        ))
    }
}

public extension Project {
    /// The tracker of the project's own tasks as they are now, or `nil`
    /// while the project does not use them, see ``usesOwnTasks``.
    var ownTaskTracker: OwnTaskTracker? {
        usesOwnTasks ? OwnTaskTracker(tasks: ownTasks ?? []) : nil
    }

    /// The project's open own tasks, by title, which a block naming it may
    /// be started on. None while it does not use own tasks.
    var openTasks: [OwnTask] {
        guard usesOwnTasks else { return [] }
        return (ownTasks ?? []).filter { $0.state == .open }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

public extension OwnTask {
    /// The workspace whose block Start block in the task's detail starts on
    /// the task, at its default length and rhythm, naming its project: the
    /// project's, while the task is open, the workspace is not archived, and
    /// the project uses own tasks and is offered there, see
    /// ``ProjectRoster/offered(in:)``, so its time is tracked. `nil` otherwise,
    /// and the detail offers no Start block.
    var startWorkspace: Workspace? {
        guard state == .open, let project, project.usesOwnTasks, let workspace = project.workspace,
              !workspace.isArchived, ProjectRoster.offered(in: workspace).contains(project)
        else { return nil }
        return workspace
    }
}

/// The adapter of a project's own tasks, which live in the app.
///
/// It answers from a copy of the tasks as plain values, made when it is
/// made, so it reads no store and goes to any actor. Make a new one to see
/// a change. It lists the open tasks, searches and looks up open and done
/// ones, and keeps no time. Tasks are made and changed through
/// ``OwnTaskRoster``, which its ``TrackerCapability/createAndEdit`` offers.
public struct OwnTaskTracker: IssueTracking {
    /// One task as the tracker answers from it.
    private struct Listed {
        let issue: Issue
        let id: UUID
        let reference: String?
        let isOpen: Bool
    }

    /// What own tasks can do, see ``TrackerKind/capabilities``.
    public let capabilities = TrackerKind.ownTasks.capabilities
    /// The tasks, by title.
    private let tasks: [Listed]

    /// The tracker of `tasks`, as they are now.
    public init(tasks: [OwnTask]) {
        self.tasks = tasks
            .map { Listed(issue: $0.issue, id: $0.id, reference: $0.reference, isOpen: $0.state == .open) }
            .sorted { $0.issue.title.localizedStandardCompare($1.issue.title) == .orderedAscending }
    }

    /// Accepts at once: own tasks need no sign-in.
    public func checkSignIn() async throws {}

    /// Throws ``IssueTrackerError/unsupported(_:)``: own tasks have no scopes.
    public func scopes() async throws -> [TrackerScope] {
        throw IssueTrackerError.unsupported(.listScopes)
    }

    /// The open tasks, by title.
    public func myIssues() async throws -> [Issue] {
        tasks.filter(\.isOpen).map(\.issue)
    }

    /// The tasks, open and done, whose title or reference holds `text`, in
    /// any case, by title. Blank text matches none.
    public func search(_ text: String) async throws -> [Issue] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return tasks.filter { task in
            task.issue.title.localizedStandardContains(text) || task.reference?.localizedStandardContains(text) == true
        }
        .map(\.issue)
    }

    /// The task, open or done, whose identifier is `reference`, or `nil`
    /// when there is none.
    public func issue(for reference: String) async throws -> Issue? {
        guard let id = Self.id(in: reference) else { return nil }
        return tasks.first { $0.id == id }?.issue
    }

    /// Whether `reference` is a task's identifier, the only thing
    /// ``issue(for:)`` looks up.
    public func canLookUp(_ reference: String) -> Bool {
        Self.id(in: reference) != nil
    }

    private static func id(in reference: String) -> UUID? {
        UUID(uuidString: reference.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
