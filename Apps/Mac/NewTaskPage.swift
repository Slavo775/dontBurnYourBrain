import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The issue picker's New task page, in place of its list: the picker's own
/// "Issue for" title with Back, then the outlined "New task" card of
/// Proposed's Accept sheet, with Title, which opens as the typed text and
/// takes typing at once, Reference, and Add. Add, or Return, adds the task to
/// the picker's project and takes it, see
/// ``DontBurnCore/IssuePicker/addNewTask()`` and
/// ``DontBurnCore/IssuePicker/createNewTask()``. Back, or Escape, goes back to the
/// list. A refusal shows under the fields.
///
/// It reads the task through the picker, because the page updates once more
/// after Back, Escape or Add cleared it, and then reads an empty task.
struct NewTaskPage: View {
    let picker: IssuePicker
    /// Adds the task, as Return does.
    let add: () -> Void

    @FocusState private var isTitleFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PanelTitle("Issue for \(picker.title)") {
                PanelBackButton(action: picker.closeNewTask)
            }
            // One line, so a long name is cut and never pushes Back, as on the list.
            .lineLimit(1)
            VStack(alignment: .leading, spacing: 8) {
                Text("New task")
                    .fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                field("Title", text: text(\.title), prompt: "What is to be done")
                    .focused($isTitleFocused)
                HStack(spacing: 8) {
                    field("Reference", text: text(\.reference), prompt: "A number or an https address")
                    Button("Add", action: add)
                        .buttonStyle(PanelButtonStyle(isOnSurface: true))
                        .disabled(picker.newTask?.isBeingAdded == true)
                }
                if let refusal {
                    Text(verbatim: refusal)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.bad)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .startRowSurface(isGhost: true)
            Spacer(minLength: 0)
        }
        .onAppear {
            // A turn later, once the field is in the window, as the picker's own field.
            Task { isTitleFocused = true }
        }
    }

    /// Why the latest Add made no task, or `nil`.
    private var refusal: String? {
        switch picker.newTask?.refusal {
        case nil: nil
        case .emptyTitle: String(localized: "A task needs a title.")
        case .notSaved: String(localized: "The task could not be added.")
        case .notCreated: picker.newTaskError?.newTaskMessage(for: picker.tracker?.kind)
        }
    }

    /// One of the task's texts, empty once the task is gone, where typing changes nothing.
    private func text(_ path: WritableKeyPath<IssuePicker.NewTask, String>) -> Binding<String> {
        Binding(get: { picker.newTask?[keyPath: path] ?? "" }, set: { picker.newTask?[keyPath: path] = $0 })
    }

    /// A field drawn as the picker's: plain, on the sunken colour.
    private func field(_ label: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey) -> some View {
        TextField(label, text: text, prompt: Text(prompt))
            .textFieldStyle(.plain)
            // A plain field with a prompt reads only the prompt, so VoiceOver gets a name by hand.
            .accessibilityLabel(Text(label))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.sunken, in: .rect(cornerRadius: 8))
    }
}

extension IssuePicker {
    /// Adds the New task page's task and takes its line with `take`, as
    /// ``DontBurnCore/IssuePicker/addNewTask()`` says, or, for a project
    /// without own tasks, ``DontBurnCore/IssuePicker/createNewTask()``. A
    /// refusal stays on the page, which says why.
    func addNewTask(take: @escaping (Row) -> Void) {
        guard taskProject != nil else {
            // Not the view's task: once asked for, the task is made, also when the picker closes.
            Task {
                if let row = await createNewTask() {
                    take(row)
                }
            }
            return
        }
        do {
            if let row = try addNewTask() {
                take(row)
            }
        } catch {
            // A blank title is the owner's to fix, and the page asks for one. Anything else is logged.
            guard !(error is OwnTaskError) else { return }
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "tasks")
                .error("Could not add a task: \(error.localizedDescription)")
        }
    }
}

extension Error {
    /// What the user reads when a tracker of `kind` created no task for this
    /// reason. Asked again, it makes the task once, so an answer that was
    /// lost needs no look.
    func newTaskMessage(for kind: TrackerKind?) -> String {
        if case IssueTrackerError.noAnswer = self as any Error {
            return String(localized: "No answer came. Add it again, and the task is there once.")
        }
        return kind.map { trackerMessage(for: $0) } ?? trackerMessage
    }
}

/// A picker over the sample's Data platform, which uses own tasks, with `typed` in its field.
@MainActor
private func previewPicker(typed: String) -> IssuePicker {
    let context = ModelContainer.sample?.mainContext
    // A preview that cannot read the sample shows the picker without tasks, so failing is fine here.
    let projects = context.flatMap { try? $0.fetch(FetchDescriptor<Project>()) } ?? []
    let picker = IssuePicker(
        title: "Data platform", current: nil, earlier: [], tracker: nil, clock: ContinuousClock(),
        taskProject: projects.first { $0.name == "Data platform" },
    )
    picker.text = typed
    return picker
}

#Preview("Own tasks") {
    IssuePickerView(picker: previewPicker(typed: ""), close: {}, take: { _ in }, isForSession: false)
        .padding(22)
        .frame(width: 328, height: 420)
        .panelSurface()
}

#Preview("New task") {
    let picker = previewPicker(typed: "Fix the importer")
    _ = picker.choose(.newTask)
    return IssuePickerView(picker: picker, close: {}, take: { _ in }, isForSession: false)
        .padding(22)
        .frame(width: 328, height: 420)
        .panelSurface()
}
