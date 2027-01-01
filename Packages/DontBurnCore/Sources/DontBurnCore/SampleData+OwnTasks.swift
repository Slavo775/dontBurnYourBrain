#if DEBUG
import Foundation
import SwiftData

public extension SampleData {
    /// Gives the sample projects own tasks, and some of them time.
    ///
    /// Data platform, in Globex, uses own tasks alone, and Web shop, in
    /// Acme, uses them beside Acme's Jira. Data platform has "Retry the
    /// nightly import", `GLX-101`, "Write up the warehouse schema", whose
    /// reference is an `https` address, and "Tidy the import dashboards",
    /// with no reference, all open, and "Set up the staging database",
    /// `GLX-97`, done. Web shop has "Update the footer links", open, with
    /// no reference and no time.
    ///
    /// Data platform's newest history entries, which named `GLX-88` typed by
    /// hand, name its tasks instead, newest first: two "Retry the nightly
    /// import", two "Write up the warehouse schema", one "Tidy the import
    /// dashboards", and the eighth "Set up the staging database". No entry is
    /// added, so every day keeps its totals. Call it after
    /// ``seedHistory(into:now:calendar:)``, which adds them.
    static func seedOwnTasks(into context: ModelContext) throws {
        let projects = try context.fetch(FetchDescriptor<Project>())
        guard let dataPlatform = projects.first(where: { $0.name == "Data platform" }),
              let webShop = projects.first(where: { $0.name == "Web shop" })
        else { return }
        dataPlatform.usesOwnTasks = true
        webShop.usesOwnTasks = true
        let roster = OwnTaskRoster(context: context)
        let retry = try roster.create(
            title: "Retry the nightly import", reference: "GLX-101",
            note: "Three tries, a minute apart, before it gives up.", in: dataPlatform,
        )
        let schema = try roster.create(
            title: "Write up the warehouse schema", reference: "https://example.com/tickets/42",
            note: "Tables first, then the views.\nKeep it to one page.", in: dataPlatform,
        )
        let dashboards = try roster.create(title: "Tidy the import dashboards", in: dataPlatform)
        let staging = try roster.create(title: "Set up the staging database", reference: "GLX-97", in: dataPlatform)
        try roster.mark(staging, as: .done)
        try roster.create(
            title: "Update the footer links", note: "The new imprint page and the support address.", in: webShop,
        )

        let entries = finishedEntries(of: dataPlatform)
        let tasks = [0: retry, 1: retry, 2: schema, 3: schema, 4: dashboards, 7: staging]
        for (index, task) in tasks where index < entries.count {
            try entries[index].link(fitting: task.issue)
        }
        try context.save()
    }

    /// Gives "Retry the nightly import" time from all three sources, by the
    /// timer, by hand and from AI, in the week of `now` and in the month
    /// before it, in `calendar`, for Report mode and the task's detail.
    ///
    /// Data platform's newest history entry, already on the task, becomes
    /// one typed by hand, and the next, also on it, stays the timer's. AI
    /// time of 45 minutes is accepted onto the task for the day of `now`,
    /// from an hour before `now`, or from midnight when that is earlier. In
    /// the month before, Data platform's newest history entry that names no
    /// task is put on it, by the timer, with 30 minutes of AI time from its
    /// end that day, and the next such entry too, by hand. No entry is added,
    /// so every day keeps its totals. Call it after
    /// ``seedOwnTasks(into:)``.
    static func seedTaskSources(into context: ModelContext, now: Date, calendar: Calendar) throws {
        guard let project = try context.fetch(FetchDescriptor<Project>()).first(where: { $0.name == "Data platform" }),
              let retry = project.ownTasks?.first(where: { $0.reference == "GLX-101" })
        else { return }
        let entries = finishedEntries(of: project)
        if let newest = entries.first, newest.issueLink?.key == retry.id.uuidString {
            newest.source = .manual
        }
        let today = calendar.startOfDay(for: now)
        accept(45, on: retry, day: today, from: max(today, now.addingTimeInterval(-3600)), in: context)

        let lastMonth = HistoryRange(.month, containing: now, calendar: calendar).previous(calendar: calendar)
        let earlier = entries.filter { entry in
            entry.issueLink?.trackerKind != .ownTasks && lastMonth.start <= entry.start && entry.start < lastMonth.end
        }
        for (index, entry) in earlier.prefix(2).enumerated() {
            try entry.link(fitting: retry.issue)
            if index == 1 {
                entry.source = .manual
            } else if let end = entry.end {
                accept(30, on: retry, day: calendar.startOfDay(for: entry.start), from: end, in: context)
            }
        }
        try context.save()
    }

    /// Data platform's finished entries, newest first.
    private static func finishedEntries(of project: Project) -> [TimeEntry] {
        (project.entries ?? []).filter { $0.end != nil }.sorted { $0.start > $1.start }
    }

    /// Stores `minutes` of AI time accepted onto `task` for `day`, from `start`.
    private static func accept(
        _ minutes: Int, on task: OwnTask, day: Date, from start: Date, in context: ModelContext,
    ) {
        guard let project = task.project else { return }
        let accepted = AcceptedProposal(day: day, projectID: project.id, issueKey: task.id.uuidString)
        accepted.minutes = minutes
        accepted.start = start
        context.insert(accepted)
    }
}
#endif
