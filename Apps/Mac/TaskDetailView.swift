import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// A task's detail, in place of the Tasks list, with "Tasks" above it to go
/// back, also with ⌘[: its reference, which opens in the browser on a click
/// when it is an `https` address, its note, its actions, and every entry
/// linked to it, newest first, see ``DontBurnCore/OwnTaskIntervals``.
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
    @State private var form: EntryForm.Mode?
    @State private var splitting: TimeEntry?
    @State private var deleting: TimeEntry?
    @State private var deleteError: EntryChangeError?
    /// The latest save of the store, so a change shows at once.
    @State private var savedAt = Date.now
    @FocusState private var isFocused: Bool

    var body: some View {
        let saved = savedAt
        let now = fixedTime ?? max(.now, saved)
        let intervals = intervals(at: now)
        VStack(alignment: .leading, spacing: 0) {
            header(intervals)
            if let intervals {
                if intervals.items.isEmpty {
                    Text("No time on this task yet.")
                        .foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    rows(intervals)
                }
            } else {
                ContentUnavailableView("The task's time could not be read", systemImage: "exclamationmark.triangle")
            }
        }
        // Above the detail, since the toolbar has no room left at the window's narrowest.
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
            .padding(.horizontal, 20)
            .padding(.top, 14)
        }
        // ⌘[ from a field, as Time review opened from a day takes it.
        .onKeyPress(KeyEquivalent("["), phases: .down) { press in
            guard press.modifiers == .command else { return .ignored }
            back()
            return .handled
        }
        .toolbar {
            ToolbarItem {
                Button("Add interval", systemImage: "plus") {
                    if let intervals {
                        press(.add, on: chosen, in: intervals)
                    }
                }
                .keyboardShortcut("n")
                .disabled(intervals?.takesIntervals != true)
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
            "Delete this entry?",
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
        } message: { entry in
            let name = entry.workspace?.name.shownName ?? ""
            Text("\(name) \(timeRange(entry.start, entry.end ?? now)) is removed for good.")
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

    /// The task's reference, title, note and actions, and why it takes no
    /// time when its project's is not tracked.
    private func header(_ intervals: OwnTaskIntervals?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reference = task.reference {
                if let address = task.issue.browserAddress {
                    // Only an `https` address, and only because the owner asked.
                    Button(reference) { NSWorkspace.shared.open(address) }
                        .buttonStyle(.link)
                        .help(Text("Open in the browser"))
                } else {
                    Text(verbatim: reference)
                        .foregroundStyle(Color.muted)
                        .textSelection(.enabled)
                }
            }
            Text(verbatim: task.title)
                .font(.title2.weight(.semibold))
            if task.state == .done {
                Text("Done")
                    .foregroundStyle(Color.muted)
            }
            if !task.note.isEmpty {
                Text(verbatim: task.note)
                    .foregroundStyle(Color.muted)
                    .textSelection(.enabled)
            }
            HStack(spacing: 8) {
                actions.buttons(for: task)
            }
            .controlSize(.small)
            if intervals?.takesIntervals == false {
                Text("This project's time is not tracked, so its tasks take no time.")
                    .foregroundStyle(Color.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    /// The entries, newest first.
    private func rows(_ intervals: OwnTaskIntervals) -> some View {
        List(selection: $chosen) {
            ForEach(intervals.items) { item in
                Button {
                    press(.open, on: item.id, in: intervals)
                } label: {
                    IntervalRow(item: item)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(IntervalRow.spokenLabel(item))
                .accessibilityActions { entryButtons(item.entry) }
                .contextMenu { entryButtons(item.entry) }
                .listRowSeparatorTint(Color.line)
                .tag(item.id)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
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

/// One entry of a task: its day, its times, its length and its note.
struct IntervalRow: View {
    let item: DayLog.Item

    var body: some View {
        HStack(spacing: EntryColumns.spacing) {
            Text(item.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                .frame(width: 96, alignment: .leading)
            (item.isRunning ? Text("\(timeOfDay(item.start))–now") : Text(verbatim: timeRange(item.start, item.end)))
                .frame(width: 110, alignment: .leading)
            Text(MenuBarLabel.hoursAndMinutes(item.length))
                .fontWeight(.semibold)
                .frame(width: EntryColumns.length, alignment: .trailing)
            Text(item.entry.note)
                .foregroundStyle(Color.muted)
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(minHeight: 30)
    }

    /// "Monday 12 January, from 13:30 to 15:30, 2 hours, the note".
    static func spokenLabel(_ item: DayLog.Item) -> Text {
        let day = item.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let until = item.isRunning ? String(localized: "now") : timeOfDay(item.end)
        let length = spokenTime(item.length)
        return item.entry.note.isEmpty
            ? Text("\(day), from \(timeOfDay(item.start)) to \(until), \(length)")
            : Text("\(day), from \(timeOfDay(item.start)) to \(until), \(length), \(item.entry.note)")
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
