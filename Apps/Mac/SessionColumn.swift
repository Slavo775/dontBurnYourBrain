import AppKit
import DontBurnCore
import Foundation
import Observation
import os
import SwiftData

/// What the expanded panel's session column shows, renewed while it is shown.
///
/// It follows the events as they come, and once a second it looks again: a
/// turn that stopped becomes idle, an idle row's minutes count up, and a
/// session whose process is gone leaves. The sessions' projects are looked up
/// when it is shown and with each event only, and the terminals' permissions
/// when it is shown. Nothing runs while it is not shown.
///
/// Focus brings a row's tab or editor window forward. When the tab is gone,
/// the row says so for ``goneNoteLength``, then leaves. When the terminal does
/// not answer or the editor is not running, the row says so until the column
/// is shown again.
@MainActor
@Observable
final class SessionColumn {
    /// The sessions, as of the last look.
    private(set) var list = SessionList(sessions: [], at: .distantPast) { _ in nil }

    /// Why the list is empty, as of the moment the column was shown. A
    /// session that has shown since proves that a hook is there.
    private(set) var noSessions = NoSessions.noneRunning

    /// What the last Focus came to, by session, for a row that says it.
    private(set) var notes: [AgentSession.ID: FocusOutcome] = [:]
    /// The session whose Focus runs, if any. One at a time.
    private(set) var focusing: AgentSession.ID?
    /// Called when a Focus starts, from any of the places that press it.
    @ObservationIgnored var onFocusStart: (() -> Void)?
    /// Called after Focus brought a tab forward.
    @ObservationIgnored var onFocused: (() -> Void)?
    /// Called after each hook event, each Focus and the channel's closing, once
    /// the column has followed it, shown or not: the sessions may have changed.
    @ObservationIgnored var onChange: (() -> Void)?

    /// How long a row whose tab is gone says so before it leaves.
    static let goneNoteLength: TimeInterval = 3

    /// Whether the panel shows the column: it is open and expanded.
    var isShown = false {
        didSet {
            if isShown != oldValue {
                shownChanged()
            }
        }
    }

    /// The sessions, or `nil` without a bundle identifier.
    let monitor: SessionMonitor?
    /// Focus, and which terminals macOS refused.
    let terminalFocus: TerminalFocus
    private let projects: ModelContext?
    private let folders: ModelContext?
    /// The projects' trackers, or `nil` for none: then no issue is looked up,
    /// and the picker offers the earlier issues and a typed key only.
    let trackers: SessionTrackers?
    /// The instant the column is frozen at, or `nil` to follow the clock.
    /// Settable, so a test moves the column's clock on. The app never changes it.
    var fixedTime: Date?
    /// Reads the hook of each profile.
    private let readHooks: () -> [HookStatus]
    /// The projects as of the last ``lookUpProjects()``, by session id.
    @ObservationIgnored private(set) var sessionProjects: [AgentSession.ID: Project] = [:]
    /// The open issue picker, which the column shows in place of its list, or `nil`.
    private(set) var picker: IssuePicker?
    /// The session whose issue the open picker sets.
    @ObservationIgnored private(set) var pickerSessionID: AgentSession.ID?
    /// Called after an issue's address was opened in the browser, which the panel would cover.
    @ObservationIgnored var onOpenedAddress: (() -> Void)?
    /// The key each session's current issue was looked up by since its last
    /// report or choice, so it is asked about once. See ``lookUpIssue(of:)``.
    @ObservationIgnored private var lookedUpKeys: [AgentSession.ID: String] = [:]
    /// The lookups still running, by session.
    @ObservationIgnored private var lookups: [AgentSession.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var timer: Timer?
    /// When each row whose tab is gone leaves.
    @ObservationIgnored private var leaving: [AgentSession.ID: Date] = [:]
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "sessions")

    /// The sessions of `monitor`, or none without it, with their projects from
    /// `container` and the folders in `localContainer`. Without either store
    /// every session is listed under Other.
    ///
    /// `readHooks` runs only when the column is shown and there is no session,
    /// once each time. With `fixedTime` the list is the one of that instant.
    /// `focus` brings the rows' tabs forward. `tracker` gives the tracker of
    /// a project's account in a scope, read with the context of the accounts'
    /// store, which the sessions' issues are looked up in. See ``SessionTrackers``.
    init(
        monitor: SessionMonitor?,
        focus: TerminalFocus,
        container: ModelContainer?,
        localContainer: ModelContainer?,
        fixedTime: Date?,
        tracker: (@MainActor (TrackerAccount, String?, ModelContext) -> IssuePicker.Tracker)? = nil,
        readHooks: @escaping () -> [HookStatus],
    ) {
        self.monitor = monitor
        terminalFocus = focus
        let projects = container?.mainContext
        self.projects = projects
        folders = localContainer?.mainContext
        trackers = projects.flatMap { context in tracker.map { SessionTrackers(make: $0, context: context) } }
        self.fixedTime = fixedTime
        self.readHooks = readHooks
        monitor?.onClose = { [weak self] in
            self?.look()
            self?.onChange?()
        }
        monitor?.onEvent = { [weak self] event, isChange in
            // An event that changes no session comes with every tool of a working one, and nothing is read or
            // drawn again for it. The column's own timer follows what only time changes.
            let isReport = event.name == HookEvent.issueReportName
            guard isChange || isReport else { return }
            // Every report the session took is looked up again, also of the same
            // key, so a lookup that failed before is asked again. One that came
            // from another process was refused, and asks nothing.
            if isReport, self?.monitor?.currentSessions().contains(where: {
                $0.id == event.sessionID && $0.processID == event.processID
            }) == true {
                self?.lookedUpKeys[event.sessionID] = nil
            }
            if self?.isShown == true {
                self?.lookUpProjects()
                self?.look()
                self?.lookUpIssues()
            }
            self?.onChange?()
        }
    }

    /// Shows the sessions under `filter`.
    func show(_ filter: SessionFilter) {
        look(filter: filter)
    }

    /// Brings the tab of the session `id` forward. Ignored while another Focus runs.
    func focus(_ id: AgentSession.ID) {
        guard focusing == nil, let session = monitor?.currentSessions().first(where: { $0.id == id }) else { return }
        focusing = id
        notes[id] = nil
        onFocusStart?()
        // The button cannot wait: a focus takes about 0.3 s in iTerm2 and up to
        // about 1 s in Terminal, longer for a minimized window, and as long as
        // the user takes over macOS's prompt.
        Task { [self] in
            let outcome = await terminalFocus.focus(session)
            focusing = nil
            focused(id, outcome)
        }
    }

    private func focused(_ id: AgentSession.ID, _ outcome: FocusOutcome) {
        switch outcome {
        case .focused:
            onFocused?()
        case .gone where !isShown:
            monitor?.forget(id)
        case .gone:
            notes[id] = outcome
            leaving[id] = (fixedTime ?? .now).addingTimeInterval(Self.goneNoteLength)
        case .timedOut, .notRunning, .failed:
            if isShown {
                notes[id] = outcome
            }
        case .denied, .notSent:
            break
        }
        // A denied terminal's rows lose their Focus button.
        look()
        onChange?()
    }

    private func shownChanged() {
        timer?.invalidate()
        timer = nil
        guard isShown else {
            closePicker()
            cancelLookUps()
            // A row whose tab is gone leaves at once, and no note waits for the next time.
            for id in leaving.keys {
                monitor?.forget(id)
            }
            leaving = [:]
            notes = [:]
            return
        }
        lookUpProjects()
        look()
        lookUpIssues()
        if list.isEmpty {
            noSessions = NoSessions(hooks: readHooks())
        }
        // Read off the main actor, so the panel does not wait for it. A
        // denied terminal's buttons go when the answer comes.
        Task { [self] in
            await terminalFocus.readPermissions()
            look()
        }
        guard fixedTime == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        // Common modes, so it keeps looking while a menu is open.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func look(filter: SessionFilter? = nil) {
        let now = fixedTime ?? .now
        for (id, time) in leaving where time <= now {
            monitor?.forget(id)
            leaving[id] = nil
            notes[id] = nil
        }
        let sessions = monitor?.currentSessions() ?? []
        if let pickerSessionID, !sessions.contains(where: { $0.id == pickerSessionID }) {
            closePicker()
        }
        let new = SessionList(
            sessions: sessions, filter: filter ?? list.filter, automationDenied: terminalFocus.denied, at: now,
        ) { sessionProjects[$0.id] }
        if new != list {
            list = new
        }
        if !new.isEmpty {
            noSessions = .noneRunning
        }
    }

    /// Every session at this moment under All, whatever chip is chosen, with
    /// the projects looked up again, as the session switcher lists them.
    func listUnderAll() -> SessionList {
        lookUpProjects()
        return SessionList(
            sessions: monitor?.currentSessions() ?? [], automationDenied: terminalFocus.denied, at: fixedTime ?? .now,
        ) { sessionProjects[$0.id] }
    }

    /// Finds each session's project in the stores. When they cannot be read,
    /// every session is listed under Other until the next lookup.
    func lookUpProjects() {
        guard let projects, let folders else { return }
        var found: [AgentSession.ID: Project] = [:]
        do {
            let all = try projects.fetch(FetchDescriptor<Project>())
            let holders = ProjectFolders(context: folders)
            for session in monitor?.currentSessions() ?? [] {
                found[session.id] = try session.project(in: holders, among: all)
            }
        } catch {
            found = [:]
            // The error may name a path, so only its code is logged.
            log.error("The sessions' projects could not be read, error \((error as NSError).code)")
        }
        sessionProjects = found
    }
}

// MARK: - Issues

extension SessionColumn {
    /// Opens the issue picker of the listed session `id`, in place of the
    /// list, with its current and earlier issues and its project's tracker.
    func openPicker(for id: AgentSession.ID) {
        guard let row = list.rows.first(where: { $0.id == id }) else { return }
        // Made afresh: the owner asked, so the Keychain may be read again.
        let project = sessionProjects[id]
        let tracker = project?.trackerAccount.flatMap { trackers?.pickerTracker(for: $0, scope: project?.trackerScope) }
        picker = IssuePicker(
            title: row.name, current: row.issue?.issue(in: project), earlier: row.earlierIssues.map(\.issue),
            tracker: tracker, clock: ContinuousClock(),
        )
        pickerSessionID = id
    }

    /// Closes the issue picker, and the list shows again.
    func closePicker() {
        picker = nil
        pickerSessionID = nil
    }

    /// Does what `row` of the open picker offers: opens the current issue's
    /// address, takes the issue off, or makes the chosen or typed issue the
    /// session's, and asks the tracker about it. A line that offers nothing
    /// is ignored.
    func take(_ row: IssuePicker.Row) {
        guard let id = pickerSessionID else { return }
        switch row {
        case let .open(_, address):
            open(address)
        case .takeOff:
            takeIssueOff(of: id)
        case let .use(issue), let .issue(issue):
            monitor?.choose(issue, for: id)
            lookedUpKeys[id] = nil
            closePicker()
            look()
            lookUpIssue(of: id)
        case .heading, .loading, .failed, .noMatch, .noIssues, .newTask, .step:
            break
        }
    }

    /// Opens the current issue of the session `id` in the default browser,
    /// when its address is `https`, or in the Tasks app, when it is a task
    /// there, and the panel closes.
    func openIssueAddress(of id: AgentSession.ID) {
        guard let address = list.rows.first(where: { $0.id == id })?.openAddress else { return }
        open(address)
    }

    /// Takes the current issue of the session `id` off.
    func takeIssueOff(of id: AgentSession.ID) {
        monitor?.clearIssue(of: id)
        closePicker()
        look()
    }

    /// Asks the tracker of the project of the session `id` about its current
    /// issue, once since its last report or choice, and takes the answer
    /// when the tracker gives one.
    ///
    /// Only while the wide panel shows the column: after each report of the
    /// session's agent and each issue the owner chose, and when the column
    /// appears, for a current issue not looked up since its last report or
    /// choice. Never while the panel is closed or compact, and never on a
    /// timer. A lookup still running when the column hides is cancelled, and
    /// asked again when it appears. Without a tracker, or for a session
    /// without an issue, nothing is asked. A lookup that gets no answer
    /// changes nothing. A tracker that could not be made is not made again
    /// for a lookup, as ``SessionTrackers`` says.
    func lookUpIssue(of id: AgentSession.ID) {
        guard let session = monitor?.currentSessions().first(where: { $0.id == id }) else { return }
        lookUp(session)
    }

    /// Looks up each session's current issue that was not looked up since its
    /// last report or choice, as ``lookUpIssue(of:)`` says.
    func lookUpIssues() {
        let sessions = monitor?.currentSessions() ?? []
        // A session that went takes its entry with it.
        lookedUpKeys = lookedUpKeys.filter { entry in sessions.contains { $0.id == entry.key } }
        for session in sessions {
            lookUp(session)
        }
    }

    /// Cancels the lookups still running, which are asked again when the column appears.
    private func cancelLookUps() {
        for (id, lookup) in lookups {
            lookup.cancel()
            lookedUpKeys[id] = nil
        }
        lookups = [:]
    }

    /// See ``lookUpIssue(of:)``.
    private func lookUp(_ session: AgentSession) {
        let id = session.id
        guard isShown, let issue = session.issues?.current, lookedUpKeys[id] != issue.key, let trackers,
              let project = sessionProjects[id], let account = project.trackerAccount
        else { return }
        // Before the tracker is made, so one that cannot be made is not asked for again for this key.
        lookedUpKeys[id] = issue.key
        guard let tracker = trackers.lookUpAdapter(for: account, scope: project.trackerScope) else { return }
        lookups[id]?.cancel()
        // The column cannot wait: a tracker may take up to its timeout to answer.
        lookups[id] = Task { [self] in
            let answer = await issue.lookedUp(in: tracker)
            // A cancelled lookup's place may hold a newer one already.
            guard !Task.isCancelled else { return }
            lookups[id] = nil
            if let answer {
                monitor?.takeLookUp(answer, for: id)
                look()
            }
        }
    }

    /// Opens `address`, an `https` one in the default browser or a task's in
    /// the Tasks app, only ever because the owner asked, and the panel
    /// closes, as after a Focus.
    func open(_ address: URL) {
        NSWorkspace.shared.open(address)
        onOpenedAddress?()
    }
}
