import DontBurnCore
import Foundation
import SwiftUI

// A block's issue: where the panel's picker gets its issues and trackers, how
// the countdown starts and changes it, and how the panel shows it.

extension SessionColumn {
    /// An issue picker for a block naming `project`, titled `title`, on
    /// `current`: with the project's tracker, made afresh because the owner
    /// asked, and the issues of
    /// ``DontBurnCore/Project/earlierIssues(of:at:project:)``. Without a project
    /// it offers a typed key alone, and for a project whose time is not
    /// tracked only the current issue's actions.
    func blockIssuePicker(title: String, current: Issue?, project: Project?) -> IssuePicker {
        let offers = Issue.isOffered(for: project)
        let tracker = offers ? project?.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project?.trackerScope)
        } : nil
        var earlier: [Issue] = []
        if let project, offers {
            lookUpProjects()
            let sessions = monitor?.currentSessions() ?? []
            earlier = project.earlierIssues(of: sessions, at: fixedTime ?? .now) { sessionProjects[$0.id] }
        }
        return IssuePicker(
            title: title, current: current, earlier: earlier, tracker: tracker, clock: ContinuousClock(),
            offersIssues: offers,
        )
    }

    /// The issue the custom block form opens on for `project`, as
    /// ``DontBurnCore/Project/openingIssue(among:at:project:)`` says, or `nil` for no project.
    func openingIssue(for project: Project?) -> Issue? {
        guard let project else { return nil }
        lookUpProjects()
        return project.openingIssue(among: monitor?.currentSessions() ?? [], at: fixedTime ?? .now) {
            sessionProjects[$0.id]
        }
    }
}

extension Countdown {
    /// Starts a block for `workspace` now, of `minutes`, following the preset with `presetID`,
    /// or no rhythm for `nil`, naming `project` and `issue`, or none for `nil`, with `note`,
    /// which each of its work entries takes. Otherwise as ``start(_:)``.
    func start(
        _ workspace: Workspace, minutes: Int, presetID: FocusPreset.ID?, project: Project? = nil, issue: Issue? = nil,
        note: String = "",
    ) {
        guard let context else { return }
        startBlock { engine, now in
            let rhythm = try PresetRoster(context: context).rhythm(ofPreset: presetID)
            try engine.start(
                workspace, minutes: minutes, project: project, issue: issue, rhythm: rhythm, note: note, at: now,
            )
        }
    }

    /// Names `issue` for the running block now, or takes its issue off with
    /// `nil`, as ``TimerEngine/changeIssue(to:at:)`` says. A question about
    /// time away keeps waiting, as after an edit in the window.
    func changeIssue(to issue: Issue?) {
        act("change the block's issue", keepsTimeAway: true) { try $0.changeIssue(to: issue, at: $1) }
    }

    /// The running block, as the last refresh settled it, or `nil` when none
    /// runs or there is no store.
    var runningBlock: TimeBlock? {
        guard let context else { return nil }
        // A store that cannot be read has no block to name an issue for, and the refresh logs why.
        return try? TimerEngine(context: context).runningBlock()
    }
}

/// The running block's issue under the workspace's name: its key and title,
/// or a muted "Add an issue". A click opens the picker, which changes it or
/// takes it off. VoiceOver reads it as one button.
struct BlockIssueLine: View {
    let issue: Issue?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            IssueKeyAndTitle(issue: issue, none: "Add an issue")
                .font(.system(size: 12))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityHint("Changes the block's issue")
    }

    private var label: Text {
        guard let issue else { return Text("Add an issue") }
        return issue.title.isEmpty ? Text("Issue \(issue.key)") : Text("Issue \(issue.key), \(issue.title)")
    }
}

/// An issue's key and its title, muted, on one line, so a long title is cut
/// and never makes the panel wider, or `none`, muted, without an issue.
struct IssueKeyAndTitle: View {
    let issue: Issue?
    let none: LocalizedStringKey

    var body: some View {
        HStack(spacing: 4) {
            if let issue {
                // Never cut: the title gives way first.
                Text(verbatim: issue.key)
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .fixedSize()
                Text(verbatim: issue.title)
                    .foregroundStyle(Color.muted)
                    .truncationMode(.tail)
            } else {
                Text(none)
                    .foregroundStyle(Color.muted)
            }
        }
        .lineLimit(1)
    }
}
