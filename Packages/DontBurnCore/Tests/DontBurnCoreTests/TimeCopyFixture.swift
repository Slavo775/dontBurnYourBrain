@testable import DontBurnCore
import Foundation
import SwiftData
import Testing

/// The desk with Acme's Web shop on Jira, whose time also goes to the project
/// Acme web of the Tasks app from nine's day on.
@MainActor
struct CopyDesk {
    let desk: TasksAppDesk

    init(copies: Bool = true) throws {
        desk = try TasksAppDesk()
        if copies {
            try copy(webShop)
        }
    }

    var webShop: Project {
        desk.desk.webShop
    }

    var app: StandInTasksApp {
        desk.app
    }

    var roster: TimeCopyRoster {
        TimeCopyRoster(context: desk.context)
    }

    /// Where the time of Web shop also goes, or `nil` for nowhere.
    func place() throws -> TimeCopyPlace? {
        try TimeCopyRoster.place(
            of: webShop, in: desk.account, among: desk.context.fetch(FetchDescriptor<TimeCopyPlace>()),
        )
    }

    /// Why time of Web shop could not be written, the latest day's, or `nil` when all of it is there.
    func failure() throws -> WorklogFailure? {
        let copies = try desk.context.fetch(FetchDescriptor<TimeCopy>(sortBy: [SortDescriptor(\.day, order: .reverse)]))
        return copies.first { $0.projectID == webShop.id && $0.failure != nil }?.failure
    }

    /// The choice of where the time of Web shop also goes.
    func choice() -> TimeCopyChoice {
        TimeCopyChoice(for: webShop, into: desk.account, in: desk.context, calendar: prague) { try app.tracker() }
    }

    /// Has the time of `project` go to `scope` there from the day of `now` on.
    func copy(_ project: Project, to scope: String = "acme-web", at now: Date = nine) throws {
        try roster.start(project, in: scope, of: desk.account, at: now, calendar: prague)
    }

    /// An entry of `project` from `start` to `end` minutes after nine, on `issue`.
    @discardableResult
    func entry(
        _ start: Double, _ end: Double?, on issue: DontBurnCore.Issue?, of project: Project? = nil,
        kind: TimeEntryKind = .work, note: String = "",
    ) throws -> TimeEntry {
        let project = project ?? webShop
        let entry = try insert(
            desk.context, project.workspace, at(start), end.map { at($0) }, kind: kind, project: project, note: note,
        )
        try entry.link(fitting: issue)
        try desk.context.save()
        return entry
    }

    /// The tasks made there: the title, the end of each link, and the hours as `15 10:00 39 Read the log`.
    func made() -> [String] {
        app.change { state in
            state.tasks.dropFirst(5).map { task in
                let links = task.links.map { String($0.split(separator: "/").last ?? "") }
                let time = task.time.map { entry in
                    let who = entry.kind == "agent" ? "agents" : ""
                    return ["\(entry.day.suffix(2)) \(entry.start) \(entry.minutes)", who, entry.note]
                        .filter { !$0.isEmpty }.joined(separator: " ")
                }
                return ([task.title] + links + time.sorted()).joined(separator: ", ")
            }
        }
    }
}
