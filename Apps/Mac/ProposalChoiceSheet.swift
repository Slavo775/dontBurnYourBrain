import DontBurnCore
import os
import SwiftData
import SwiftUI

/// Where Accept puts the time of a row under a summary, in the order
/// ``DontBurnCore/ProposedTime/Proposal/choices`` gives: the suggested own
/// task, a new task with its title and reference to change, another task and
/// an issue, each of those two from the issue picker, shown in place of the
/// choices. Cancel, or Escape, stores nothing, and the row stays.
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
    /// The open picker, and whether it lists the project's own tasks, or `nil`.
    @State private var picking: (picker: IssuePicker, isTasks: Bool)?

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
                picker: picking.picker, close: { self.picking = nil }, take: take, isForSession: false,
            )
            .issuePickerKeys(picking.picker, close: { self.picking = nil }, take: take)
            .padding(22)
            .frame(width: 440, height: 420)
        } else {
            choices
        }
    }

    private var choices: some View {
        Form {
            ForEach(proposal.choices, id: \.self) { choice in
                switch choice {
                case let .suggested(task):
                    Button("Add to \(task.title)") {
                        accept { try proposal.accept(onto: task.issue.key, in: context) }
                    }
                case .newTask:
                    Section("New task") {
                        TextField("Title", text: $title, prompt: Text("What is to be done"))
                        TextField("Reference", text: $reference, prompt: Text("A number or an https address"))
                        Button("Add as a new task") {
                            accept { try proposal.acceptIntoNewTask(title: title, reference: reference, in: context) }
                        }
                    }
                case .otherTask:
                    Button("Other task…", action: openTaskPicker)
                case .issue:
                    Button("Log to issue…", action: openIssuePicker)
                }
            }
            if let refusal {
                Text(refusal)
                    .foregroundStyle(Color.bad)
            }
        }
        .formStyle(.grouped)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 440)
    }

    /// Stores the time as `store` does, then closes the row, or says why not.
    private func accept(_ store: () throws -> Void) {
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
        picking = (IssuePicker(
            title: proposal.project.name.shownName, current: nil, earlier: [], tracker: tracker,
            clock: ContinuousClock(),
        ), true)
    }

    /// Opens the picker over the project's tracker, with the issues its entries named lately.
    private func openIssuePicker() {
        let project = proposal.project
        let tracker = project.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project.trackerScope, in: context)
        }
        picking = (IssuePicker(
            title: project.name.shownName, current: nil, earlier: project.recentIssues(), tracker: tracker,
            clock: ContinuousClock(),
        ), false)
    }

    /// Accepts onto the issue or task `row` names. A key typed into the
    /// tasks' picker that no task's reference holds takes nothing.
    private func take(_ row: IssuePicker.Row) {
        switch row {
        case let .use(issue), let .issue(issue):
            guard let isTasks = picking?.isTasks,
                  let key = isTasks ? proposal.project.ownTask(picked: issue)?.issue.key : issue.key
            else { return }
            picking = nil
            accept { try proposal.accept(onto: key, in: context) }
        case .open, .takeOff, .heading, .loading, .failed, .noMatch, .noIssues:
            break
        }
    }
}
