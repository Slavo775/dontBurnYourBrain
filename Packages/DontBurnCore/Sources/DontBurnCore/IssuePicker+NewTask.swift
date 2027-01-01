import Foundation

/// The picker's New task page: "New task…" opens it with the typed text as
/// the title, Back or Escape goes back to the list, and Add or Return adds
/// the task and takes it, as choosing its line would: an own task of
/// ``IssuePicker/taskProject``, or, without one, an issue in the tracker.
public extension IssuePicker {
    /// What taking `row` hands on to the picker's owner, as a click or
    /// Return does: the line itself, or `nil` for "New task…", which opens
    /// the New task page here, its title the typed text, trimmed, and its
    /// reference empty.
    func choose(_ row: Row) -> Row? {
        guard row == .newTask else { return row }
        if addsTasks {
            newTask = NewTask(title: text.trimmingCharacters(in: .whitespacesAndNewlines))
            newTaskID = UUID()
            newTaskError = nil
        }
        return nil
    }

    /// Goes back from the New task page to the list, as Back and Escape do.
    /// Nothing is made.
    func closeNewTask() {
        newTask = nil
    }

    /// Adds the task the New task page holds, open, to ``taskProject``, as
    /// ``OwnTaskRoster/create(title:reference:note:in:)`` does, closes the
    /// page, and returns the line that picks it, for the picker's owner to
    /// take. Return and Add do this. `nil` while the page does not show, or
    /// when the project is in no store.
    ///
    /// A blank title throws ``OwnTaskError/emptyTitle``, and a store that
    /// cannot save throws its error. Either way the page stays, and says
    /// why in its ``NewTask/refusal``. The task is its own action: once made,
    /// it stays, even when what the picker was for is then cancelled.
    func addNewTask() throws -> Row? {
        guard let task = newTask, let project = taskProject, let context = project.modelContext else { return nil }
        do {
            let made = try OwnTaskRoster(context: context).create(
                title: task.title, reference: task.reference, in: project,
            )
            newTask = nil
            return .issue(made.issue)
        } catch {
            newTask?.refusal = error as? OwnTaskError == .emptyTitle ? .emptyTitle : .notSaved
            throw error
        }
    }

    /// Creates the task the New task page holds in the tracker, closes the
    /// page, and returns the line that picks it, for the picker's owner to
    /// take. `nil` when it was not made, or the page was left meanwhile.
    ///
    /// The page stays when it was not made, with what he typed, and says why
    /// in its ``NewTask/refusal`` and ``newTaskError``. Asked again, the
    /// tracker makes it once, also when it had made it and its answer was
    /// lost. Does nothing while it waits for that answer.
    func createNewTask() async -> Row? {
        guard let task = newTask, !task.isBeingAdded, let adapter else { return nil }
        let draft = IssueDraft(id: newTaskID, title: task.title, reference: task.reference)
        guard !draft.title.isEmpty else {
            newTask?.refusal = .emptyTitle
            return nil
        }
        newTask?.refusal = nil
        newTask?.isBeingAdded = true
        do {
            let made = try await adapter.createIssue(draft)
            guard newTask != nil, newTaskID == draft.id else { return nil }
            newTask = nil
            return .issue(made.withCheckedTitle)
        } catch {
            guard newTask != nil, newTaskID == draft.id else { return nil }
            newTaskError = error
            newTask?.refusal = .notCreated
            newTask?.isBeingAdded = false
            return nil
        }
    }
}

public extension IssuePicker {
    /// Why the New task page's Add made no task.
    enum NewTaskRefusal: Equatable, Sendable {
        /// The title is blank, see ``OwnTaskError/emptyTitle``.
        case emptyTitle
        /// The store could not save the task.
        case notSaved
        /// The tracker did not create it, see ``IssuePicker/newTaskError``.
        case notCreated
    }

    /// What the New task page holds, see ``IssuePicker/newTask``.
    struct NewTask: Equatable, Sendable {
        /// The title, which opens as the typed text.
        public var title: String
        /// The reference, which opens empty.
        public var reference = ""
        /// Why the latest Add made no task, or `nil`.
        public internal(set) var refusal: NewTaskRefusal?
        /// Whether the tracker is creating it now.
        public internal(set) var isBeingAdded = false
    }
}

extension IssuePicker {
    /// The open tasks whose whole reference is `typed`, in any case, as the
    /// command bar matches them, for a picker with no tracker: their lines
    /// come first and the first is selected, above "Use" and the typed key,
    /// which no tracker reads. Empty with a tracker, whose typed key stays
    /// first, as the bar puts a working tracker reading first.
    func referencedTasks(_ typed: String) -> [Issue] {
        guard tracker == nil else { return [] }
        return tasks.filter { $0.reference?.caseInsensitiveCompare(typed) == .orderedSame }.map(\.issue)
    }
}
