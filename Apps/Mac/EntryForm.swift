import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The sheet that corrects an entry or adds one by hand: start, end,
/// workspace, kind, issue and note. A refused change shows the sentence that
/// says why. The issue's picker shows in place of the form, with the
/// tracker of the entry's project when it has one. For a project whose time
/// is not tracked, the issue shows only when the entry has one, to take off.
/// The issue reads as ``DontBurnCore/Issue/words(in:)`` says.
///
/// For an own task's interval, opened from the task's detail, one fixed
/// line names the task's workspace, project and task in place of the
/// workspace, the kind and the issue, and a Length row stays in step with
/// the end. A new one is work on the task, see
/// ``DontBurnCore/EntryEditor/add(_:on:at:)``.
struct EntryForm: View {
    /// What the form does.
    enum Mode: Identifiable {
        /// Adds a manual entry on the day that contains the date.
        case add(day: Date)
        /// Corrects a stored entry.
        case edit(TimeEntry)

        var id: AnyHashable {
            switch self {
            case let .add(day): day
            case let .edit(entry): entry.persistentModelID
            }
        }
    }

    let mode: Mode
    /// The own task whose interval it adds or corrects, or `nil` for any entry.
    let task: OwnTask?
    let context: ModelContext
    let fixedTime: Date?
    let onChange: () -> Void
    /// Called with the entry it added, after `onChange`.
    let added: (TimeEntry) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.trackers) private var trackers
    @State private var draft: EntryDraft
    @State private var refusal: String?
    /// The open issue picker, shown in place of the form, or `nil`.
    @State private var picker: IssuePicker?
    /// A task's interval's length as typed, or `nil` while it shows the draft's.
    @State private var typedLength: String?

    init(
        mode: Mode, task: OwnTask? = nil, context: ModelContext, fixedTime: Date?, onChange: @escaping () -> Void,
        added: @escaping (TimeEntry) -> Void = { _ in },
    ) {
        self.mode = mode
        self.task = task
        self.context = context
        self.fixedTime = fixedTime
        self.onChange = onChange
        self.added = added
        let now = fixedTime ?? .now
        switch mode {
        case let .edit(entry):
            _draft = State(initialValue: EntryDraft(entry, now: now))
        case let .add(day):
            var draft = Self.newDraft(on: day, now: now, context: context)
            if let task {
                draft.workspace = task.project?.workspace
            }
            _draft = State(initialValue: draft)
        }
    }

    private var entry: TimeEntry? {
        if case let .edit(entry) = mode {
            entry
        } else {
            nil
        }
    }

    private var isNoteOnly: Bool {
        entry.map(EntryEditor.isNoteOnly) ?? false
    }

    var body: some View {
        if let picker {
            IssuePickerView(picker: picker, close: closePicker, take: take, isForSession: false)
                .issuePickerKeys(picker, close: closePicker, take: take)
                .padding(22)
                .frame(width: 440, height: 420)
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            if isNoteOnly {
                Label(
                    "This entry's block is still running. Only its note can change until the block ends.",
                    systemImage: "lock",
                )
                .foregroundStyle(Color.muted)
            }
            Group {
                if let task {
                    // The task as it reads, with where it lies under it, as Proposed puts a title under its key.
                    LabeledContent("Task") {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(verbatim: task.issue.words(in: task.project).line())
                                .lineLimit(2)
                            Text(verbatim: place(of: task))
                                .font(.system(size: 12))
                                .foregroundStyle(Color.muted)
                                .lineLimit(1)
                        }
                        .multilineTextAlignment(.trailing)
                    }
                }
                // A new start or end shows the length they give.
                DatePicker("Start", selection: Binding(get: { draft.start }, set: {
                    draft.start = $0
                    typedLength = nil
                }), displayedComponents: [.date, .hourAndMinute])
                if entry?.end == nil, entry != nil {
                    LabeledContent("End", value: String(localized: "Running"))
                } else {
                    DatePicker("End", selection: Binding(get: { draft.end }, set: {
                        draft.end = $0
                        typedLength = nil
                    }), displayedComponents: [.date, .hourAndMinute])
                    if task != nil {
                        TextField("Length", text: length, prompt: Text("h:mm"))
                    }
                }
            }
            .disabled(isNoteOnly)
            if task == nil {
                otherRows
                    .disabled(isNoteOnly)
            }
            // A prompt, so the one field a running entry keeps reads as editable when empty.
            TextField("Note", text: $draft.note, prompt: Text("Add a note"))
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
                Button(entry == nil ? "Add" : "Save") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 440)
        .navigationTitle(title)
    }

    /// The workspace, the kind and the issue, which a task's interval has fixed.
    @ViewBuilder
    private var otherRows: some View {
        Picker("Workspace", selection: $draft.workspace) {
            ForEach(workspaceChoices) { workspace in
                let name = workspace.name.shownName
                (workspace.isArchived ? Text("\(name) (archived)") : Text(verbatim: name))
                    .tag(Optional(workspace))
            }
        }
        Picker("Kind", selection: $draft.kind) {
            ForEach(EntryEditor.kindChoices(keeping: entry?.kind), id: \.self) { kind in
                Text(kind.name).tag(kind)
            }
        }
        if Issue.isShown(draft.issue, for: project) {
            // Read with the entry's own project, so an own task keeps its words while a move is unsaved.
            let words = draft.issue?.words(in: entry?.project)
            LabeledContent("Issue") {
                Button(action: openPicker) {
                    if let words {
                        Text(verbatim: words.line(separator: "  "))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    } else {
                        Text("None")
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Issue")
                .accessibilityValue(words.map { Text(verbatim: $0.name) } ?? Text("None"))
            }
        }
    }

    /// The project the entry names once saved, see ``DontBurnCore/EntryDraft/project(savedOver:)``.
    private var project: Project? {
        draft.project(savedOver: entry)
    }

    /// Opens the issue picker, with the project's tracker, made afresh
    /// because the owner asked, and the issues its entries named lately. For
    /// a project whose time is not tracked, it offers only to take the issue off.
    private func openPicker() {
        let project = project
        let offers = Issue.isOffered(for: project)
        let tracker = offers ? project?.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project?.trackerScope, in: context)
        } : nil
        picker = IssuePicker(
            title: project?.name.shownName ?? draft.workspace?.name.shownName ?? "", current: draft.issue,
            earlier: project?.recentIssues() ?? [], tracker: tracker, clock: ContinuousClock(),
            offersIssues: offers,
        )
    }

    private func closePicker() {
        picker = nil
    }

    /// Does what `row` of the picker offers: opens the current issue's
    /// address, takes it off, or takes the chosen or typed issue. Saving the
    /// form stores it.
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
        case .heading, .loading, .failed, .noMatch, .noIssues, .newTask, .step:
            break
        }
    }

    /// The active workspaces, and the entry's own when it is archived.
    private var workspaceChoices: [Workspace] {
        // An empty list only leaves the picker empty, and saving then says to choose a workspace.
        let active = (try? WorkspaceRoster(context: context).activeWorkspaces()) ?? []
        return EntryEditor.workspaceChoices(active: active, keeping: entry?.workspace)
    }

    private func save() {
        let editor = EntryEditor(context: context)
        let now = fixedTime ?? .now
        do {
            if let entry {
                try editor.update(entry, to: draft, at: now)
                onChange()
            } else {
                let new = try task.map { try editor.add(draft, on: $0, at: now) } ?? editor.add(draft, at: now)
                onChange()
                added(new)
            }
            dismiss()
        } catch let error as EntryChangeError {
            refusal = error.sentence
        } catch is IssueLinkError {
            refusal = String(localized: "This issue doesn't fit the entry's project.")
        } catch ProjectAssignmentError.notTimeTracked {
            refusal = String(localized: "This project's time is not tracked, so an entry can't name it.")
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not save an entry: \(error.localizedDescription)")
            refusal = String(localized: "The entry could not be saved.")
        }
    }

    /// A work entry in the first active workspace: the latest free half hour
    /// up to now on today, or the latest free hour up to 10:00 on an earlier
    /// day. When none is free, the half hour up to now or 9:00 to 10:00, which
    /// saving then refuses with its reason.
    private static func newDraft(on day: Date, now: Date, context: ModelContext) -> EntryDraft {
        let calendar = Calendar.current
        // No workspace only leaves the picker empty, and saving then says to choose one.
        let workspace = (try? WorkspaceRoster(context: context).activeWorkspaces())?.first
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let minutes = isToday ? 30 : 60
        let end = isToday ? now : calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day) ?? day
        // A failed read only falls back to the plain default, which saving checks.
        let free = try? EntryEditor(context: context)
            .latestFreeStretch(minutes: minutes, endingBy: end, at: now, calendar: calendar)
        let interval = free ?? DateInterval(start: end.addingTimeInterval(-TimeInterval(minutes) * 60), end: end)
        return EntryDraft(start: interval.start, end: interval.end, workspace: workspace)
    }
}

/// What the sheet shows for an own task's interval, and its title.
private extension EntryForm {
    /// The length of a task's interval, typed as `h:mm`, which moves the end
    /// as each keystroke gives a time, see ``DontBurnCore/TimeReview/change(typed:over:)``,
    /// so a click on Save keeps it. Text that gives no time leaves the end.
    var length: Binding<String> {
        let shown = typedLength ?? MenuBarLabel.hoursAndMinutes(draft.length)
        return Binding(get: { shown }, set: { text in
            // The field writes its text back as the focus comes and goes, which changes nothing.
            guard text != shown else { return }
            typedLength = text
            if let length = TimeReview.change(typed: text, over: draft.length) {
                draft.length = length
            }
        })
    }

    /// "Add entry" or "Edit entry", or for a task's interval "Add interval" or "Edit interval".
    var title: LocalizedStringKey {
        switch (task == nil, entry == nil) {
        case (true, true): "Add entry"
        case (true, false): "Edit entry"
        case (false, true): "Add interval"
        case (false, false): "Edit interval"
        }
    }

    /// "Globex · Data platform": where the task's interval lies.
    func place(of task: OwnTask) -> String {
        let workspace = task.project?.workspace?.name.shownName ?? ""
        let project = task.project?.name.shownName ?? ""
        return String(localized: "\(workspace) · \(project)")
    }
}

extension EntryChangeError {
    /// The sentence that tells the user why the change was refused.
    var sentence: String {
        switch self {
        case .noWorkspace:
            return String(localized: "Choose a workspace.")
        case .endNotAfterStart:
            return String(localized: "The end must be after the start.")
        case .inFuture:
            return String(localized: "An entry can't reach into the future.")
        case let .overlaps(start, end):
            // With seconds, since the timer's entries end on any second.
            let range = (start ..< max(start, end)).formatted(.interval.hour().minute().second())
            return String(localized: "It would overlap another entry, \(range).")
        case .runningBlock:
            return String(
                localized: "This entry's block is still running. Only its note can change until the block ends.",
            )
        case .splitNotInside:
            return String(localized: "Choose a time that leaves at least a minute on each side.")
        case .meetingWithoutNote:
            return String(localized: "A meeting needs a note.")
        case .taskStaysInProject:
            return String(localized: "This entry's task belongs to its project. Take the task off to move the entry.")
        }
    }
}

#Preview {
    if let container = ModelContainer.sample {
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        EntryForm(mode: .add(day: now), context: container.mainContext, fixedTime: now, onChange: {})
    }
}

/// `9:00–10:30` in the user's own format, times of day only. A part
/// clipped at midnight reads `23:30–00:00`.
func timeRange(_ start: Date, _ end: Date) -> String {
    "\(timeOfDay(start))–\(timeOfDay(end))"
}

/// `9:00` in the user's own format.
func timeOfDay(_ date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

extension TimeEntryKind {
    /// The kind's name in the interface.
    var name: LocalizedStringKey {
        switch self {
        case .work: "Work"
        case .break: "Break"
        case .meeting: "Meeting"
        }
    }
}
