import DontBurnCore
import SwiftData
import SwiftUI

/// A planned block's rows in its form, ``PlannedBlockForm``: the workspace,
/// the project, the issue and the rhythm. A move to another workspace drops
/// a project of the old one, and a new block takes the rhythm of the
/// workspace chosen. The issue row opens the picker, which the form shows in
/// its place, with the tracker of the block's project when it has one.
struct PlannedBlockRows: View {
    @Binding var draft: PlanDraft
    /// The preset the rhythm picker shows, `nil` for none.
    @Binding var presetID: FocusPreset.ID?
    /// The open issue picker, or `nil`.
    @Binding var picker: IssuePicker?
    /// Whether the block is new, not yet on the plan.
    let isNew: Bool
    let context: ModelContext

    @Environment(\.trackers) private var trackers

    var body: some View {
        Picker("Workspace", selection: Binding(get: { draft.workspace }, set: choose)) {
            ForEach(workspaceChoices) { workspace in
                Text(verbatim: workspace.name.shownName).tag(Optional(workspace))
            }
        }
        Picker("Project", selection: $draft.project) {
            Text("None").tag(Project?.none)
            ForEach(projectChoices) { project in
                Text(verbatim: project.name.shownName).tag(Optional(project))
            }
        }
        if Issue.isShown(draft.issue, for: draft.project) {
            issueRow(draft.issue)
        }
        Picker("Rhythm", selection: $presetID) {
            Text("None").tag(FocusPreset.ID?.none)
            ForEach(presets) { preset in
                Text(verbatim: preset.name.shownName).tag(Optional(preset.id))
            }
        }
    }

    /// The issue, or None, which opens the picker.
    private func issueRow(_ issue: Issue?) -> some View {
        LabeledContent("Issue") {
            Button(action: openPicker) {
                if let issue {
                    Text(verbatim: issue.title.isEmpty ? issue.key : "\(issue.key)  \(issue.title)")
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text("None")
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Issue")
            .accessibilityValue(issue.map { Text(verbatim: $0.key) } ?? Text("None"))
        }
    }

    /// Takes `workspace`, and drops a project that is not its own. A new
    /// block takes its rhythm too.
    private func choose(_ workspace: Workspace?) {
        guard let workspace else { return }
        draft.workspace = workspace
        if draft.project?.workspace?.id != workspace.id {
            draft.project = nil
        }
        if isNew {
            presetID = workspace.focusPreset?.id
        }
    }

    /// The active workspaces, and the block's own at the end when it is archived.
    private var workspaceChoices: [Workspace] {
        // A failed read leaves only the block's own, which saving keeps.
        let active = (try? WorkspaceRoster(context: context).activeWorkspaces()) ?? []
        return EntryEditor.workspaceChoices(active: active, keeping: draft.workspace)
    }

    /// The projects a block of the draft's workspace may name, and the one it names.
    private var projectChoices: [Project] {
        guard let workspace = draft.workspace else { return [] }
        let offered = ProjectRoster.offered(in: workspace)
        guard let project = draft.project, !offered.contains(project) else { return offered }
        return offered + [project]
    }

    /// The presets a block may follow, in their order.
    private var presets: [FocusPreset] {
        // A failed read offers only None, and saving keeps the block's own rhythm unless None is chosen.
        (try? PresetRoster(context: context).presets()) ?? []
    }

    /// Opens the issue picker, as the entry sheet does.
    private func openPicker() {
        let project = draft.project
        let offers = Issue.isOffered(for: project)
        let tracker = offers ? project?.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project?.trackerScope, in: context)
        } : nil
        picker = IssuePicker(
            title: project?.name.shownName ?? draft.workspace?.name.shownName ?? "", current: draft.issue,
            earlier: project?.recentIssues() ?? [], tracker: tracker, clock: ContinuousClock(), offersIssues: offers,
        )
    }
}

/// The notes under a planned block's time in its form: first, where it
/// offers Start now, "Start now runs until 9:00, 1:30 of 2:00" for a block
/// that a start now runs only until its planned end, see ``PlannedLength``,
/// then "Outside Acme's hours (7:00 to 9:00)", see
/// ``PlanningDay/outsideHours(of:)``, and "Acme is off at this time", see
/// ``PlanningDay/isOff(_:at:)``. None refuses the block. A break has none.
/// A new item over planned blocks says which of
/// their parts are dropped for being too short, "Acme's 10 min left over is
/// dropped, shorter than 15 min", see ``PlanCut``. Muted 12 pt
/// lines, as the custom block form's ``MeetingNote``.
struct PlannedBlockNotes: View {
    let draft: PlanDraft
    let planning: PlanningDay
    /// Whether the item is new, so it says what it does to the planned
    /// blocks in its way. One on the plan has Start now instead, so it says
    /// what a start today gives a block that runs only until its planned end.
    let isNew: Bool

    @Environment(Countdown.self) private var countdown: Countdown?

    var body: some View {
        if !isNew, !draft.isBreak, let shortened = startNowLength {
            Text("Start now runs \(shortened).")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
        if let outside = planning.outsideHours(of: draft) {
            Text(verbatim: outside.note)
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
        if !draft.isBreak, let workspace = draft.workspace, planning.isOff(workspace, at: draft.start) {
            Text("\(workspace.name.shownName) is off at this time")
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
        let cuts = isNew ? planning.cuts(of: draft) : []
        ForEach(cuts.filter { $0.droppedBefore > 0 || $0.droppedAfter > 0 }, id: \.block.id) { cut in
            droppedNote(cut)
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
        }
    }

    /// What Start now gives the block as the form has it, see
    /// ``shortenedLength(_:)``, or `nil` when it keeps its length, and on any
    /// day but today, where the form offers no Start now.
    private var startNowLength: String? {
        guard let countdown, planning.plan.day.bounds.contains(countdown.now) else { return nil }
        return countdown.plan.flatMap { shortenedLength($0.length(plannedFrom: draft.start, minutes: draft.minutes)) }
    }

    /// "Acme's 10 min left over is dropped, shorter than 15 min" for one
    /// part, or "Acme's 10 min before and 10 min after are dropped, each
    /// shorter than 15 min" for both.
    private func droppedNote(_ cut: PlanCut) -> Text {
        let name = cut.block.workspace?.name.shownName ?? "", step = DayPlanner.step
        guard cut.droppedBefore > 0, cut.droppedAfter > 0 else {
            let dropped = blockLength(max(cut.droppedBefore, cut.droppedAfter))
            return Text("\(name)'s \(dropped) left over is dropped, shorter than \(step) min")
        }
        let before = blockLength(cut.droppedBefore), after = blockLength(cut.droppedAfter)
        return Text("\(name)'s \(before) before and \(after) after are dropped, each shorter than \(step) min")
    }
}
