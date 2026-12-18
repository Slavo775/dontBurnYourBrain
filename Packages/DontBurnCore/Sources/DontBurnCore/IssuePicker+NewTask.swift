import Foundation

/// The picker's New task page: "New task…" opens it with the typed text as
/// the title, Back or Escape goes back to the list, and Add or Return adds an
/// own task to ``IssuePicker/taskProject`` and takes it, as choosing its line
/// would.
public extension IssuePicker {
    /// What taking `row` hands on to the picker's owner, as a click or
    /// Return does: the line itself, or `nil` for "New task…", which opens
    /// the New task page here, its title the typed text, trimmed, and its
    /// reference empty.
    func choose(_ row: Row) -> Row? {
        guard row == .newTask else { return row }
        if taskProject != nil {
            newTask = NewTask(title: text.trimmingCharacters(in: .whitespacesAndNewlines))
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
}

public extension IssuePicker {
    /// Why the New task page's Add made no task.
    enum NewTaskRefusal: Equatable, Sendable {
        /// The title is blank, see ``OwnTaskError/emptyTitle``.
        case emptyTitle
        /// The store could not save the task.
        case notSaved
    }

    /// What the New task page holds, see ``IssuePicker/newTask``.
    struct NewTask: Equatable, Sendable {
        /// The title, which opens as the typed text.
        public var title: String
        /// The reference, which opens empty.
        public var reference = ""
        /// Why the latest Add made no task, or `nil`.
        public internal(set) var refusal: NewTaskRefusal?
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
