#if DEBUG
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
#endif
