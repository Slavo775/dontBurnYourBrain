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
    }

    var page = Page.main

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

    /// The open issue picker, which the ``Page/issue`` page shows, or `nil`.
    private(set) var issuePicker: IssuePicker?
    /// The page the picker goes back to.
    @ObservationIgnored private var pageBeforePicker = Page.main
    /// What the picker does with the issue taken, or with `nil` to take it off.
    @ObservationIgnored private var takeIssue: ((Issue?) -> Void)?
    /// Opens the current issue's address, an `https` one, in the browser.
    @ObservationIgnored private var openAddress: ((URL) -> Void)?

    /// Opens the custom block form with the first of `workspaces` chosen.
    func openCustomBlock(_ workspaces: [Workspace]) {
        customWorkspace = workspaces.first
        customMinutes = workspaces.first?.defaultBlockMinutes ?? WorkspaceRoster.defaultBlockMinutes
        customPreset = workspaces.first?.focusPreset?.id
        customProject = nil
        customIssue = nil
        issuePicker = nil
        page = .customBlock
    }

    /// Starts the custom block on `countdown` and returns to the main page.
    func startCustomBlock(with countdown: Countdown) {
        guard let customWorkspace else { return }
        page = .main
        // A project archived or untracked in Settings since it was chosen is off its pop-up: start with none.
        let project = customProject.flatMap { ProjectRoster.offered(in: customWorkspace).contains($0) ? $0 : nil }
        // The issue was chosen for that project, so it goes with it.
        let issue = customProject != nil && project == nil ? nil : customIssue
        countdown.start(customWorkspace, minutes: customMinutes, presetID: customPreset, project: project, issue: issue)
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

    /// Starts a break of `minutes` on `countdown` and returns to the main page.
    func startBreak(minutes: Int, with countdown: Countdown) {
        page = .main
        countdown.startBreak(minutes: minutes)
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

    private func openIssuePicker(
        _ picker: IssuePicker, open: @escaping (URL) -> Void, take: @escaping (Issue?) -> Void,
    ) {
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
        page = pageBeforePicker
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
