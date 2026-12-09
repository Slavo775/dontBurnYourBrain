import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The sheet of a planned block: workspace, project, issue, rhythm, start
/// and length, and Remove. Saving goes through ``DayPlanner``, and a refused
/// change shows the sentence that says why. A move to another workspace
/// drops a project of the old one. The issue's picker shows in place of the
/// form, with the tracker of the block's project when it has one. Removing
/// asks nothing, since a planned block holds no tracked time.
struct PlannedBlockForm: View {
    let block: TimeBlock
    /// The day it is planned on, with its meetings that count.
    let day: MeetingDay
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.trackers) private var trackers
    @Environment(Countdown.self) private var countdown: Countdown?
    @State private var draft: PlannedBlockDraft?
    /// The preset the rhythm picker shows, `nil` for none.
    @State private var presetID: FocusPreset.ID?
    @State private var refusal: String?
    /// The open issue picker, shown in place of the form, or `nil`.
    @State private var picker: IssuePicker?
    /// Whether the start waits for "Start anyway", its workspace off now.
    @State private var asksToStart = false

    init(block: TimeBlock, day: MeetingDay, context: ModelContext, fixedTime: Date?, onChange: @escaping () -> Void) {
        self.block = block
        self.day = day
        self.context = context
        self.fixedTime = fixedTime
        self.onChange = onChange
        _draft = State(initialValue: PlannedBlockDraft(block))
        _presetID = State(initialValue: block.focusPreset?.id)
    }

    var body: some View {
        if let picker {
            IssuePickerView(picker: picker, close: closePicker, take: take, isForSession: false)
                .issuePickerKeys(picker, close: closePicker, take: take)
                .padding(22)
                .frame(width: 440, height: 420)
        } else if let draft = Binding($draft) {
            form(draft)
        } else {
            ContentUnavailableView("This block has no workspace", systemImage: "exclamationmark.triangle")
                .frame(width: 440, height: 200)
        }
    }

    private func form(_ draft: Binding<PlannedBlockDraft>) -> some View {
        Form {
            Picker("Workspace", selection: Binding(get: { draft.wrappedValue.workspace }, set: choose)) {
                ForEach(workspaceChoices) { workspace in
                    Text(verbatim: workspace.name.shownName).tag(workspace)
                }
            }
            Picker("Project", selection: draft.project) {
                Text("None").tag(Project?.none)
                ForEach(projectChoices(draft.wrappedValue)) { project in
                    Text(verbatim: project.name.shownName).tag(Optional(project))
                }
            }
            if Issue.isShown(draft.wrappedValue.issue, for: draft.wrappedValue.project) {
                issueRow(draft.wrappedValue.issue)
            }
            Picker("Rhythm", selection: $presetID) {
                Text("None").tag(FocusPreset.ID?.none)
                ForEach(presets) { preset in
                    Text(verbatim: preset.name.shownName).tag(Optional(preset.id))
                }
            }
            DatePicker("Start", selection: draft.start, displayedComponents: .hourAndMinute)
            lengthRow(draft.minutes)
            if let refusal {
                Text(verbatim: refusal)
                    .foregroundStyle(Color.bad)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            buttons
        }
        .frame(width: 440)
        .navigationTitle("Planned block")
        .confirmationDialog(
            "Start \(draft.wrappedValue.workspace.name.shownName) anyway?", isPresented: $asksToStart,
        ) {
            Button("Start anyway") {
                if let countdown {
                    start(with: countdown, anyway: true)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let off = countdown?.dayOff.off(draft.wrappedValue.workspace.id) {
                Text(verbatim: outOfOfficeText(off))
            }
        }
    }

    /// Remove block on the left, then Start now for today's block, Cancel and Save.
    private var buttons: some View {
        HStack {
            Button("Remove block", role: .destructive, action: remove)
            Spacer()
            // Only today's block, as the panel offers it. Without a timer there is nothing to start.
            // "Start now", so it is not taken for the Start time above.
            if let countdown, day.bounds.contains(countdown.now) {
                Button("Start now") {
                    start(with: countdown)
                }
            }
            Button("Cancel", role: .cancel) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            Button("Save", action: save)
                .keyboardShortcut(.defaultAction)
        }
        .padding()
    }

    /// As the Start row: the value at the right, by its arrows. In the panel's
    /// words, "1 h 30", so a length never reads as a time of day.
    private func lengthRow(_ minutes: Binding<Int>) -> some View {
        LabeledContent("Length") {
            HStack(spacing: 6) {
                Text(blockLength(minutes.wrappedValue))
                    .monospacedDigit()
                Stepper("Length", value: minutes, in: DayPlanner.step ... 24 * 60, step: DayPlanner.step)
                    .labelsHidden()
                    .accessibilityValue(Text(spokenTime(TimeInterval(minutes.wrappedValue * 60))))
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

    /// Takes `workspace`, and drops a project that is not its own.
    private func choose(_ workspace: Workspace) {
        draft?.workspace = workspace
        if draft?.project?.workspace?.id != workspace.id {
            draft?.project = nil
        }
    }

    /// The active workspaces, and the block's own at the end when it is archived.
    private var workspaceChoices: [Workspace] {
        // A failed read leaves only the block's own, which saving keeps.
        let active = (try? WorkspaceRoster(context: context).activeWorkspaces()) ?? []
        return EntryEditor.workspaceChoices(active: active, keeping: block.workspace)
    }

    /// The projects a block of the draft's workspace may name, and the one it names.
    private func projectChoices(_ current: PlannedBlockDraft) -> [Project] {
        let offered = ProjectRoster.offered(in: current.workspace)
        guard let project = current.project, !offered.contains(project) else { return offered }
        return offered + [project]
    }

    /// The presets a block may follow, in their order.
    private var presets: [FocusPreset] {
        // A failed read offers only None, and saving keeps the block's own rhythm unless None is chosen.
        (try? PresetRoster(context: context).presets()) ?? []
    }

    /// Opens the issue picker, as the entry sheet does.
    private func openPicker() {
        guard let draft else { return }
        let project = draft.project
        let offers = Issue.isOffered(for: project)
        let tracker = offers ? project?.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project?.trackerScope, in: context)
        } : nil
        picker = IssuePicker(
            title: project?.name.shownName ?? draft.workspace.name.shownName, current: draft.issue,
            earlier: project?.recentIssues() ?? [], tracker: tracker, clock: ContinuousClock(), offersIssues: offers,
        )
    }

    private func closePicker() {
        picker = nil
    }

    /// Does what `row` of the picker offers, as the entry sheet does. Saving stores it.
    private func take(_ row: IssuePicker.Row) {
        switch row {
        case let .open(_, address):
            // Only an `https` address, and only because the owner asked.
            NSWorkspace.shared.open(address)
        case .takeOff:
            draft?.issue = nil
            picker = nil
        case let .use(issue), let .issue(issue):
            draft?.issue = issue
            picker = nil
        case .heading, .loading, .failed, .noMatch, .noIssues:
            break
        }
    }

    private func save() {
        guard apply() else { return }
        onChange()
        dismiss()
    }

    /// Saves the draft, and returns whether the plan took it. A refusal shows in the form.
    private func apply() -> Bool {
        guard var draft else { return false }
        do {
            if presetID != block.focusPreset?.id {
                draft.rhythm = try PresetRoster(context: context).rhythm(ofPreset: presetID)
            }
            try DayPlanner(context: context).change(block, to: draft, on: day, now: fixedTime ?? .now)
            return true
        } catch {
            refusal = planRefusal(error)
            return false
        }
    }

    /// Saves what changed, then starts the block now on `countdown`, as the
    /// panel does. While its workspace is off, it asks first, and once
    /// confirmed, `anyway`, marks the time off worked anyway.
    private func start(with countdown: Countdown, anyway: Bool = false) {
        let changed = draft != PlannedBlockDraft(block) || presetID != block.focusPreset?.id
        guard !changed || apply(), let workspace = block.workspace else { return }
        if countdown.dayOff.off(workspace.id)?.asksBeforeStart == true {
            guard anyway else {
                asksToStart = true
                return
            }
            countdown.workAnyway(byStarting: workspace)
        }
        countdown.start(planned: block)
        onChange()
        if countdown.lastStepFailed {
            refusal = DayPlanError.notPlanned.sentence
        } else {
            dismiss()
        }
    }

    private func remove() {
        do {
            try DayPlanner(context: context).remove(block)
            onChange()
            dismiss()
        } catch {
            refusal = planRefusal(error)
        }
    }
}

/// The sample data's first planned block, or `nil` when it cannot be read, for the preview.
@MainActor
private func samplePlannedBlock(in container: ModelContainer) -> TimeBlock? {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    (try? container.mainContext.fetch(FetchDescriptor<TimeBlock>()))?.first { $0.state == .planned }
}

#Preview {
    if let container = ModelContainer.sample, let block = samplePlannedBlock(in: container) {
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        PlannedBlockForm(
            block: block, day: MeetingDay(now, in: .current, events: [], choices: CalendarChoices([])),
            context: container.mainContext, fixedTime: now, onChange: {},
        )
    }
}
