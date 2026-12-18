@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #210's desk: card #109's, with own tasks on Web shop beside its Jira
// and on Mobile app alone, and Globex's Data platform with own tasks alone.
// Personal's Reading, whose time is not tracked, does not use them.

/// An in-memory store with the sample workspaces and the projects above.
struct TaskDesk {
    let issues: IssueDesk
    let dataPlatform: Project

    init() throws {
        issues = try IssueDesk()
        dataPlatform = Project(name: "Data platform", workspace: issues.desk.globex)
        issues.context.insert(dataPlatform)
        issues.webShop.usesOwnTasks = true
        issues.mobileApp.usesOwnTasks = true
        dataPlatform.usesOwnTasks = true
        try issues.context.save()
    }

    var context: ModelContext {
        issues.context
    }

    var roster: OwnTaskRoster {
        OwnTaskRoster(context: context)
    }

    var webShop: Project {
        issues.webShop
    }

    /// An open task of `project` named `title`, with `reference`.
    @discardableResult
    func task(_ title: String, reference: String = "", in project: Project) throws -> OwnTask {
        try roster.create(title: title, reference: reference, in: project)
    }

    /// An entry of `task`'s project from `start` to `end`, or running when
    /// `end` is `nil`, naming the task.
    @discardableResult
    func entry(
        on task: OwnTask, _ start: Date, _ end: Date?, kind: TimeEntryKind = .work, source: TimeEntrySource = .timer,
        note: String = "",
    ) throws -> TimeEntry {
        let entry = try insert(
            context, task.project?.workspace, start, end, kind: kind, project: task.project, note: note,
            source: source,
        )
        try entry.link(fitting: task.issue)
        try context.save()
        return entry
    }

    /// The Tasks page's list at `now` with Prague's calendar.
    func list(_ filter: OwnTaskList.Filter = .all, search: String = "", now: Date = at(120)) throws -> OwnTaskList {
        try OwnTaskList(in: context, filter: filter, search: search, now: now, calendar: prague)
    }

    /// The detail's intervals of `task` at `now` with Prague's calendar.
    func intervals(of task: OwnTask, now: Date = at(120)) throws -> OwnTaskIntervals {
        try OwnTaskIntervals(task, in: context, now: now, calendar: prague)
    }
}

/// The links of the own tasks' kind in the store, read through a new context.
func ownTaskLinks(_ container: ModelContainer) throws -> [IssueLink] {
    let kind: String? = TrackerKind.ownTasks.rawValue
    return try ModelContext(container).fetch(FetchDescriptor<IssueLink>(
        predicate: #Predicate { $0.trackerKindRaw == kind },
    ))
}

/// The titles of the rows of `list`, in order.
func titles(_ list: OwnTaskList) -> [String] {
    list.rows.map(\.task.title)
}
