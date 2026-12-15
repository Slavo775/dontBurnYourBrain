import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The sheet that makes an own task or changes one, drawn as the entry
/// sheet: a new task's project, which never changes after, then its title,
/// reference and note. A refused change shows the sentence that says why,
/// see ``DontBurnCore/OwnTaskRoster``.
struct TaskForm: View {
    /// What the sheet does.
    enum Mode: Identifiable {
        /// Makes a task in one of `projects`, starting on `project`.
        case new(startingIn: Project, among: [Project])
        /// Changes a task's title, reference and note.
        case edit(OwnTask)

        var id: AnyHashable {
            switch self {
            case .new: "new"
            case let .edit(task): task.id
            }
        }
    }

    let mode: Mode
    let context: ModelContext
    let onChange: () -> Void
    /// Called with the task it made, after `onChange`.
    let created: (OwnTask) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var project: Project?
    @State private var title: String
    @State private var reference: String
    @State private var note: String
    @State private var refusal: String?

    init(mode: Mode, context: ModelContext, onChange: @escaping () -> Void, created: @escaping (OwnTask) -> Void) {
        self.mode = mode
        self.context = context
        self.onChange = onChange
        self.created = created
        switch mode {
        case let .new(project, _):
            _project = State(initialValue: project)
            _title = State(initialValue: "")
            _reference = State(initialValue: "")
            _note = State(initialValue: "")
        case let .edit(task):
            _project = State(initialValue: task.project)
            _title = State(initialValue: task.title)
            _reference = State(initialValue: task.reference ?? "")
            _note = State(initialValue: task.note)
        }
    }

    var body: some View {
        Form {
            if case let .new(_, projects) = mode {
                Picker("Project", selection: $project) {
                    ForEach(projects) { project in
                        Text(verbatim: projectName(project)).tag(Optional(project))
                    }
                }
            } else if let project {
                // Fixed, as the interval sheet's Task line, so he sees whose task he changes.
                LabeledContent("Project", value: projectName(project))
            }
            // Prompts, so an empty field reads as one in the grouped form.
            TextField("Title", text: $title, prompt: Text("What is to be done"))
            TextField("Reference", text: $reference, prompt: Text("A number or an https address"))
            TextField("Note", text: $note, prompt: Text("Add a note"), axis: .vertical)
                .lineLimit(3 ... 6)
            if let refusal {
                Text(refusal)
                    .foregroundStyle(Color.bad)
            }
        }
        .formStyle(.grouped)
        // An inset rather than a row under the form, so the form's background
        // runs on under the buttons, with no seam in dark.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        // As wide as the entry sheet, so the sheets match.
        .frame(width: 440)
        .navigationTitle(isNew ? "New task" : "Edit task")
    }

    private var isNew: Bool {
        if case .new = mode {
            return true
        }
        return false
    }

    /// "Acme · Web shop".
    private func projectName(_ project: Project) -> String {
        String(localized: "\(project.workspace?.name.shownName ?? "") · \(project.name.shownName)")
    }

    private func save() {
        let roster = OwnTaskRoster(context: context)
        do {
            switch mode {
            case .new:
                // The picker always holds one of the projects it was opened with.
                guard let project else { return }
                let task = try roster.create(title: title, reference: reference, note: note, in: project)
                onChange()
                created(task)
            case let .edit(task):
                try roster.edit(task, title: title, reference: reference, note: note)
                onChange()
            }
            dismiss()
        } catch OwnTaskError.emptyTitle {
            refusal = String(localized: "A task needs a title.")
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not save a task: \(error.localizedDescription)")
            refusal = String(localized: "The task could not be saved.")
        }
    }
}

#Preview("New") {
    let context = ModelContainer.sample?.mainContext
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    let projects = context.flatMap { try? OwnTaskList.projects(in: $0) } ?? []
    if let context, let first = projects.first {
        TaskForm(
            mode: .new(startingIn: first, among: projects), context: context, onChange: {},
            created: { _ in },
        )
    }
}
