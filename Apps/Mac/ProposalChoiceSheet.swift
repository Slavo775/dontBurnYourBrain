import DontBurnCore
import os
import SwiftData
import SwiftUI

/// Where Accept puts the time of a row under a summary, in the order
/// ``DontBurnCore/ProposedTime/Proposal/choices`` gives: the suggested own
/// task, a new task with its title and reference to change, another task and
/// an issue, each of those two from the issue picker, shown in place of the
/// choices. When an issue is the only choice, the picker shows at once, see
/// ``DontBurnCore/ProposedTime/AcceptStep/pickIssue``, and going back from
/// it cancels. Cancel, or Escape, stores nothing, and the row stays.
///
/// Drawn as the panel's questions, such as "Away for": a title with the
/// time, the row's name under it, then one outlined row per choice, each
/// saying what it does at its end. The new task is an outlined card of its
/// own, with its two fields and Add. As wide as the issue picker, which takes
/// its place.
struct ProposalChoiceSheet: View {
    let proposal: ProposedTime.Proposal
    let context: ModelContext
    /// Called once the time is stored, so the row closes.
    let accepted: () -> Void
    let cancel: () -> Void

    @Environment(\.trackers) private var trackers
    @State private var title: String
    @State private var reference: String
    @State private var refusal: String?
    /// Names the new task, so the tracker makes it once however often Add is pressed.
    @State private var newTaskID = UUID()
    /// The tracker's creation of the new task, while it runs. Cancelled by
    /// anything else he does here, so a task that comes after that takes no time.
    @State private var adding: Task<Void, Never>?
    /// The open picker, of the project's own tasks or of its issues, or `nil`.
    @State private var picking: IssuePicker?
    /// Whether ``picking`` lists the project's own tasks.
    @State private var isPickingTasks = false

    init(
        proposal: ProposedTime.Proposal, context: ModelContext, accepted: @escaping () -> Void,
        cancel: @escaping () -> Void,
    ) {
        self.proposal = proposal
        self.context = context
        self.accepted = accepted
        self.cancel = cancel
        let new = proposal.choices.lazy.compactMap { choice -> (String, String)? in
            if case let .newTask(title, reference) = choice {
                (title, reference)
            } else {
                nil
            }
        }.first
        _title = State(initialValue: new?.0 ?? "")
        _reference = State(initialValue: new?.1 ?? "")
    }

    var body: some View {
        if let picking {
            IssuePickerView(
                picker: picking, close: closePicker, take: take, isForSession: false, project: proposal.project,
                isForTasks: isPickingTasks,
            )
            .issuePickerKeys(picking, close: closePicker, take: take)
            .padding(22)
            .frame(width: 440, height: 420)
        } else if proposal.acceptStep == .pickIssue, refusal == nil {
            // The picker's place until it opens, as the trackers come from the
            // environment. After a failed store the choice shows, with why.
            Color.clear
                .frame(width: 440, height: 420)
                .onAppear(perform: openIssuePicker)
        } else {
            choices
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            PanelTitle("Accept \(MenuBarLabel.hoursAndMinutes(proposal.total))") {
                Text("\(proposal.project.name.shownName) · \(proposal.shownName)")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.muted)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } trailing: {
                EmptyView()
            }
            .padding(.bottom, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(
                "Accept \(spokenTime(proposal.total)) of \(proposal.project.name.shownName), \(proposal.shownName)",
            ))
            .accessibilityAddTraits(.isHeader)
            ForEach(proposal.choices, id: \.self) { choice in
                switch choice {
                case let .suggested(task):
                    QuestionRow(title: "Add to \(task.title)", effect: "suggested task") {
                        accept { try proposal.accept(onto: task.issue.key, in: context) }
                    }
                    .accessibilityLabel(Text("Add the time to \(task.title), the suggested task"))
                case .newTask:
                    newTask
                case .otherTask:
                    QuestionRow(title: "Other task…", effect: "one of the project's tasks", action: openTaskPicker)
                        .accessibilityLabel(Text("Add the time to another of the project's tasks"))
                case .issue:
                    QuestionRow(title: "Log to issue…", effect: "goes to Time review", action: openIssuePicker)
                        .accessibilityLabel(Text("Log the time to an issue, through Time review"))
                }
            }
            if let refusal {
                Text(refusal)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.bad)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    adding?.cancel()
                    cancel()
                }
                .buttonStyle(PanelButtonStyle())
                .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 8)
        }
        .padding(22)
        .frame(width: 440)
        // Closed, or left for the picker.
        .onDisappear { adding?.cancel() }
    }

    /// The new task: its title and reference, each in a sunken field as the
    /// picker's, and Add, in an outlined card as tall as its content.
    private var newTask: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("New task")
                .fontWeight(.semibold)
                .accessibilityAddTraits(.isHeader)
            field("Title", text: $title, prompt: "What is to be done")
            HStack(spacing: 8) {
                field("Reference", text: $reference, prompt: "A number or an https address")
                Button("Add", action: addNewTask)
                    .buttonStyle(PanelButtonStyle(isOnSurface: true))
                    .disabled(adding != nil)
                    .accessibilityLabel(Text("Add the time to a new task"))
            }
        }
        .padding(14)
        .startRowSurface(isGhost: true)
    }

    /// A field drawn as the issue picker's: plain, on the sunken colour.
    private func field(_ label: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey) -> some View {
        TextField(label, text: text, prompt: Text(prompt))
            .textFieldStyle(.plain)
            // A plain field with a prompt reads only the prompt, so VoiceOver gets a name by hand.
            .accessibilityLabel(Text(label))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Color.sunken, in: .rect(cornerRadius: 8))
    }

    /// Accepts onto a new own task, or, in a project without own tasks, onto
    /// a task its tracker creates first. When that fails, what he typed stays.
    private func addNewTask() {
        guard !proposal.project.usesOwnTasks, let account = proposal.project.trackerAccount else {
            accept { try proposal.acceptIntoNewTask(title: title, reference: reference, in: context) }
            return
        }
        let draft = IssueDraft(id: newTaskID, title: title, reference: reference)
        guard !draft.title.isEmpty else {
            refusal = String(localized: "A task needs a title.")
            return
        }
        refusal = nil
        adding = Task {
            defer { adding = nil }
            do {
                guard let tracker = try trackers?.tracker(
                    for: account, scope: proposal.project.trackerScope, in: context,
                ) else { return }
                let issue = try await tracker.createIssue(draft)
                guard !Task.isCancelled else { return }
                accept { try proposal.accept(onto: issue.key, in: context) }
            } catch {
                refusal = Task.isCancelled ? nil : error.newTaskMessage(for: account.kind)
            }
        }
    }

    /// Stores the time as `store` does, then closes the row, or says why not.
    private func accept(_ store: () throws -> Void) {
        adding?.cancel()
        do {
            try store()
            accepted()
        } catch OwnTaskError.emptyTitle {
            refusal = String(localized: "A task needs a title.")
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "review")
                .error("Could not accept a proposal: \(error.localizedDescription)")
            refusal = String(localized: "The time could not be accepted.")
        }
    }

    /// Opens the picker over the project's own tasks.
    private func openTaskPicker() {
        guard let tasks = proposal.project.ownTaskTracker else { return }
        let tracker = IssuePicker.Tracker(
            name: String(localized: "Own tasks"), kind: .ownTasks, adapter: .success(tasks),
        )
        picking = IssuePicker(
            title: proposal.project.name.shownName, current: nil, earlier: [], tracker: tracker,
            clock: ContinuousClock(),
        )
        isPickingTasks = true
    }

    /// Opens the picker over the project's tracker, with the tracker's issues
    /// its entries named lately. Never an own task, whose time would stay in
    /// the app, though this choice says it goes to Time review.
    private func openIssuePicker() {
        let project = proposal.project
        let tracker = project.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project.trackerScope, in: context)
        }
        picking = IssuePicker(
            title: project.name.shownName, current: nil, earlier: project.recentIssues(includingOwnTasks: false),
            tracker: tracker, clock: ContinuousClock(),
        )
        isPickingTasks = false
    }

    /// Goes back from the picker: to the choices, or, when the picker was
    /// the only choice, out of Accept.
    private func closePicker() {
        if proposal.acceptStep == .pickIssue {
            cancel()
        } else {
            picking = nil
        }
    }

    /// Accepts onto the issue or task `row` names. The picker of own tasks
    /// lists only tasks, and offers no typed key, see
    /// ``DontBurnCore/TrackerKind/hasTypedKeys``.
    private func take(_ row: IssuePicker.Row) {
        switch row {
        case let .use(issue), let .issue(issue):
            picking = nil
            accept { try proposal.accept(onto: issue.key, in: context) }
        case .open, .takeOff, .heading, .loading, .failed, .noMatch, .noIssues, .newTask, .step:
            break
        }
    }
}

#Preview {
    if let container = ModelContainer.sample, let proposal = ProposedTime.Proposal.sample(in: container.mainContext) {
        ProposalChoiceSheet(proposal: proposal, context: container.mainContext, accepted: {}, cancel: {})
            .environment(\.trackers, .sample)
    }
}
