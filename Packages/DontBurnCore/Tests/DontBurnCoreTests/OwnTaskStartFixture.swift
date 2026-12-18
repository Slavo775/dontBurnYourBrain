@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

// Card #211's desk: card #210's, with the sample's own tasks. Data platform
// (Globex, own tasks alone) has "Retry the nightly import" (GLX-101), "Write
// up the warehouse schema" (an https reference), "Tidy the import
// dashboards" (no reference) and "Set up the staging database" (GLX-97),
// which is done. Web shop (Acme, beside its Jira) has "Update the footer
// links" (no reference). Globex's default block is 45 minutes, Acme's 60.

/// An in-memory store with the sample workspaces, projects and own tasks above.
struct TaskStartDesk {
    let tasks: TaskDesk
    let retry: OwnTask
    let schema: OwnTask
    let dashboards: OwnTask
    let staging: OwnTask
    let footer: OwnTask

    init() throws {
        tasks = try TaskDesk()
        retry = try tasks.task("Retry the nightly import", reference: "GLX-101", in: tasks.dataPlatform)
        schema = try tasks.task(
            "Write up the warehouse schema", reference: "https://example.com/tickets/42", in: tasks.dataPlatform,
        )
        dashboards = try tasks.task("Tidy the import dashboards", in: tasks.dataPlatform)
        staging = try tasks.task("Set up the staging database", reference: "GLX-97", in: tasks.dataPlatform)
        try tasks.roster.mark(staging, as: .done)
        footer = try tasks.task("Update the footer links", in: tasks.webShop)
    }

    var desk: Desk {
        tasks.issues.desk
    }

    var context: ModelContext {
        tasks.context
    }

    var engine: TimerEngine {
        desk.engine
    }

    var dataPlatform: Project {
        tasks.dataPlatform
    }

    var webShop: Project {
        tasks.webShop
    }

    /// The command bar's rows for `text` with nothing running, before the
    /// starts on own tasks are put in: what the bar listed before card #211.
    func commandRows(_ text: String, dayOff: DayOff? = nil) -> [BarResult] {
        BarCommand.commands(for: text, in: desk.workspaces).flatMap {
            $0.results(in: .idle, dueBreakMinutes: nil, lastBreakMinutes: 15, dayOff: dayOff)
        }
    }

    /// The command bar's rows for `text` with nothing running, with the
    /// starts on own tasks put in, as the bar lists them.
    func barRows(_ text: String, dayOff: DayOff? = nil) -> [BarResult] {
        BarCommand.addingTaskStarts(
            for: text, in: desk.workspaces, to: commandRows(text, dayOff: dayOff), dayOff: dayOff,
        )
    }

    /// Switches own tasks off for every project, as Settings does. Their tasks stay.
    func switchOwnTasksOff() throws {
        for project in [dataPlatform, webShop, tasks.issues.mobileApp] {
            project.usesOwnTasks = false
        }
        try context.save()
    }
}

/// The bar's start of `workspace` for `minutes` on `task`.
func taskStart(_ workspace: Workspace, _ minutes: Int, on task: OwnTask, timeOff: WorkspaceOff? = nil) -> BarResult {
    BarResult(.start(workspace, minutes: minutes, issue: .task(task)), timeOff: timeOff)
}

/// The bar's same start without the issue, which ⌘ Return takes.
func startWithout(_ workspace: Workspace, _ minutes: Int, timeOff: WorkspaceOff? = nil) -> BarResult {
    BarResult(.startWithoutIssue(workspace, minutes: minutes), timeOff: timeOff)
}
