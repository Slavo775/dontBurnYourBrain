#if DEBUG
import Foundation

/// A state of the session list the sample data can be put into, for screenshots.
///
/// The sessions are made from hook events laid out relative to the `now` they
/// are given, so with a fixed time the list looks the same on every launch.
public enum SessionScenario: String, CaseIterable, Sendable {
    /// Six sessions: one that needs you, two at work and three idle ones, in
    /// all three sample workspaces and in no project, one of them in Reading,
    /// whose time is not tracked.
    ///
    /// Web shop's agent reported `ACM-412` after `ACM-436`, Mobile app's
    /// owner chose `ACM-413` after its agent's two, Data platform's agent
    /// reported `GLX-88`, and Side project's `#31`, which its Trello board
    /// does not have. Reading and the session in no project have none.
    case list
    /// Those six, five times over, and one in a folder with a very long name.
    case many
    /// No session, and the hook is installed.
    case empty = "none"
    /// No session, and the hook is in no profile.
    case noHook = "no-hook"

    /// The scenario a launch argument's value names, such as `no-hook` in
    /// `-DontBurnSessionState no-hook`, or ``list`` without one.
    ///
    /// The value is input from outside the app. Anything but one of the raw
    /// values, exactly, is ``list`` too.
    public init(launchArgument raw: String?) {
        self = raw.flatMap { $0.utf8.count <= 16 ? Self(rawValue: $0) : nil } ?? .list
    }

    /// What the check of the profiles' hooks finds, so a run with the sample
    /// data reads no profile.
    public var hooks: [HookStatus] {
        self == .noHook ? [.notInstalled] : [.installed]
    }

    /// The folders beside ``SampleData/folders`` that this scenario's sessions
    /// need, by project name. Without sessions there are none, so Reading
    /// stays a project without a folder there.
    public var folders: [String: [String]] {
        samples.isEmpty ? [:] : ["Reading": ["code/reading-notes"]]
    }

    /// The scenario's sessions at `now`, with their folders and profiles below
    /// `root`, the sample root.
    ///
    /// Nothing is read or made on disk. Each session's process ID is above any
    /// that macOS gives out, so it never names a real process. A session in
    /// iTerm2 or Terminal has a made-up tab handle, so its row shows Focus, and
    /// the app sends no Apple event with the sample data. The issues are as
    /// the agents reported them and the owner chose them, before any tracker
    /// was asked about them.
    public func store(root: URL, now: Date) throws -> SessionStore {
        func path(_ folder: String) -> String {
            root.appending(path: folder).path(percentEncoded: false)
        }
        var store = SessionStore()
        for (index, sample) in samples.enumerated() {
            let sessionID = "sample-\(index)"
            let processID = Int32.max - Int32(index)
            for (name, minutesAgo) in sample.events {
                let message = try JSONEncoder().encode([
                    "hook_event_name": name, "session_id": sessionID, "cwd": path(sample.folder),
                ])
                var environment = ["CLAUDE_PID": "\(processID)"]
                environment["CLAUDE_CONFIG_DIR"] = sample.profile.map(path)
                environment["__CFBundleIdentifier"] = sample.terminal?.rawValue
                environment["ITERM_SESSION_ID"] = sample.terminal == .iTerm2
                    ? String(format: "w0t0p0:00000000-0000-4000-8000-%012d", index)
                    : nil
                let tty = sample.terminal == .terminal ? String(format: "ttys9%02d", index) : nil
                let event = try HookEvent(claudeEvent: message, environment: environment) { _ in tty }
                store.apply(event, at: now.addingTimeInterval(-minutesAgo * 60))
            }
            for issue in sample.issues {
                switch issue {
                case let .agent(key, title, address):
                    let report = try IssueReport(key: key, title: title, address: address)
                    store.apply(HookEvent(issue: report, sessionID: sessionID, processID: processID), at: now)
                case let .owner(key, title):
                    store.choose(Issue(trackerKind: nil, key: key, title: title), for: sessionID)
                }
            }
        }
        return store
    }

    /// What this scenario's agents worked on in the hours before `now`, in
    /// `projects`, the sample projects, or nothing without sessions.
    ///
    /// Two Web shop sessions on `ACM-412` at once, 0:45 and 0:20, and one on
    /// `ACM-436`, cut after 0:18; a day earlier 1:40 on `ACM-415`; and 0:30
    /// of Mobile app on `ACM-413`, which keeps no time, so it is never
    /// proposed. With Acme's step of 15 minutes and his own 0:15 each,
    /// Proposed offers 1:15, 0:30 and 2:00. Every stretch has ended. Only
    /// `ACM-412`'s and `ACM-413`'s have the agent's title, so Proposed looks
    /// the others up in Acme's Jira.
    ///
    /// Without an issue, Web shop worked 0:35 on the topic "Fix the checkout
    /// redirect loop" and 0:20 with neither a topic nor a branch, and Data
    /// platform 1:00 on the branch `feat/GLX-101-import-retries`, 0:25 on the
    /// topic "Tidy the dashboards' import filters", and 0:35 on the branch
    /// `fix/GLX-130-warehouse-timeouts`. Data platform proposes them only
    /// while it uses own tasks.
    public func agentTime(projects: [Project], now: Date) -> AgentTimeLog {
        var log = AgentTimeLog()
        guard !samples.isEmpty else { return log }
        for sample in SampleStretch.list {
            guard let project = projects.first(where: { $0.name == sample.project }) else { continue }
            log.stretches.append(WorkStretch(
                sessionID: "sample-\(sample.session)", projectID: project.id, issueKey: sample.key,
                issueTitle: sample.title, summary: sample.summary, branch: sample.branch,
                start: now.addingTimeInterval(-sample.minutesAgo.upperBound * 60),
                end: now.addingTimeInterval(-sample.minutesAgo.lowerBound * 60), isCut: sample.isCut, isOpen: false,
            ))
        }
        return log
    }

    private var samples: [Sample] {
        switch self {
        case .list: Sample.list
        case .many: Array(repeating: Sample.list, count: 5).flatMap(\.self) + [Sample.longName]
        case .empty, .noHook: []
        }
    }

    /// One sample session.
    private struct Sample {
        /// The folder below the sample root.
        let folder: String
        /// The profile folder below the sample root, or `nil` for the default profile.
        let profile: String?
        let terminal: TerminalApp?
        /// The events, earliest first, each with how many minutes ago it came.
        let events: [(name: String, minutesAgo: Double)]
        /// The issues, earliest first, after the events.
        var issues: [SampleIssue] = []

        /// Oldest first, as the store keeps them.
        static let list = [
            Sample(
                folder: "code/scratch", profile: nil, terminal: nil,
                events: [("SessionStart", 200), ("UserPromptSubmit", 190), ("Stop", 185)],
            ),
            Sample(
                folder: "code/acme-web", profile: ".claude-acme", terminal: .iTerm2,
                events: [("SessionStart", 95), ("UserPromptSubmit", 6), ("PermissionRequest", 2)],
                issues: [
                    .agent("ACM-436", "Payment page times out on slow networks", "https://acme.example/browse/ACM-436"),
                    .agent(
                        "ACM-412", "Checkout redirect loops on the payment page", "https://acme.example/browse/ACM-412",
                    ),
                ],
            ),
            Sample(
                folder: "code/acme-mobile", profile: ".claude-acme", terminal: .cursor,
                events: [("SessionStart", 60), ("UserPromptSubmit", 1)],
                issues: [
                    .agent("ACM-398", "Release checklist for the mobile app", "https://acme.example/browse/ACM-398"),
                    .agent(
                        "ACM-412", "Checkout redirect loops on the payment page", "https://acme.example/browse/ACM-412",
                    ),
                    .owner("ACM-413", "App icon looks blurry"),
                ],
            ),
            Sample(
                folder: "code/reading-notes", profile: ".claude-personal", terminal: .iTerm2,
                events: [("SessionStart", 50), ("UserPromptSubmit", 45), ("Stop", 40)],
            ),
            Sample(
                folder: "code/globex-data", profile: ".claude-globex", terminal: .visualStudioCode,
                events: [("SessionStart", 30), ("UserPromptSubmit", 4)],
                issues: [.agent("GLX-88", "Nightly import skips empty files", "https://globex.example/browse/GLX-88")],
            ),
            Sample(
                folder: "code/side-project", profile: ".claude-personal", terminal: .terminal,
                events: [("SessionStart", 12)],
                issues: [.agent("#31", nil, nil)],
            ),
        ]

        static let longName = Sample(
            folder: "code/a-scratch-folder-with-a-name-far-too-long-to-fit-into-one-row-of-the-session-list",
            profile: ".claude-a-profile-with-a-long-name-of-its-own", terminal: .visualStudioCode,
            events: [("SessionStart", 10), ("UserPromptSubmit", 3)],
        )
    }

    /// One stretch a sample session worked on an issue, or without one.
    private struct SampleStretch {
        /// The number in the session's id.
        let session: Int
        let project: String
        /// The issue's key, or `nil` for none.
        let key: String?
        /// The agent's title, or `nil` when the session had none.
        let title: String?
        /// Without an issue, the topic or what the branch says, or `nil` for none.
        var summary: String?
        /// Without an issue or a topic, the branch, or `nil` for none.
        var branch: String?
        /// From how many minutes ago to how many.
        let minutesAgo: ClosedRange<Double>
        var isCut = false

        static let list = [
            SampleStretch(
                session: 1, project: "Web shop", key: "ACM-412", title: "Checkout redirect loops on the payment page",
                minutesAgo: 125 ... 170,
            ),
            SampleStretch(
                session: 6, project: "Web shop", key: "ACM-412", title: "Checkout redirect loops on the payment page",
                minutesAgo: 140 ... 160,
            ),
            SampleStretch(
                session: 1, project: "Web shop", key: "ACM-436", title: nil, minutesAgo: 62 ... 80, isCut: true,
            ),
            SampleStretch(
                session: 1, project: "Web shop", key: "ACM-415", title: nil, minutesAgo: 1640 ... 1740,
            ),
            SampleStretch(
                session: 2, project: "Mobile app", key: "ACM-413", title: "App icon looks blurry",
                minutesAgo: 20 ... 50,
            ),
            SampleStretch(
                session: 1, project: "Web shop", key: nil, title: nil, summary: "Fix the checkout redirect loop",
                minutesAgo: 85 ... 120,
            ),
            SampleStretch(session: 6, project: "Web shop", key: nil, title: nil, minutesAgo: 90 ... 110),
            SampleStretch(
                session: 4, project: "Data platform", key: nil, title: nil, summary: "import retries",
                branch: "feat/GLX-101-import-retries", minutesAgo: 100 ... 160,
            ),
            SampleStretch(
                session: 4, project: "Data platform", key: nil, title: nil,
                summary: "Tidy the dashboards' import filters", minutesAgo: 70 ... 95,
            ),
            SampleStretch(
                session: 7, project: "Data platform", key: nil, title: nil, summary: "warehouse timeouts",
                branch: "fix/GLX-130-warehouse-timeouts", minutesAgo: 30 ... 65,
            ),
        ]
    }

    /// One issue of a sample session.
    private enum SampleIssue {
        /// The agent reports the key, with a title and an address or none.
        case agent(String, String?, String?)
        /// The owner chooses the key, typed by hand with its title.
        case owner(String, String)
    }
}
#endif
