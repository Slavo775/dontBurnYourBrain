#if DEBUG
import Foundation
import SwiftData

public extension SampleData {
    /// Adds finished entries on each of the 35 days before the day of `now`,
    /// which always hold last week and the month so far, so History has full
    /// weeks and a month to show.
    ///
    /// Weekdays hold Acme and Globex work with and without projects, an Acme
    /// break and on Mondays and Wednesdays a Globex meeting. Tuesday and
    /// Thursday evenings hold Personal work and a Personal break, which does
    /// not count. Saturday is empty, and Sunday holds a little Personal work.
    /// Three days back a Personal entry crosses midnight, and the latest
    /// weekday's first Acme entry has a note with a comma, quotes and a line
    /// break. Web shop's entries name `ACM-412` from Acme's Jira, Mobile
    /// app's `ACM-413` and Data platform's `GLX-88`, both typed by hand, so
    /// History has totals per issue. Hours are read in `calendar`.
    ///
    /// Call it after ``seed(into:now:)``. An entry that would overlap one
    /// already there, or end in the three hours before `now`, where the sample
    /// set's own entries and the ``TimerScenario`` blocks lie, is left out.
    static func seedHistory(into context: ModelContext, now: Date, calendar: Calendar) throws {
        let workspaces = try Dictionary(
            context.fetch(FetchDescriptor<Workspace>()).map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first },
        )
        guard let acme = workspaces["Acme"], let globex = workspaces["Globex"], let personal = workspaces["Personal"]
        else { return }
        let projects = try context.fetch(FetchDescriptor<Project>())
        let existing = try context.fetch(FetchDescriptor<TimeEntry>())
        let clearFrom = now.addingTimeInterval(-3 * 3600)
        let today = calendar.startOfDay(for: now)

        // Adds an entry from `time`, an hour and a minute of `day`, unless it is left out.
        @discardableResult
        func add(
            _ workspace: Workspace, _ projectName: String?, _ day: Date, _ time: (Int, Int), _ minutes: Int,
            kind: TimeEntryKind = .work, source: TimeEntrySource = .timer, note: String = "",
        ) throws -> Bool {
            guard let start = calendar.date(bySettingHour: time.0, minute: time.1, second: 0, of: day),
                  let end = calendar.date(byAdding: .minute, value: minutes, to: start),
                  end <= clearFrom,
                  !existing.contains(where: { $0.start < end && ($0.end ?? .distantFuture) > start })
            else { return false }
            let entry = TimeEntry(workspace: workspace, start: start, end: end, kind: kind, source: source, note: note)
            try name(entry, projectNamed: projectName, among: projects)
            context.insert(entry)
            return true
        }

        // The most recent weekday's first entry gets the note a CSV file must quote.
        var note = "Checkout, \"the redirect\" again\nthen the notes"
        for back in 1 ... 35 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            // 1 is Sunday and 7 Saturday, whatever the first weekday.
            let weekday = calendar.component(.weekday, from: day)
            if weekday == 1 {
                try add(personal, "Side project", day, (10, 0), 90)
            }
            if (2 ... 6).contains(weekday) {
                note = try add(acme, weekday % 2 == 0 ? "Web shop" : "Mobile app", day, (9, 0), 90, note: note)
                    ? "" : note
                try add(acme, nil, day, (10, 30), 15, kind: .break)
                try add(acme, nil, day, (10, 45), 90 - back % 3 * 15)
                if weekday == 2 || weekday == 4 {
                    try add(globex, nil, day, (13, 0), 30, kind: .meeting, source: .calendar)
                }
                try add(globex, "Data platform", day, (13, 30), 120 + back % 4 * 15)
                if weekday == 3 || weekday == 5 {
                    try add(personal, "Side project", day, (20, 0), 60)
                    try add(personal, nil, day, (21, 0), 15, kind: .break)
                }
            }
            if back == 3 {
                try add(personal, "Side project", day, (23, 15), 90, source: .manual)
            }
        }
        try context.save()
    }

    /// Adds a day of Web shop time for the time review, two days before the
    /// day of `now`, from 16:00 in `calendar`: 1:19 of work and a 0:12 break,
    /// which counts in Acme, on `ACM-412`, then 0:53 on `ACM-415`, both from
    /// Acme's Jira, then 0:23 with no issue, each right after the one before.
    ///
    /// With Acme's step of 15 minutes, when that day is a Tuesday, Thursday,
    /// Saturday or Sunday, the review shows `ACM-412` at 1:31 going as 1:30,
    /// 0:53 as 1:00 and the 0:23 without an issue, and "Tracked 2:47, to send
    /// 2:30". On a Monday, Wednesday or Friday ``seedHistory(into:now:calendar:)``
    /// adds 9:00 to 10:30 on `ACM-412`, so it shows 3:01 going as 3:00, and
    /// "Tracked 4:17, to send 4:00". When today is a Monday or a Tuesday, that
    /// day lies in last week, so the window's last-week total for Acme holds
    /// these 2:47 too.
    ///
    /// Call it after ``seed(into:now:)``. Nothing the sample set or its
    /// history adds lies on that day between 16:00 and 19:00, at any `now`.
    static func seedReview(into context: ModelContext, now: Date, calendar: Calendar) throws {
        guard let webShop = try context.fetch(FetchDescriptor<Project>()).first(where: { $0.name == "Web shop" }),
              let account = webShop.trackerAccount,
              let day = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now)),
              var start = calendar.date(bySettingHour: 16, minute: 0, second: 0, of: day)
        else { return }
        // Adds `minutes` of `kind` on `issue` right after the entry before.
        func add(_ minutes: Int, _ kind: TimeEntryKind, _ issue: Issue?) throws {
            let end = start.addingTimeInterval(TimeInterval(minutes * 60))
            let entry = TimeEntry(workspace: webShop.workspace, start: start, end: end, kind: kind)
            try entry.assign(webShop)
            if let issue {
                try entry.link(issue, from: account)
            }
            context.insert(entry)
            start = end
        }
        try add(79, .work, issues[0])
        try add(12, .break, issues[0])
        try add(53, .work, issues[1])
        try add(23, .work, nil)
        try context.save()
    }

    /// The issue each sample project's history entries name: Web shop's
    /// from Acme's Jira, the others' typed by hand.
    private static let historyIssues = [
        "Web shop": issues[0],
        "Mobile app": Issue(trackerKind: nil, key: "ACM-413", title: "App icon looks blurry"),
        "Data platform": Issue(trackerKind: nil, key: "GLX-88", title: "Nightly import skips empty files"),
    ]

    /// Names the project called `name` in the entry's workspace, if there is
    /// one, and the issue ``historyIssues`` gives it.
    private static func name(_ entry: TimeEntry, projectNamed name: String?, among projects: [Project]) throws {
        try entry.assign(projects.first { $0.name == name && $0.workspace === entry.workspace })
        try entry.link(fitting: name.flatMap { historyIssues[$0] })
    }
}
#endif
