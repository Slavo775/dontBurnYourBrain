import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The sheet of a planned item, a new one or one on the plan. A block has a
/// workspace, a project, an issue, a rhythm, a note, a start and a length; a
/// break has a note, which is its name, a start and a length. A new item can be either, and opens as
/// ``PlanningDay/draft(for:lastBreakMinutes:)`` says; Add, the default
/// button, adds it. A length that was not drawn follows the kind chosen. One
/// on the plan keeps its kind, and has Save, Remove and, today, Start now.
/// Every change goes through ``DayPlanner``, and a refused one shows the
/// sentence that says why. A block outside its workspace's hours, or of a
/// workspace that is off then, says so, and nothing refuses it for that. A
/// move to another workspace drops a project
/// of the old one. The issue's picker shows in place of the form, with the
/// tracker of the block's project when it has one. Removing asks nothing,
/// since a planned item holds no tracked time.
struct PlannedBlockForm: View {
    let subject: Subject
    /// The day it is planned on.
    let planning: PlanningDay
    let context: ModelContext
    let fixedTime: Date?
    /// The last break length used, which a new break opens with, or `nil` for none.
    let lastBreakMinutes: Int?
    /// Adds a new item's draft to the plan, or throws why not.
    let add: (PlanDraft) throws -> Void
    let onChange: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(Countdown.self) private var countdown: Countdown?
    @State private var draft: PlanDraft
    /// The preset the rhythm picker shows, `nil` for none.
    @State private var presetID: FocusPreset.ID?
    @State private var refusal: String?
    /// The open issue picker, shown in place of the form, or `nil`.
    @State private var picker: IssuePicker?
    /// Whether the start waits for "Start anyway", its workspace off now.
    @State private var asksToStart = false
    /// The draft and the preset it opened with, so Start now saves only a change.
    private let opened: (draft: PlanDraft, presetID: FocusPreset.ID?)

    init(
        subject: Subject, planning: PlanningDay, context: ModelContext, fixedTime: Date?, lastBreakMinutes: Int?,
        add: @escaping (PlanDraft) throws -> Void, onChange: @escaping () -> Void,
    ) {
        self.subject = subject
        self.planning = planning
        self.context = context
        self.fixedTime = fixedTime
        self.lastBreakMinutes = lastBreakMinutes
        self.add = add
        self.onChange = onChange
        let draft: PlanDraft, presetID: FocusPreset.ID?
        switch subject {
        case let .new(item):
            draft = planning.draft(for: item, lastBreakMinutes: lastBreakMinutes)
            presetID = draft.workspace?.focusPreset?.id
        case let .edit(.block(block)):
            draft = PlanDraft(block)
            presetID = block.focusPreset?.id
        case let .edit(.plannedBreak(plannedBreak)):
            draft = PlanDraft(plannedBreak)
            presetID = nil
        }
        opened = (draft, presetID)
        _draft = State(initialValue: draft)
        _presetID = State(initialValue: presetID)
    }

    var body: some View {
        if let picker {
            IssuePickerView(picker: picker, close: closePicker, take: take, isForSession: false)
                .issuePickerKeys(picker, close: closePicker, take: take)
                .padding(22)
                .frame(width: 440, height: 420)
        } else if !draft.isBreak, draft.workspace == nil, case .edit = subject {
            ContentUnavailableView("This block has no workspace", systemImage: "exclamationmark.triangle")
                .frame(width: 440, height: 200)
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            if case .new = subject, !planning.workspaces.isEmpty {
                Picker("Kind", selection: Binding(get: { draft.isBreak }, set: choose(isBreak:))) {
                    Text("Block").tag(false)
                    Text("Break").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if !draft.isBreak {
                PlannedBlockRows(
                    draft: $draft, presetID: $presetID, picker: $picker, isNew: subject.isNew, context: context,
                )
            }
            // One row for both kinds, where a break had its name, so a note stays when the kind
            // changes. A break's note is its name. A prompt, as the entry sheet's, so it shows while empty.
            TextField("Note", text: $draft.name, prompt: Text("Add a note"))
            DatePicker("Start", selection: $draft.start, displayedComponents: .hourAndMinute)
            lengthRow
            PlannedBlockNotes(draft: draft, planning: planning, cuts: subject.isNew ? planning.cuts(of: draft) : [])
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
        .navigationTitle(draft.isBreak ? Text("Planned break") : Text("Planned block"))
        .confirmationDialog(
            "Start \(draft.workspace?.name.shownName ?? "") anyway?", isPresented: $asksToStart,
        ) {
            Button("Start anyway") {
                if let countdown {
                    start(with: countdown, anyway: true)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let workspace = draft.workspace, let off = countdown?.dayOff.off(workspace.id) {
                Text(verbatim: outOfOfficeText(off))
            }
        }
    }

    /// Add and Cancel for a new item. For one on the plan, Remove on the
    /// left, then Start now for today's, Cancel and Save.
    private var buttons: some View {
        HStack {
            if case let .edit(item) = subject {
                Button(role: .destructive) {
                    remove(item)
                } label: {
                    item.isBreak ? Text("Remove break") : Text("Remove block")
                }
                Spacer()
                // Only today's item, as the panel offers it. Without a timer there is nothing to start.
                // "Start now", so it is not taken for the Start time above.
                if let countdown, planning.plan.day.bounds.contains(countdown.now), !isStartedBreak(item) {
                    Button("Start now") {
                        start(with: countdown)
                    }
                }
            } else {
                Spacer()
            }
            Button("Cancel", role: .cancel) {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            if case .new = subject {
                Button(action: save) { planning.cuts(of: draft).addTitle }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
    }

    /// As the Start row: the value at the right, by its arrows. In the panel's
    /// words, "1 h 30", so a length never reads as a time of day.
    private var lengthRow: some View {
        LabeledContent("Length") {
            HStack(spacing: 6) {
                Text(blockLength(draft.minutes))
                    .monospacedDigit()
                Stepper("Length", value: $draft.minutes, in: DayPlanner.step ... 24 * 60, step: DayPlanner.step)
                    .labelsHidden()
                    .accessibilityValue(Text(spokenTime(TimeInterval(draft.minutes * 60))))
            }
        }
    }

    /// Takes the kind of a new item, with the length
    /// ``PlanningDay/minutes(choosing:in:for:lastBreakMinutes:)`` gives it.
    private func choose(isBreak: Bool) {
        if case let .new(item) = subject {
            draft.minutes = planning.minutes(
                choosing: isBreak, in: draft, for: item, lastBreakMinutes: lastBreakMinutes,
            )
        }
        draft.isBreak = isBreak
    }

    /// Whether `item` is a break that was started, which is not started again.
    private func isStartedBreak(_ item: PlannedItem) -> Bool {
        if case let .plannedBreak(plannedBreak) = item {
            return plannedBreak.isStarted
        }
        return false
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
            draft.issue = nil
            picker = nil
        case let .use(issue), let .issue(issue):
            draft.issue = issue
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

    /// Adds or saves the draft, and returns whether the plan took it. A
    /// refusal shows in the form.
    private func apply() -> Bool {
        let now = fixedTime ?? .now
        let day = planning.plan.day
        do {
            let planner = DayPlanner(context: context)
            switch subject {
            case .new:
                var draft = draft
                if !draft.isBreak, presetID != draft.workspace?.focusPreset?.id {
                    draft.rhythm = try PresetRoster(context: context).rhythm(ofPreset: presetID)
                }
                try add(draft)
            case let .edit(.block(block)):
                guard var change = PlannedBlockDraft(block), let workspace = draft.workspace else { return false }
                change.workspace = workspace
                change.project = draft.project
                change.issue = draft.issue
                change.start = draft.start
                change.minutes = draft.minutes
                change.note = draft.name
                if presetID != block.focusPreset?.id {
                    change.rhythm = try PresetRoster(context: context).rhythm(ofPreset: presetID)
                }
                try planner.change(block, to: change, on: day, now: now)
            case let .edit(.plannedBreak(plannedBreak)):
                try planner.change(plannedBreak, to: draft, on: day, now: now)
            }
            return true
        } catch {
            refusal = subject.isNew ? insertRefusal(error, running: planning.plan.runningWorkspace) : planRefusal(error)
            return false
        }
    }

    /// Saves what changed, then starts the item now on `countdown`, as the
    /// panel does. While a block's workspace is off, it asks first, and once
    /// confirmed, `anyway`, marks the time off worked anyway.
    private func start(with countdown: Countdown, anyway: Bool = false) {
        guard case let .edit(item) = subject else { return }
        let changed = draft != opened.draft || presetID != opened.presetID
        guard !changed || apply() else { return }
        switch item {
        case let .block(block):
            guard let workspace = block.workspace else { return }
            if countdown.dayOff.off(workspace.id)?.asksBeforeStart == true {
                guard anyway else {
                    asksToStart = true
                    return
                }
                countdown.workAnyway(byStarting: workspace)
            }
            countdown.start(planned: block)
        case let .plannedBreak(plannedBreak):
            countdown.start(plannedBreak: plannedBreak)
        }
        onChange()
        if countdown.lastStepFailed {
            refusal = (item.isBreak ? DayPlanError.breakNotPlanned : .notPlanned).sentence
        } else {
            dismiss()
        }
    }

    private func remove(_ item: PlannedItem) {
        do {
            let planner = DayPlanner(context: context)
            switch item {
            case let .block(block): try planner.remove(block)
            case let .plannedBreak(plannedBreak): try planner.remove(plannedBreak)
            }
            onChange()
            dismiss()
        } catch {
            refusal = planRefusal(error)
        }
    }
}

extension PlannedBlockForm {
    /// What the form is about.
    enum Subject: Identifiable {
        /// A new item, from free time.
        case new(NewPlanItem)
        /// An item on the plan.
        case edit(PlannedItem)

        var id: AnyHashable {
            switch self {
            case let .new(item): item.id
            case let .edit(item): item.id
            }
        }

        /// Whether it is a new item.
        var isNew: Bool {
            if case .new = self {
                return true
            }
            return false
        }
    }
}

/// The moment the previews show.
private let previewNow = Date(timeIntervalSince1970: 1_768_466_490)

/// The sample set and its day at ``previewNow`` with no calendar, or `nil`
/// when they cannot be read, for the previews.
@MainActor
private func samplePlanning() -> (ModelContainer, PlanningDay)? {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    guard let container = ModelContainer.sample else { return nil }
    let day = MeetingDay(previewNow, in: .current, events: [], choices: CalendarChoices([]))
    guard let planning = try? PlanningDay(day, workingHours: .standard, in: container.mainContext, now: previewNow)
    else { return nil }
    return (container, planning)
}

/// The form of a new item at the start of the day's first free time, a
/// break when `isBreak`, for the previews.
@MainActor
private func newItemForm(isBreak: Bool) -> PlannedBlockForm? {
    guard let (container, planning) = samplePlanning(), let opening = planning.openings.first else { return nil }
    return PlannedBlockForm(
        subject: .new(PlanChoice().ask(opening, isBreak: isBreak)), planning: planning,
        context: container.mainContext, fixedTime: previewNow, lastBreakMinutes: nil, add: { _ in }, onChange: {},
    )
}

#Preview("Add a block") {
    newItemForm(isBreak: false)
}

#Preview("Add a break") {
    newItemForm(isBreak: true)
}

/// The form of the item `find` picks or plans in the sample set, for the previews.
@MainActor
private func editForm(_ find: (ModelContext, PlanningDay) throws -> PlannedItem?) -> PlannedBlockForm? {
    guard let (container, planning) = samplePlanning(),
          let item = try? find(container.mainContext, planning)
    else { return nil }
    return PlannedBlockForm(
        subject: .edit(item), planning: planning, context: container.mainContext, fixedTime: previewNow,
        lastBreakMinutes: nil, add: { _ in }, onChange: {},
    )
}

#Preview("Edit a block") {
    editForm { context, _ in
        try context.fetch(FetchDescriptor<TimeBlock>()).first { $0.state == .planned && $0.kind == .work }
            .map(PlannedItem.block)
    }
}

#Preview("Edit a break") {
    editForm { context, planning in
        try .plannedBreak(DayPlanner(context: context).addBreak(
            at: previewNow.addingTimeInterval(3 * 60 * 60), minutes: 60, name: "Lunch", on: planning.plan.day,
            now: previewNow,
        ))
    }
}
