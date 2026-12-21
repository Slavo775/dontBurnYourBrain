import DontBurnCore
import os
import SwiftData
import SwiftUI

/// A task's detail, in place of the Tasks list, with "Tasks" above it to go
/// back, also with ⌘[: its reference, which opens in the browser on a click
/// when it is an `https` address, its note, its actions, its time in all,
/// this week, today and by day or by week, see ``TaskTimeSummary``, and every
/// entry linked to it and its AI time, newest first, see
/// ``DontBurnCore/OwnTaskIntervals``. AI time is read only.
///
/// Start block starts a block of the task's workspace on the task, as a
/// quick start does, see ``DontBurnCore/OwnTask/startWorkspace``: at the
/// workspace's default length and rhythm, switching while a block runs, and
/// asking first while the workspace is off. Not offered for a done task, nor
/// for a project whose time is not tracked.
///
/// ↑ and ↓ choose an entry, Return, Space or a click opens its sheet, Delete asks
/// to delete it, and ⌘N adds one, through the entry sheet for a task, see
/// ``EntryForm``. Each entry has Edit…, Split… and Delete… in its context
/// menu and as VoiceOver's actions. For a project whose time is not
/// tracked, it says so, and offers no Add interval.
struct TaskDetailView: View {
    let task: OwnTask
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void
    /// Edit…, Done or Reopen, and Delete… for the task.
    let actions: TaskActions
    /// Goes back to the list.
    let back: () -> Void

    @State private var chosen: DayLog.Item.ID?
    /// Whether its time shows by week rather than by day.
    @State private var byWeek = false
    @State private var form: EntryForm.Mode?
    @State private var splitting: TimeEntry?
    @State private var deleting: TimeEntry?
    @State private var deleteError: EntryChangeError?
    /// Whether Start block asks first, its workspace off.
    @State private var asksToStart = false
    @Environment(Countdown.self) private var countdown: Countdown?
    /// The latest save of the store, so a change shows at once.
    @State private var savedAt = Date.now
    @FocusState private var isFocused: Bool

    var body: some View {
        let saved = savedAt
        let now = fixedTime ?? max(.now, saved)
        let intervals = intervals(at: now)
        VStack(alignment: .leading, spacing: 0) {
            TaskHeader(
                task: task, actions: actions, takesIntervals: intervals?.takesIntervals,
                start: countdown != nil && task.startWorkspace != nil ? { startBlock() } : nil,
            )
            Group {
                if let intervals {
                    if intervals.rows.isEmpty {
                        ContentUnavailableView(
                            "No time on this task yet", systemImage: "clock",
                            description: intervals.takesIntervals ? Text("Press ⌘N to add an interval.") : nil,
                        )
                    } else {
                        rows(intervals)
                    }
                } else {
                    ContentUnavailableView(
                        "The task's time could not be read", systemImage: "exclamationmark.triangle",
                    )
                }
            }
            // The rest of the page, so the header stays at the top over a line in place of the intervals.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Above the detail, as Time review's "Back to", since the toolbar has no room left at the window's
        // narrowest.
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Button(action: back) {
                    Label("Tasks", systemImage: "chevron.left")
                }
                .keyboardShortcut("[")
                Spacer(minLength: 0)
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.tint)
            .padding(.horizontal, 28)
            .padding(.top, 14)
        }
        // ⌘[ from a field, as Time review opened from a day takes it.
        .onKeyPress(KeyEquivalent("["), phases: .down) { press in
            guard press.modifiers == .command else { return .ignored }
            back()
            return .handled
        }
        .toolbar {
            // Not offered at all, rather than dimmed, for a project whose time is not tracked: the header says why.
            if let intervals, intervals.takesIntervals {
                ToolbarItem {
                    Button("Add interval", systemImage: "plus") {
                        press(.add, on: chosen, in: intervals)
                    }
                    .keyboardShortcut("n")
                }
            }
        }
        .sheet(item: $form) { mode in
            EntryForm(mode: mode, task: task, context: context, fixedTime: fixedTime, onChange: onChange) { entry in
                chosen = OwnTaskIntervals.chosen(afterAdding: entry)
            }
        }
        .sheet(item: $splitting) { entry in
            SplitForm(entry: entry, context: context, fixedTime: fixedTime, onChange: onChange)
        }
        .confirmationDialog(
            "Delete this interval?",
            isPresented: Binding(get: { deleting != nil }, set: {
                if !$0 {
                    deleting = nil
                }
            }),
            presenting: deleting,
        ) { entry in
            Button("Delete", role: .destructive) {
                delete(entry, in: intervals)
            }
            // Return confirms, with Keyboard navigation off too, and Escape cancels. A destructive button
            // takes the default only beside a Cancel of our own: with macOS's, the dialog has none.
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            // By its day, since a task's intervals lie on many days, all in one workspace.
            let day = entry.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
            Text("\(day), \(timeRange(entry.start, entry.end ?? now)), is removed for good.")
        }
        .confirmationDialog(
            "Start \(task.startWorkspace?.name.shownName ?? "") anyway?", isPresented: $asksToStart,
        ) {
            Button("Start anyway") { startBlock(anyway: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let workspace = task.startWorkspace, let off = countdown?.dayOff.off(workspace.id) {
                Text(verbatim: outOfOfficeText(off))
            }
        }
        .alert(
            "The entry was not deleted",
            isPresented: Binding(get: { deleteError != nil }, set: {
                if !$0 {
                    deleteError = nil
                }
            }),
            presenting: deleteError,
        ) { _ in
            Button("OK") {}
        } message: { error in
            Text(error.sentence)
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
    }

    /// The task's time, then its entries and AI time, newest first, under
    /// their column header, drawn as the Tasks list's rows.
    private func rows(_ intervals: OwnTaskIntervals) -> some View {
        List(selection: $chosen) {
            TaskTimeSummary(summary: intervals.summary, byWeek: $byWeek)
            IntervalColumns.header
                // Apart from the time above, as a new table.
                .padding(.top, 18)
                .taskListRow()
                .selectionDisabled()
            ForEach(intervals.rows) { row in
                Group {
                    switch row {
                    case let .entry(item):
                        Button {
                            press(.open, on: item.id, in: intervals)
                        } label: {
                            IntervalRow(item: item)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // The whole note, which the Note column may cut. On the button, so it is given once,
                        // not once for each of the row's texts.
                        .help(Text(verbatim: item.shownNote ?? ""))
                        .accessibilityLabel(IntervalRow.spokenLabel(item))
                        .accessibilityActions { entryButtons(item.entry) }
                        .contextMenu { entryButtons(item.entry) }
                    case let .accepted(accepted):
                        AcceptedRow(accepted: accepted)
                    }
                }
                .overlay(alignment: .top) {
                    Color.line.frame(height: 1)
                }
                .taskListRow()
                .tag(row.id)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // The time's lines are History's 26 pt, lower than the list's own least height.
        .environment(\.defaultMinListRowHeight, 0)
        // As the Tasks list, so the keys work with Keyboard navigation off too.
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(keys: [.return, .space], phases: .down) { _ in
            press(.open, on: chosen, in: intervals) ? .handled : .ignored
        }
        .onDeleteCommand { press(.remove, on: chosen, in: intervals) }
    }

    /// Edit…, Split… and Delete… for `entry`, as Today's list offers them.
    @ViewBuilder
    private func entryButtons(_ entry: TimeEntry) -> some View {
        Button("Edit…") { form = .edit(entry) }
        Button("Split…") { splitting = entry }
            .disabled(EntryEditor.isNoteOnly(entry) || EntryEditor.splitTimes(for: entry, calendar: .current) == nil)
        Button("Delete…", role: .destructive) { deleting = entry }
            .disabled(EntryEditor.isNoteOnly(entry))
    }

    /// Takes `intent` on the entry `id`, as ``DontBurnCore/OwnTaskIntervals/action(_:on:)``
    /// says, and returns whether it did anything.
    @discardableResult
    private func press(
        _ intent: OwnTaskList.Intent, on id: DayLog.Item.ID?, in intervals: OwnTaskIntervals,
    ) -> Bool {
        guard let action = intervals.action(intent, on: id) else { return false }
        switch action {
        case let .edit(entry):
            chosen = id
            form = .edit(entry)
        case let .delete(entry):
            chosen = id
            deleting = entry
        case .add:
            form = .add(day: fixedTime ?? .now)
        }
        return true
    }

    /// Starts a block on the task now, as a quick start does: of its
    /// workspace, at its default length and rhythm, naming its project and
    /// the task. While the workspace is off it asks first, and once
    /// confirmed, `anyway`, marks the time off worked anyway.
    private func startBlock(anyway: Bool = false) {
        guard let countdown, let workspace = task.startWorkspace else { return }
        if countdown.dayOff.off(workspace.id)?.asksBeforeStart == true {
            guard anyway else {
                asksToStart = true
                return
            }
            countdown.workAnyway(byStarting: workspace)
        }
        countdown.start(
            workspace, minutes: workspace.defaultBlockMinutes, presetID: workspace.focusPreset?.id,
            project: task.project, issue: task.issue,
        )
    }

    /// Deletes `entry`, choosing the entry ``DontBurnCore/OwnTaskIntervals/chosen(afterRemoving:)`` says.
    private func delete(_ entry: TimeEntry, in intervals: OwnTaskIntervals?) {
        let next = intervals?.chosen(afterRemoving: entry.persistentModelID)
        do {
            try EntryEditor(context: context).delete(entry, at: fixedTime ?? .now)
            chosen = next
        } catch let error as EntryChangeError {
            deleteError = error
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not delete an entry: \(error.localizedDescription)")
        }
        onChange()
    }

    /// The task's entries at `now`, or `nil` once the reason they could not be read is logged.
    private func intervals(at now: Date) -> OwnTaskIntervals? {
        do {
            return try OwnTaskIntervals(task, in: context, now: now, calendar: .current)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not read a task's entries: \(error.localizedDescription)")
            return nil
        }
    }
}

#Preview {
    let context = ModelContainer.sample?.mainContext
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    let tasks = context.flatMap { try? $0.fetch(FetchDescriptor<OwnTask>()) } ?? []
    if let context, let task = tasks.first(where: { $0.reference == "GLX-101" }) {
        TaskDetailView(
            task: task, context: context, fixedTime: Date(timeIntervalSince1970: 1_768_466_490),
            onChange: {}, actions: TaskActions(edit: { _ in }, mark: { _, _ in }, delete: { _ in }), back: {},
        )
        .frame(width: 650, height: 500)
    }
}
