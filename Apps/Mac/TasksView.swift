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
///
/// While a project it lists has a task, a switch offers Report mode in
/// place of the list, see ``TaskReportView``, which opens on this week.
struct TasksView: View {
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void

    @State private var filter = OwnTaskList.Filter.open
    @State private var search = ""
    @State private var chosen: OwnTaskList.Row.ID?
    @State private var mode = TasksPageMode.list
    /// The report's days, or `nil` for this week until he picks others.
    @State private var period: ReportPeriod?
    @State private var workspaceID: UUID?
    @State private var projectID: UUID?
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
        let now = fixedTime ?? max(.now, saved)
        let list = list(at: now)
        Group {
            if let opened, !opened.isDeleted {
                TaskDetailView(
                    task: opened, context: context, fixedTime: fixedTime, onChange: onChange,
                    actions: actions(in: list), back: { self.opened = nil },
                )
            } else if mode == .report, list?.offersReport == true {
                VStack(spacing: 0) {
                    TasksModeSwitch(mode: $mode)
                    TaskReportView(
                        context: context, now: now, period: $period, filter: $filter, workspaceID: $workspaceID,
                        projectID: $projectID, chosen: $chosen, open: open,
                    )
                }
            } else {
                page(list)
            }
        }
        // Keeps the smallest window at 601 pt with the 210 pt sidebar, in the list, a task and Report alike, as
        // Today, History and Proposed do.
        .frame(minWidth: 391)
        .navigationTitle("Tasks")
        .sheet(item: $form) { mode in
            TaskForm(mode: mode, context: context, onChange: onChange) { task in
                (filter, search) = OwnTaskList.showing(task, filter: filter, search: search)
                chosen = OwnTaskList.chosen(afterCreating: task)
            }
        }
        .confirmationDialog(
            // Named as the task reads everywhere, its reference before its title.
            "Delete “\(deleting.map { $0.task.issue.words(in: $0.task.project).line() } ?? "")”?",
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
            // Return confirms, with Keyboard navigation off too, and Escape cancels. A destructive button
            // takes the default only beside a Cancel of our own: with macOS's, the dialog has none.
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: { deleting in
            // No time, no line about it.
            if deleting.time.total > 0, let project = deleting.task.project {
                let hours = blockLength(Int(deleting.time.total / 60))
                let workspace = project.workspace?.name.shownName ?? ""
                Text("Its \(hours) stay on \(workspace) · \(project.name.shownName), as time without a task.")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in
            savedAt = .now
        }
    }

    /// The filter, the search and the list, or a line where it has no row.
    private func page(_ list: OwnTaskList?) -> some View {
        VStack(spacing: 0) {
            if list?.offersReport == true {
                TasksModeSwitch(mode: $mode)
            }
            filterBar
            Group {
                if let list {
                    switch list.empty {
                    case .noTasks:
                        ContentUnavailableView(
                            "No tasks yet", systemImage: "checklist", description: Text("Press ⌘N to add one."),
                        )
                    case .noMatch:
                        ContentUnavailableView("No task matches", systemImage: "magnifyingglass")
                    case nil:
                        rows(list)
                    }
                } else {
                    ContentUnavailableView("The tasks could not be read", systemImage: "exclamationmark.triangle")
                }
            }
            // The rest of the page, so the filter stays at the top over a line in place of the rows.
            .frame(maxHeight: .infinity)
            if let refusal {
                Text(refusal)
                    .foregroundStyle(Color.bad)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
            }
        }
        // ⌘N from the search field. New task's shortcut is matched only in AppKit's pass for shortcuts,
        // which a key can skip, as in an app that is not active, and the field's editor then ends it,
        // as Time review's ⌘[ says.
        .onKeyPress(KeyEquivalent("n"), phases: .down) { key in
            guard key.modifiers == .command, let list else { return .ignored }
            return press(.add, on: chosen, in: list) ? .handled : .ignored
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

    /// Open, Done or All, and the search, at the rows' 28 pt sides, as on Time review and Proposed.
    private var filterBar: some View {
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
        .padding(.horizontal, 28)
        .padding(.top, 16)
        .padding(.bottom, 4)
    }

    /// The rows under their workspace's and project's names, drawn as Time
    /// review's and Proposed's: the column header scrolls with them, and a
    /// hairline stands above each row, 28 pt in from each side.
    private func rows(_ list: OwnTaskList) -> some View {
        List(selection: $chosen) {
            TaskColumns.header
                .taskListRow()
                .selectionDisabled()
            ForEach(list.workspaces) { workspace in
                ForEach(workspace.projects) { project in
                    ProjectHeading(workspace: workspace.workspace, project: project.project)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .taskListRow()
                        .selectionDisabled()
                    ForEach(project.rows) { row in
                        rowView(row, in: list)
                            .overlay(alignment: .top) {
                                Color.line.frame(height: 1)
                            }
                            .taskListRow()
                            .tag(row.id)
                    }
                }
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
            open(task)
        case let .delete(task):
            chosen = task.id
            askToDelete(task)
        case let .create(project):
            form = .new(startingIn: project, among: list.projects)
        }
        return true
    }

    /// Opens `task`'s detail, choosing its row, from the list and from the report.
    private func open(_ task: OwnTask) {
        chosen = task.id
        opened = task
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
        markButton(for: task)
        Button("Delete…", role: .destructive) { delete(task) }
    }

    /// Done for an open task, Reopen for a done one.
    @ViewBuilder
    func markButton(for task: OwnTask) -> some View {
        if task.state == .open {
            Button("Done") { mark(task, .done) }
        } else {
            Button("Reopen") { mark(task, .open) }
        }
    }
}

#Preview {
    if let container = ModelContainer.sample {
        TasksView(context: container.mainContext, fixedTime: Date(timeIntervalSince1970: 1_768_466_490), onChange: {})
            .frame(width: 650, height: 500)
    }
}
