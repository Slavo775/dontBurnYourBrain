import AppKit
import DontBurnCore
import SwiftUI

/// Which view the panel shows, and the custom block form's choices. The
/// panel's keys change it too, so it lives outside the view.
@MainActor
@Observable
final class PanelNavigation {
    enum Page {
        /// The running block, or the quick start list when nothing runs.
        case main
        /// "Switch to", while a block runs.
        case switching
        /// The custom block form, while nothing runs.
        case customBlock
        /// "Break for", the break's lengths, while working or with nothing running.
        case breakLength
        /// The issue picker, for the custom block or the running block.
        case issue
        /// The question before a start for a workspace that is off, see ``pendingStart``.
        case confirmStart
    }

    /// A start for a workspace that is off, which waits for "Start anyway".
    struct PendingStart {
        let workspace: Workspace
        /// How the workspace is off.
        let off: WorkspaceOff
        /// The start itself.
        let start: @MainActor (Countdown) -> Void
    }

    var page = Page.main {
        didSet {
            // A refusal belongs to the page it was made on.
            planStartFailed = false
            // "Break for" opens with no note, from its row, its button and B alike.
            if page == .breakLength, oldValue != .breakLength {
                breakNote = ""
            }
        }
    }

    /// Whether the latest start of a planned block or break made in the
    /// panel was refused, so the panel says it is no longer planned.
    private(set) var planStartFailed = false

    /// The most height the panel may take, see ``PanelFit/cap(visibleHeight:standIn:)``.
    /// Read again each time the panel opens or fits, as it may open on another screen.
    var heightCap = CGFloat.infinity

    /// Whether the panel is wide, with the sessions beside the block. It stays
    /// so until it is collapsed, also while the panel is closed.
    var isExpanded = false {
        didSet { onExpandedChange?() }
    }

    /// Called when ``isExpanded`` was set.
    @ObservationIgnored var onExpandedChange: (() -> Void)?

    /// The custom block's workspace. Choosing one preselects its default length and rhythm, and no project or issue.
    var customWorkspace: Workspace? {
        didSet {
            if let customWorkspace, customWorkspace != oldValue {
                customMinutes = customWorkspace.defaultBlockMinutes
                customPreset = customWorkspace.focusPreset?.id
                customProject = nil
                customIssue = nil
            }
        }
    }

    /// The custom block's length in minutes.
    var customMinutes = WorkspaceRoster.defaultBlockMinutes

    /// The preset the custom block follows, or `nil` for none.
    var customPreset: FocusPreset.ID?

    /// The project the custom block names, or `nil` for none.
    var customProject: Project?

    /// The issue the custom block names, or `nil` for none.
    var customIssue: Issue?

    /// The custom block's note, empty for none.
    var customNote = ""

    /// The note "Break for" starts its break with, empty for none. Emptied
    /// when the page opens and after each start.
    var breakNote = ""

    /// Whether the custom block form was opened from "Start a block anyway"
    /// on a day off. Its Start then asks nothing more, since that was the confirmation.
    private(set) var isStartingAnyway = false

    /// The start that ``Page/confirmStart`` asks about, or `nil`.
    private(set) var pendingStart: PendingStart?
    /// The page the question goes back to.
    @ObservationIgnored private var pageBeforeConfirm = Page.main

    /// The open issue picker, which the ``Page/issue`` page shows, or `nil`.
    private(set) var issuePicker: IssuePicker?
    /// The page the picker goes back to.
    @ObservationIgnored private var pageBeforePicker = Page.main
    /// What the picker does with the issue taken, or with `nil` to take it off.
    @ObservationIgnored private var takeIssue: ((Issue?) -> Void)?
    /// Opens the current issue's address, an `https` one, in the browser.
    @ObservationIgnored private var openAddress: ((URL) -> Void)?
    /// The meetings issue the open picker chooses, or `nil`.
    private var meetingsPicking: MeetingsPicking?
    /// The project whose issues the meetings issue's picker lists.
    private var meetingsProject: Project?
    /// Makes the meetings issue's picker for a project.
    @ObservationIgnored private var meetingsPicker: ((Project?) -> IssuePicker)?

    /// The `id` of the row the page keeps in view, the one Return starts
    /// in its scrolled part: the preselected length in "Break for", or `nil`.
    func shownRow(_ countdown: Countdown) -> AnyHashable? {
        page == .breakLength ? AnyHashable(countdown.breakMinutes) : nil
    }

    /// Opens the custom block form with the first of `workspaces` chosen,
    /// from "Start a block anyway" when `anyway`.
    func openCustomBlock(_ workspaces: [Workspace], anyway: Bool = false) {
        isStartingAnyway = anyway
        pendingStart = nil
        customWorkspace = workspaces.first
        customMinutes = workspaces.first?.defaultBlockMinutes ?? WorkspaceRoster.defaultBlockMinutes
        customPreset = workspaces.first?.focusPreset?.id
        customProject = nil
        customIssue = nil
        customNote = ""
        issuePicker = nil
        page = .customBlock
    }

    /// Starts the custom block with its note on `countdown` and returns to the main page,
    /// or asks first while its workspace is off, see ``start(_:with:_:)``.
    /// Opened from "Start a block anyway", it starts at once and marks the
    /// time off worked anyway.
    func startCustomBlock(with countdown: Countdown) {
        guard let customWorkspace else { return }
        // A project archived or untracked in Settings since it was chosen is off its pop-up: start with none.
        let project = customProject.flatMap { ProjectRoster.offered(in: customWorkspace).contains($0) ? $0 : nil }
        // The issue was chosen for that project, so it goes with it.
        let issue = customProject != nil && project == nil ? nil : customIssue
        let minutes = customMinutes, presetID = customPreset, note = customNote
        let start = { @MainActor (countdown: Countdown) in
            countdown.start(
                customWorkspace, minutes: minutes, presetID: presetID, project: project, issue: issue, note: note,
            )
        }
        guard isStartingAnyway else { return self.start(customWorkspace, with: countdown, start) }
        isStartingAnyway = false
        page = .main
        countdown.workAnyway(byStarting: customWorkspace)
        start(countdown)
    }

    /// Starts `workspace` on `countdown` with `start`, at its defaults unless
    /// given, and returns to the main page. While the workspace is off, it
    /// asks once first on ``Page/confirmStart``, see ``WorkspaceOff/asksBeforeStart``.
    func start(
        _ workspace: Workspace, with countdown: Countdown, _ start: (@MainActor (Countdown) -> Void)? = nil,
    ) {
        let start = start ?? { $0.start(workspace) }
        guard let off = countdown.dayOff.off(workspace.id), off.asksBeforeStart else {
            page = .main
            start(countdown)
            return
        }
        if page != .confirmStart {
            pageBeforeConfirm = page
        }
        pendingStart = PendingStart(workspace: workspace, off: off, start: start)
        page = .confirmStart
    }

    /// Starts the planned block or break `item` on `countdown`, through
    /// ``Countdown/start(planned:)``, and returns to the main page. While a
    /// block's workspace is off, it asks once first, as ``start(_:with:_:)``
    /// does. A break names no workspace, so it starts at once.
    func startPlanned(_ item: PlannedItem, with countdown: Countdown) {
        switch item {
        case let .block(block):
            guard let workspace = block.workspace else { return }
            start(workspace, with: countdown) { [weak self] countdown in
                countdown.start(planned: block)
                self?.planStartFailed = countdown.lastStepFailed
            }
        case let .plannedBreak(plannedBreak):
            page = .main
            countdown.start(plannedBreak: plannedBreak)
            planStartFailed = countdown.lastStepFailed
        }
    }

    /// Return or the keypad's Enter on the main page with nothing running:
    /// starts the planned block or break the page offers, see
    /// ``DuePlan/panelOffer(isRunning:hasWorkspaces:)``. `nil` when the page
    /// offers none, or for another key, which keeps its meaning.
    func handlePlanKey(_ event: NSEvent, with countdown: Countdown) -> Bool? {
        guard page == .main, [36, 76].contains(event.keyCode),
              event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
              let item = countdown.plan?.panelOffer(
                  isRunning: countdown.panel != nil, hasWorkspaces: !countdown.workspaces.isEmpty,
              )
        else { return nil }
        if !event.isARepeat {
            startPlanned(item, with: countdown)
        }
        return true
    }

    /// The keys that start something on the page shown: those of the
    /// question before a start, see ``handleConfirmKey(_:with:)``, then
    /// Return on the planned block or break, see ``handlePlanKey(_:with:)``.
    func handleStartKey(_ event: NSEvent, with countdown: Countdown) -> Bool? {
        handleConfirmKey(event, with: countdown) ?? handlePlanKey(event, with: countdown)
    }

    /// "Start anyway": marks the time off worked anyway, then takes the
    /// start that waits, and returns to the main page.
    func confirmStart(with countdown: Countdown) {
        guard let pending = pendingStart else { return }
        pendingStart = nil
        page = .main
        countdown.workAnyway(byStarting: pending.workspace)
        pending.start(countdown)
    }

    /// Back from the question to the page the start came from. Nothing starts.
    func cancelStart() {
        pendingStart = nil
        page = pageBeforeConfirm
    }

    /// A key while the question before a start shows: Return or the
    /// keypad's Enter starts anyway, Escape goes back, and every other key
    /// without ⌘, ⌃ or ⌥ does nothing, so a number key starts nothing else.
    /// `nil` when the question does not show, or for a key with ⌘, ⌃ or ⌥,
    /// which keeps its meaning.
    func handleConfirmKey(_ event: NSEvent, with countdown: Countdown) -> Bool? {
        guard page == .confirmStart, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else {
            return nil
        }
        if !event.isARepeat {
            switch event.keyCode {
            case 36, 76: confirmStart(with: countdown)
            case 53: cancelStart()
            default: break
            }
        }
        return true
    }

    /// Break, on its button or on B: starts the planned break that is due,
    /// opens "Break for" where a break can start, and ends the running break.
    func takeBreak(with countdown: Countdown) {
        let state = countdown.state
        if let minutes = countdown.panel?.dueBreakMinutes {
            countdown.startPlannedBreak(minutes: minutes)
        } else if QuickAction.canStartBreak(in: state) {
            page = .breakLength
        } else if QuickAction.breakOrEndBreak.isAvailable(in: state) {
            countdown.perform(.breakOrEndBreak)
        }
    }

    /// Starts a break of `minutes` with ``breakNote`` on `countdown`, empties
    /// the note and returns to the main page.
    func startBreak(minutes: Int, with countdown: Countdown) {
        page = .main
        countdown.startBreak(minutes: minutes, note: breakNote)
        breakNote = ""
    }
}

// MARK: - The issue picker

extension PanelNavigation {
    /// Chooses `project` for the custom block, and the issue the form opens
    /// on for it, see ``SessionColumn/openingIssue(for:)``.
    func chooseCustomProject(_ project: Project?, sessions: SessionColumn) {
        customProject = project
        customIssue = sessions.openingIssue(for: project)
    }

    /// Opens the picker of the custom block's issue, in place of the form.
    func openCustomIssuePicker(sessions: SessionColumn) {
        let title = customProject?.name.shownName ?? customWorkspace?.name.shownName ?? ""
        let picker = sessions.blockIssuePicker(title: title, current: customIssue, project: customProject)
        openIssuePicker(picker, open: sessions.open) { [weak self] in self?.customIssue = $0 }
    }

    /// Opens the picker of the running block's issue, in place of the main
    /// page. Taking an issue changes it as ``TimerEngine/changeIssue(to:at:)`` says.
    func openBlockIssuePicker(countdown: Countdown, sessions: SessionColumn) {
        guard let block = countdown.runningBlock else { return }
        let title = block.project?.name.shownName ?? block.workspace?.name.shownName ?? ""
        let picker = sessions.blockIssuePicker(title: title, current: block.issueLink?.issue, project: block.project)
        openIssuePicker(picker, open: sessions.open) { countdown.changeIssue(to: $0) }
    }

    /// Opens the picker of a meetings issue in place of the page shown, with
    /// `picking`'s sentence and projects above its field. Another project
    /// makes the picker afresh, and taking an issue hands it to `picking`
    /// with the project chosen. Closing it hands nothing.
    func openMeetingsIssuePicker(_ picking: MeetingsPicking, sessions: SessionColumn) {
        let make = { (project: Project?) in sessions.meetingsIssuePicker(picking, project: project) }
        openIssuePicker(make(picking.project), open: sessions.open) { [weak self] issue in
            picking.take(issue.map { MeetingsIssue(projectID: self?.meetingsProject?.id, key: $0.key) })
        }
        meetingsPicking = picking
        meetingsProject = picking.project
        meetingsPicker = make
    }

    /// What the picker shows above its field for a meetings issue: the
    /// sentence and the projects of the calendar's workspace, or `nil`.
    var issueIntro: IssuePickerIntro? {
        meetingsPicking.map { picking in
            IssuePickerIntro(
                message: picking.message, projects: picking.projects,
                project: Binding { self.meetingsProject } set: { project in
                    self.meetingsProject = project
                    self.issuePicker = self.meetingsPicker?(project) ?? self.issuePicker
                },
            )
        }
    }

    private func openIssuePicker(
        _ picker: IssuePicker, open: @escaping (URL) -> Void, take: @escaping (Issue?) -> Void,
    ) {
        closeMeetingsPicking()
        issuePicker = picker
        takeIssue = take
        openAddress = open
        pageBeforePicker = page
        page = .issue
    }

    /// Closes the issue picker, and the page before it shows again.
    func closeIssuePicker() {
        issuePicker = nil
        takeIssue = nil
        openAddress = nil
        closeMeetingsPicking()
        page = pageBeforePicker
    }

    private func closeMeetingsPicking() {
        meetingsPicking = nil
        meetingsProject = nil
        meetingsPicker = nil
    }

    /// Does what `row` of the open picker offers: opens the current issue's
    /// address, takes the issue off, or takes the chosen or typed issue. A
    /// line that offers nothing is ignored.
    func takeIssueRow(_ row: IssuePicker.Row) {
        switch row {
        case let .open(_, address):
            openAddress?(address)
        case .takeOff:
            takeIssue?(nil)
            closeIssuePicker()
        case let .use(issue), let .issue(issue):
            takeIssue?(issue)
            closeIssuePicker()
        case .heading, .loading, .failed, .noMatch, .noIssues:
            break
        }
    }

    /// A key while the issue picker shows, as ``IssuePicker/handle(_:close:take:)``
    /// says, or `nil` when it does not show or the key keeps its meaning.
    func handleIssueKey(_ event: NSEvent) -> Bool? {
        guard page == .issue, let issuePicker else { return nil }
        return issuePicker.handle(event, close: closeIssuePicker, take: takeIssueRow)
    }
}
