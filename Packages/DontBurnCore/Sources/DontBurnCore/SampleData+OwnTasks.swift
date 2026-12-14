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

        let entries = (dataPlatform.entries ?? []).filter { $0.end != nil }.sorted { $0.start > $1.start }
        let tasks = [0: retry, 1: retry, 2: schema, 3: schema, 4: dashboards, 7: staging]
        for (index, task) in tasks where index < entries.count {
            try entries[index].link(fitting: task.issue)
        }
        try context.save()
    }
}
