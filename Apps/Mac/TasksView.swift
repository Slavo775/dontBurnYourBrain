import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The Tasks page: the own tasks of the projects that use them, grouped by
/// workspace, then project, with the time on each, see
/// ``DontBurnCore/OwnTaskList``. A filter, Open, Done or All, and a search
/// stand above the rows.
///
/// ↑ and ↓ choose a row, Return, Space or a click opens its detail in place of the
/// list, see ``TaskDetailView``, Delete asks to delete it, and ⌘N makes a
/// new task, which is then chosen. Each row has Edit…, Done or Reopen, and
/// Delete… in its context menu and as VoiceOver's actions. Deleting asks
/// first, naming the task's time, which stays its project's. The page reads
/// the store again after each save, not every second.
struct TasksView: View {
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void

    @State private var filter = OwnTaskList.Filter.open
    @State private var search = ""
    @State private var chosen: OwnTaskList.Row.ID?
    /// The task whose detail shows in place of the list, or `nil`.
    @State private var opened: OwnTask?
    /// The open sheet of a new task or of a task's fields, or `nil`.
    @State private var form: TaskForm.Mode?
    /// The task he is asked to confirm the deletion of, with its time then.
    @State private var deleting: (task: OwnTask, time: OwnTaskTime)?
    /// Why the store refused a change, or `nil`.
    @State private var refusal: String?
    /// The latest save of the store, so a change shows at once.
    @State private var savedAt = Date.now
    @FocusState private var isFocused: Bool

    var body: some View {
        let saved = savedAt
        let list = list(at: fixedTime ?? max(.now, saved))
        Group {
            if let opened, !opened.isDeleted {
                TaskDetailView(
                    task: opened, context: context, fixedTime: fixedTime, onChange: onChange,
                    actions: actions(in: list), back: { self.opened = nil },
                )
            } else {
                page(list)
            }
        }
        .navigationTitle("Tasks")
        .sheet(item: $form) { mode in
            TaskForm(mode: mode, context: context, onChange: onChange) { task in
                (filter, search) = OwnTaskList.showing(task, filter: filter, search: search)
                chosen = OwnTaskList.chosen(afterCreating: task)
            }
        }
        .confirmationDialog(
            "Delete this task?",
            isPresented: Binding(get: { deleting != nil }, set: {
                if !$0 {
                    deleting = nil
                }
            }),
            presenting: deleting,
        ) { deleting in
            Button("Delete", role: .destructive) {
                delete(deleting.task, in: list)
            }
        } message: { deleting in
            // No time, no line about it.
            if deleting.time.total > 0, let project = deleting.task.project {
                let hours = Duration.seconds(deleting.time.total)
                    .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
                let workspace = project.workspace?.name.shownName ?? ""
                Text("Its \(hours) stay on \(workspace) · \(project.name.shownName) without a task.")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
    }

    /// The filter, the search and the list, or a line where it has no row.
    private func page(_ list: OwnTaskList?) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Show", selection: $filter) {
                    Text("Open").tag(OwnTaskList.Filter.open)
                    Text("Done").tag(OwnTaskList.Filter.done)
                    Text("All").tag(OwnTaskList.Filter.all)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                TextField("Search", text: $search, prompt: Text("Search tasks"))
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            if let list {
                if let empty = list.empty {
                    Text(emptyLine(empty))
                        .foregroundStyle(Color.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    rows(list)
                }
            } else {
                ContentUnavailableView("The tasks could not be read", systemImage: "exclamationmark.triangle")
            }
            if let refusal {
                Text(refusal)
                    .foregroundStyle(Color.bad)
                    .padding(12)
            }
        }
        .toolbar {
            ToolbarItem {
                Button("New task", systemImage: "plus") {
                    if let list {
                        press(.add, on: chosen, in: list)
                    }
                }
                .keyboardShortcut("n")
                .disabled(list?.projects.isEmpty != false)
            }
        }
    }

    /// The rows under their workspace's and project's names.
    private func rows(_ list: OwnTaskList) -> some View {
        List(selection: $chosen) {
            Section {
                ForEach(list.workspaces) { workspace in
                    ForEach(workspace.projects) { project in
                        ProjectHeading(workspace: workspace.workspace, project: project.project)
                            .listRowSeparator(.hidden)
                            .selectionDisabled()
                        ForEach(project.rows) { row in
                            rowView(row, in: list)
                                .listRowSeparatorTint(Color.line)
                                .tag(row.id)
                        }
                    }
                }
            } header: {
                TaskColumns.header
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // With Keyboard navigation off Tab never leaves the sidebar, so the list takes the focus when
        // it shows, as Today's list does.
        .focused($isFocused)
        .onAppear { isFocused = true }
        .onKeyPress(keys: [.return, .space], phases: .down) { _ in
            press(.open, on: chosen, in: list) ? .handled : .ignored
        }
        .onDeleteCommand { press(.remove, on: chosen, in: list) }
    }

    /// `row` as a plain button that opens it, with its actions.
    private func rowView(_ row: OwnTaskList.Row, in list: OwnTaskList) -> some View {
        let actions = actions(in: list)
        return Button {
            press(.open, on: row.id, in: list)
        } label: {
            TaskRow(row: row)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // On the button itself, so it stays one element that VoiceOver can press.
        .accessibilityLabel(TaskRow.spokenLabel(row))
        .accessibilityActions { actions.buttons(for: row.task) }
        .contextMenu { actions.buttons(for: row.task) }
    }

    /// Takes `intent` on the row `id`, as ``DontBurnCore/OwnTaskList/action(_:on:)``
    /// says, and returns whether it did anything.
    @discardableResult
    private func press(_ intent: OwnTaskList.Intent, on id: OwnTaskList.Row.ID?, in list: OwnTaskList) -> Bool {
        guard let action = list.action(intent, on: id) else { return false }
        switch action {
        case let .open(task):
            chosen = task.id
            opened = task
        case let .delete(task):
            chosen = task.id
            askToDelete(task)
        case let .create(project):
            form = .new(startingIn: project, among: list.projects)
        }
        return true
    }

    /// Edit…, Done or Reopen, and Delete… for a task, in the list and in its detail.
    private func actions(in list: OwnTaskList?) -> TaskActions {
        TaskActions(
            edit: { form = .edit($0) },
            mark: { mark($0, as: $1, in: list) },
            delete: askToDelete,
        )
    }

    /// Asks to delete `task`, naming its time up to now.
    private func askToDelete(_ task: OwnTask) {
        do {
            deleting = try (task, OwnTaskTime.of(task, in: context, now: fixedTime ?? .now, calendar: .current))
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not read a task's time: \(error.localizedDescription)")
            refusal = String(localized: "The task could not be deleted.")
        }
    }

    /// Deletes `task`, choosing the row ``DontBurnCore/OwnTaskList/chosen(afterRemoving:)``
    /// says in `list`, and goes back to the list.
    private func delete(_ task: OwnTask, in list: OwnTaskList?) {
        let next = list?.chosen(afterRemoving: task.id)
        do {
            try OwnTaskRoster(context: context).delete(task)
            refusal = nil
            opened = nil
            chosen = next
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not delete a task: \(error.localizedDescription)")
            refusal = String(localized: "The task could not be deleted.")
        }
        onChange()
    }

    /// Marks `task` done or open again, choosing the row
    /// ``DontBurnCore/OwnTaskList/chosen(afterMarking:as:)`` says in `list`.
    private func mark(_ task: OwnTask, as state: OwnTaskState, in list: OwnTaskList?) {
        let next = list?.chosen(afterMarking: task.id, as: state)
        do {
            try OwnTaskRoster(context: context).mark(task, as: state)
            refusal = nil
            chosen = next
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not mark a task: \(error.localizedDescription)")
            refusal = String(localized: "The task could not be changed.")
        }
        onChange()
    }

    /// The list at `now`, or `nil` once the reason it could not be read is logged.
    private func list(at now: Date) -> OwnTaskList? {
        do {
            return try OwnTaskList(in: context, filter: filter, search: search, now: now, calendar: .current)
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not read the tasks: \(error.localizedDescription)")
            return nil
        }
    }

    private func emptyLine(_ empty: OwnTaskList.Empty) -> String {
        switch empty {
        case .noTasks: String(localized: "No tasks yet. Press ⌘N to add one.")
        case .noMatch: String(localized: "No task matches.")
        }
    }
}

/// What a task's actions do, through the sheets and the confirmation
/// ``TasksView`` holds.
@MainActor
struct TaskActions {
    let edit: (OwnTask) -> Void
    let mark: (OwnTask, OwnTaskState) -> Void
    let delete: (OwnTask) -> Void

    /// Edit…, Done or Reopen, and Delete…, for a menu or VoiceOver.
    @ViewBuilder
    func buttons(for task: OwnTask) -> some View {
        Button("Edit…") { edit(task) }
        if task.state == .open {
            Button("Done") { mark(task, .done) }
        } else {
            Button("Reopen") { mark(task, .open) }
        }
        Button("Delete…", role: .destructive) { delete(task) }
    }
}

/// One task's row: its reference, title, time this week and in total, and
/// when it was last worked on. A done task is muted.
struct TaskRow: View {
    let row: OwnTaskList.Row

    var body: some View {
        let isDone = row.task.state == .done
        HStack(spacing: TaskColumns.spacing) {
            Text(verbatim: row.task.reference ?? "")
                .foregroundStyle(Color.muted)
                .frame(width: TaskColumns.reference, alignment: .leading)
            Text(verbatim: row.task.title)
                .foregroundStyle(isDone ? Color.muted : Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(MenuBarLabel.hoursAndMinutes(row.time.thisWeek))
                .frame(width: TaskColumns.time, alignment: .trailing)
            Text(MenuBarLabel.hoursAndMinutes(row.time.total))
                .fontWeight(.semibold)
                .frame(width: TaskColumns.time, alignment: .trailing)
            Text(verbatim: row.time.lastWorked?.formatted(.dateTime.day().month(.abbreviated)) ?? "–")
                .foregroundStyle(Color.muted)
                .frame(width: TaskColumns.lastWorked, alignment: .trailing)
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(minHeight: 30)
    }

    /// "GLX-101, Retry the nightly import, this week 1 hour, total 3 hours,
    /// last worked 12 January", with "done" after the title for a done task.
    static func spokenLabel(_ row: OwnTaskList.Row) -> Text {
        let name = [row.task.reference, row.task.title].compactMap(\.self).joined(separator: ", ")
        let week = spokenTime(row.time.thisWeek), total = spokenTime(row.time.total)
        let last = row.time.lastWorked?.formatted(.dateTime.day().month(.wide)) ?? String(localized: "never")
        return row.task.state == .done
            ? Text("\(name), done, this week \(week), total \(total), last worked \(last)")
            : Text("\(name), this week \(week), total \(total), last worked \(last)")
    }
}

/// The list's columns and their header.
enum TaskColumns {
    static let spacing: CGFloat = 12
    static let reference: CGFloat = 76
    static let time: CGFloat = 44
    static let lastWorked: CGFloat = 56

    static var header: some View {
        HStack(alignment: .lastTextBaseline, spacing: spacing) {
            Text("Reference").frame(width: reference, alignment: .leading)
            Text("Title").frame(maxWidth: .infinity, alignment: .leading)
            Text("This week").frame(width: time, alignment: .trailing)
            Text("Total").frame(width: time, alignment: .trailing)
            Text("Last worked").frame(width: lastWorked, alignment: .trailing)
        }
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
        .font(.caption.weight(.semibold))
        .foregroundStyle(Color.muted)
        // Each row names its columns for VoiceOver.
        .accessibilityHidden(true)
    }
}

#Preview {
    if let container = ModelContainer.sample {
        TasksView(context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490), onChange: {})
            .frame(width: 650, height: 500)
    }
}
