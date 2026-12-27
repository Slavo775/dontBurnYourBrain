import Foundation
import SwiftData

/// The neutral sample set for previews, tests and screenshots: Acme, Globex and Personal.
public enum SampleData {
    /// Whether a launch argument's value turns the sample data on, such as `YES` in `-DontBurnSampleData YES`.
    ///
    /// The value is input from outside the app. Only `YES`, `true` and `1`,
    /// in any case, turn it on. Anything else, or no value, leaves it off.
    public static func isRequested(by raw: String?) -> Bool {
        guard let raw, raw.utf8.count <= 4 else { return false }
        return ["yes", "true", "1"].contains(raw.lowercased())
    }

    /// His last break notes with the sample data, newest first, which
    /// "Break for" offers as quick picks. See ``BreakNote``.
    public static let breakNotes = ["Lunch", "Walk"]

    /// The sample issues, all in Acme's Jira, which ``SampleIssueTracker`` serves.
    public static let issues = [
        Issue(
            trackerKind: .jira, key: "ACM-412", title: "Checkout redirect loops on the payment page",
            webAddress: URL(string: "https://acme.example/browse/ACM-412"),
        ),
        Issue(
            trackerKind: .jira, key: "ACM-415", title: "Order history shows the wrong currency",
            webAddress: URL(string: "https://acme.example/browse/ACM-415"),
        ),
        Issue(
            trackerKind: .jira, key: "ACM-398", title: "Release checklist for the mobile app",
            webAddress: URL(string: "https://acme.example/browse/ACM-398"),
        ),
    ]

    /// Issues in Acme's Jira assigned to someone else, which the sample Jira
    /// tracker finds by search and lookup only, so the issue picker has
    /// something to find beyond the user's own.
    public static let otherIssues = [
        Issue(
            trackerKind: .jira, key: "ACM-436", title: "Payment page times out on slow networks",
            webAddress: URL(string: "https://acme.example/browse/ACM-436"),
        ),
        Issue(
            trackerKind: .jira, key: "ACM-441", title: "Saved payment methods are not shown",
            webAddress: URL(string: "https://acme.example/browse/ACM-441"),
        ),
        Issue(
            trackerKind: .jira, key: "ACM-447", title: "Refunds show the payment date, not the refund date",
            webAddress: URL(string: "https://acme.example/browse/ACM-447"),
        ),
    ]

    /// The sample projects in Acme's Jira, which ``SampleIssueTracker`` serves
    /// as its scopes. Web shop's scope is the first.
    public static let trackerScopes = [
        TrackerScope(id: "ACM", name: "Acme Web Shop"),
        TrackerScope(id: "ACMAPP", name: "Acme Mobile App"),
    ]

    /// The cards of the sample Trello account, all on its Side project board.
    public static let trelloCards = [
        Issue(
            trackerKind: .trello, key: "#12", title: "Sketch the landing page",
            webAddress: URL(string: "https://trello.com/c/SmpLe012"),
        ),
        Issue(
            trackerKind: .trello, key: "#14", title: "Write the onboarding notes",
            webAddress: URL(string: "https://trello.com/c/SmpLe014"),
        ),
    ]

    /// The boards of the sample Trello account, by name, which its sample
    /// tracker lists as its scopes. Side project's board is the second.
    public static let trelloBoards = [
        TrackerScope(id: "5a0000000000000000000b02", name: "Reading list"),
        TrackerScope(id: "5a0000000000000000000b01", name: "Side project"),
    ]

    /// The tracker that serves a sample account of `kind` with no network:
    /// Acme's Jira, which also finds ``otherIssues`` and starts with
    /// ``sentWorklogs``, the Trello account's boards and cards, which keeps
    /// no time, or the Tasks app's projects and tasks, with no program. Each
    /// can do what its kind can, ``TrackerKind/capabilities``. Each call gives
    /// a new tracker, whose worklogs are its own. Own tasks have no account,
    /// so theirs has no task.
    public static func tracker(for kind: TrackerKind) -> any IssueTracking {
        switch kind {
        case .jira:
            SampleIssueTracker(capabilities: kind.capabilities, others: otherIssues, worklogs: sentWorklogs)
        case .trello:
            SampleIssueTracker(capabilities: kind.capabilities, issues: trelloCards, scopes: trelloBoards)
        case .tasksApp:
            tasksAppTracker
        case .ownTasks:
            OwnTaskTracker(tasks: [])
        }
    }

    /// Inserts the sample set into `context` and saves it.
    ///
    /// Every block and entry is placed relative to `now`: finished entries in
    /// the hours before it, one manual entry a day before it, and planned
    /// blocks after it, where the plan allows them, see
    /// ``plannedStarts(after:minutes:calendar:)``. Nothing is running. The presets the app comes with are
    /// there too, and no workspace names one. Web shop has a Jira account, and
    /// its done block and two work entries link ``issues``. Side project has a
    /// Trello account on its board, and links nothing. Acme works 7:00 to
    /// 9:00 and Globex 9:00 to 17:00, and Personal has no hours of its own.
    /// With a `calendar`, the plan has a lunch break, see ``lunch(on:in:)``,
    /// and the planned blocks keep clear of it and of the sample meetings of
    /// `now`'s day in it, as the app's sample calendar shows them.
    public static func seed(into context: ModelContext, now: Date, calendar: Calendar? = nil) throws {
        try FocusPreset.seedDefaults(into: context)
        func minutes(_ value: Int) -> Date {
            now.addingTimeInterval(TimeInterval(value * 60))
        }

        let acme = Workspace(name: "Acme", color: .teal, sortOrder: 0)
        let globex = Workspace(name: "Globex", color: .indigo, sortOrder: 1)
        let personal = Workspace(name: "Personal", color: .ochre, sortOrder: 2)
        personal.breaksCount = false
        // Personal has no hours of its own, so it works the day's.
        acme.workingHours = WorkingHours(start: 7 * 60, end: 9 * 60)
        globex.workingHours = WorkingHours(start: 9 * 60, end: 17 * 60)

        let webShop = Project(name: "Web shop", workspace: acme)
        let mobileApp = Project(name: "Mobile app", workspace: acme, sortOrder: 1)
        let dataPlatform = Project(name: "Data platform", workspace: globex)
        let sideProject = Project(name: "Side project", workspace: personal)
        let reading = Project(name: "Reading", workspace: personal, isTimeTracked: false, sortOrder: 1)
        let (acmeTracker, personalTrello) = trackerAccounts(for: webShop, sideProject)

        let acmeBlock = TimeBlock(workspace: acme, plannedStart: minutes(-180), plannedMinutes: 90, state: .done)
        try acmeBlock.assign(webShop)
        try acmeBlock.link(issues[0], from: acmeTracker)
        let planned = plannedStarts(after: now, minutes: [60, 45], calendar: calendar)
        let globexBlock = TimeBlock(workspace: globex, plannedStart: planned[0], plannedMinutes: 60)
        try globexBlock.assign(dataPlatform)
        let personalBlock = TimeBlock(workspace: personal, plannedStart: planned[1], plannedMinutes: 45)
        try personalBlock.assign(sideProject)

        let work = TimeEntry(workspace: acme, start: minutes(-180), end: minutes(-130), block: acmeBlock)
        try work.assign(webShop)
        try work.link(issues[0], from: acmeTracker)
        let pause = TimeEntry(workspace: acme, start: minutes(-130), end: minutes(-120), kind: .break, block: acmeBlock)
        let moreWork = TimeEntry(workspace: acme, start: minutes(-120), end: minutes(-90), block: acmeBlock)
        try moreWork.assign(webShop)
        try moreWork.link(issues[1], from: acmeTracker)
        // Ends an hour before `now`, so no ``TimerScenario`` block, which
        // starts at most an hour before it, overlaps the meeting.
        let meeting = TimeEntry(
            workspace: globex, start: minutes(-90), end: minutes(-60), kind: .meeting, source: .calendar,
        )
        // A day earlier, so History has something to show. A day before
        // `now` and more is always before today's midnight.
        let day = 24 * 60
        let manual = TimeEntry(
            workspace: acme, start: minutes(-day - 300), end: minutes(-day - 240), source: .manual,
            note: "Release checklist",
        )
        try manual.assign(mobileApp)

        let models: [any PersistentModel] = [
            acme, globex, personal, acmeTracker, personalTrello,
            webShop, mobileApp, dataPlatform, sideProject, reading,
            acmeBlock, globexBlock, personalBlock,
            work, pause, moreWork, meeting, manual,
        ] + lunchBreak(on: now, in: calendar)
        for model in models {
            context.insert(model)
        }
        try context.save()
    }

    /// Where planned blocks of `minutes` each start, in turn: from two hours
    /// after `now`, past the running block of every ``TimerScenario``, and
    /// half an hour after the block before, each at the first quarter hour
    /// clear of every timed sample meeting of `now`'s day in `calendar`,
    /// counted or not, and of the lunch break, so the plan allows it and no
    /// meeting shares its lane. Without a calendar there are no meetings and
    /// no lunch to keep clear of.
    static func plannedStarts(after now: Date, minutes: [Int], calendar: Calendar?) -> [Date] {
        let busy = calendar.map { calendar in
            meetings(on: now, in: calendar).filter { !$0.isAllDay }.map { DateInterval(start: $0.start, end: $0.end) }
                + (lunch(on: now, in: calendar).map { [$0] } ?? [])
        } ?? []
        // Every time zone in use lies a whole number of quarter hours off UTC.
        func quarter(_ date: Date) -> Date {
            Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 900).rounded(.up) * 900)
        }
        var from = now.addingTimeInterval(2 * 60 * 60)
        return minutes.map { minutes in
            let length = TimeInterval(minutes * 60)
            var start = quarter(from)
            while let taken = busy.first(where: { $0.start < start + length && $0.end > start }) {
                start = quarter(taken.end)
            }
            from = start + length + 30 * 60
            return start
        }
    }

    /// The sample's lunch break on the day of `now` in `calendar`: from 12:00
    /// for an hour, between the sample's morning meetings and its afternoon
    /// ones. `nil` when the calendar has no such time that day.
    static func lunch(on now: Date, in calendar: Calendar) -> DateInterval? {
        calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now)
            .map { DateInterval(start: $0, duration: 60 * 60) }
    }

    /// The planned break "Lunch" of ``lunch(on:in:)``, or none without a
    /// `calendar` or such a time.
    private static func lunchBreak(on now: Date, in calendar: Calendar?) -> [TimeBlock] {
        guard let lunch = calendar.flatMap({ lunch(on: now, in: $0) }) else { return [] }
        return [TimeBlock(.break, plannedStart: lunch.start, plannedMinutes: Int(lunch.duration / 60), note: "Lunch")]
    }

    /// The sample accounts, given to their projects: Acme's Jira to `webShop`,
    /// on its ACM project, and a Trello account to `sideProject`, on its
    /// board. The other projects keep the case without a tracker.
    private static func trackerAccounts(
        for webShop: Project, _ sideProject: Project,
    ) -> (acme: TrackerAccount, personal: TrackerAccount) {
        let acme = TrackerAccount(kind: .jira, baseAddress: "https://acme.example", displayName: "Acme Jira")
        webShop.trackerAccount = acme
        webShop.trackerScope = "ACM"
        let personal = TrackerAccount(
            kind: .trello, baseAddress: TrelloTracker.defaultAddress, displayName: "Personal Trello",
        )
        sideProject.trackerAccount = personal
        sideProject.trackerScope = trelloBoards[1].id
        return (acme, personal)
    }

    /// The sample projects' folders, below the sample root, by project name.
    ///
    /// `acme-web/mobile` lies inside `acme-web`, so the deepest folder's
    /// project, Mobile app, wins there. Reading has no folder, until sample
    /// sessions need one, see ``SessionScenario/folders``.
    public static let folders = [
        "Web shop": ["code/acme-web"],
        "Mobile app": ["code/acme-mobile", "code/acme-web/mobile"],
        "Data platform": ["code/globex-data"],
        "Side project": ["code/side-project"],
    ]

    /// Makes the sample folders on disk below `root` and gives them to the
    /// sample projects in `projects`, recording them in `context`, a context
    /// of the local store.
    ///
    /// They are ``folders``, unless others are given, such as
    /// ``SessionScenario/folders``. Pass a temporary `root`, so no real folder
    /// ever shows, and a local store in memory, so nothing reaches the store on
    /// disk.
    public static func seedFolders(
        _ folders: [String: [String]] = folders, into context: ModelContext, projects: ModelContext, root: URL,
    ) throws {
        let all = try projects.fetch(FetchDescriptor<Project>())
        let store = ProjectFolders(context: context)
        for project in all {
            for folder in folders[project.name] ?? [] {
                let url = root.appending(path: folder, directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                try store.add(url.path(percentEncoded: false), to: project, among: all)
            }
        }
    }
}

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
