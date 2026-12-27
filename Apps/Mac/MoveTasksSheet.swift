import DontBurnCore
import SwiftData
import SwiftUI

/// Shows ``MoveTasksSheet`` over a project's form while `isMoving`.
struct MovesTasks: ViewModifier {
    let project: Project
    let connections: TrackerConnections?
    @Binding var isMoving: Bool

    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isMoving) {
            if let connections, let account = project.trackerAccount {
                MoveTasksSheet(move: connections.move(ownTasksOf: project, into: account, in: context)) {
                    isMoving = false
                }
            }
        }
    }
}

extension TrackerConnections {
    /// A move of `project`'s own tasks into `account`, over `context`.
    func move(ownTasksOf project: Project, into account: TrackerAccount, in context: ModelContext) -> OwnTaskMove {
        OwnTaskMove(
            of: project, into: account, sender: worklogSender(in: context), calendar: .current,
            writesSince: writesTime.since,
        ) { [self] in try tracker(for: account, in: context) }
    }
}

/// The sheet that moves a project's own tasks into the Tasks app: first what
/// it would do, as counted there and here, with the project they go into, then
/// how far it is, and in the end what it did. Nothing is written before
/// Move. It follows Time review's Send sheet, and the rules are
/// ``DontBurnCore/OwnTaskMove``'s.
struct MoveTasksSheet: View {
    @State var move: OwnTaskMove
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            switch move.stage {
            case .counting:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Counting…")
                        .foregroundStyle(Color.muted)
                }
                buttons { cancel }
            case let .ready(plan):
                PlanOfMove(move: move, plan: plan)
                buttons {
                    cancel
                    Button("Move") {
                        // Not the view's task: it goes on until it is done or stopped.
                        Task { await move.move { DontBurnApp.fixedTime ?? .now } }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            case let .moving(part):
                ProgressView(value: part) {
                    Text("Moving…")
                }
                buttons {
                    Button("Stop", action: move.stop)
                        .keyboardShortcut(.cancelAction)
                }
            case let .moved(rest):
                Text(result(rest))
                    .fixedSize(horizontal: false, vertical: true)
                buttons {
                    Button("Done", action: close)
                        .keyboardShortcut(.defaultAction)
                }
            case let .failed(error):
                Text(verbatim: error.moveMessage)
                    .foregroundStyle(Color.bad)
                    .fixedSize(horizontal: false, vertical: true)
                Text("What was moved stays moved. Move again goes on from there, and nothing is there twice.")
                    .foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
                buttons {
                    Button("Close", role: .cancel, action: close)
                        .keyboardShortcut(.cancelAction)
                    Button("Try again") {
                        Task { await move.count(at: DontBurnApp.fixedTime ?? .now) }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 460, alignment: .leading)
        // Again for another project there, which may hold some of the tasks.
        .task(id: move.scope) {
            await move.count(at: DontBurnApp.fixedTime ?? .now)
        }
    }

    private var title: LocalizedStringKey {
        if case .moved = move.stage {
            return "The tasks of \(move.project.name.shownName) are in the Tasks app"
        }
        return "Move the tasks of \(move.project.name.shownName) to the Tasks app?"
    }

    private var cancel: some View {
        Button("Cancel", role: .cancel, action: close)
            .keyboardShortcut(.cancelAction)
    }

    private func buttons(@ViewBuilder _ content: () -> some View) -> some View {
        HStack {
            Spacer()
            content()
        }
        .padding(.top, 4)
    }

    /// What is left to know once it ended.
    private func result(_ rest: OwnTaskMove.Rest) -> LocalizedStringKey {
        if let first = rest.waiting.first {
            return """
            “\(first)” waits, since a block on it runs. Own tasks stay on for this project until it moved too: \
            end the block, then move again.
            """
        }
        if rest.failures > 0 {
            return "Some of their time could not be written. It waits in Time review, which says why."
        }
        return "Their time is there too. This project works with the Tasks app from now on."
    }
}

/// What the move would do, before anything is written: into which project,
/// how many tasks and how much time, then the days that have time there and what waits.
private struct PlanOfMove: View {
    @Bindable var move: OwnTaskMove
    let plan: OwnTaskMove.Plan

    var body: some View {
        Text("""
        They go there open and done, with their notes and their hours. What your entries say, also a meeting's \
        title, goes with the hours. Your time stays here as it is, and no task is deleted here. Nothing is written \
        until you press Move.
        """)
        .foregroundStyle(Color.muted)
        .fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 0) {
            line("Project there") {
                Picker("Project there", selection: $move.scope) {
                    if move.canMakeScope {
                        Text("New: \(move.project.name.shownName)").tag(String?.none)
                    }
                    ForEach(move.scopes, id: \.id) { scope in
                        Text(verbatim: scope.name).tag(Optional(scope.id))
                    }
                }
                .labelsHidden()
                .buttonSizing(.fitted)
            }
            if move.scope == nil {
                line("Private in Tasks", note: "Agents in other projects don't see its tasks.") {
                    Toggle("Private in Tasks", isOn: $move.isPrivate)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
            line("Tasks") {
                Text(tasks)
            }
            .accessibilityElement(children: .combine)
            line("Your time") {
                Text(verbatim: MenuBarLabel.hoursAndMinutes(plan.time.tracked))
                    .accessibilityLabel(Text(verbatim: spokenTime(plan.time.tracked)))
            }
            .accessibilityElement(children: .combine)
            if plan.time.fromAI > 0 {
                line("Agents' time") {
                    Text(verbatim: MenuBarLabel.hoursAndMinutes(plan.time.fromAI))
                        .accessibilityLabel(Text(verbatim: spokenTime(plan.time.fromAI)))
                }
                .accessibilityElement(children: .combine)
            }
            line("Days", isLast: true) {
                Text(verbatim: "\(plan.days)")
            }
            .accessibilityElement(children: .combine)
        }
        .monospacedDigit()
        .background(Color.sunken, in: .rect(cornerRadius: 8))
        if !plan.there.isEmpty {
            DaysThere(there: plan.there)
        }
        if let first = plan.elsewhere.first {
            Text("""
            “\(first.title)” has time on the same days in “\(name(of: first.scope))” there, as from a file. Choose \
            that project, or it is there twice.
            """)
            .foregroundStyle(Color.warn)
            .fixedSize(horizontal: false, vertical: true)
        }
        if let first = plan.staying.first {
            Text(staying(first))
                .foregroundStyle(Color.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let first = plan.waiting.first {
            Text("“\(first)” waits, since a block on it runs. Move again once the block ended.")
                .foregroundStyle(Color.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
        if plan.new == 0, plan.time.total == 0, plan.waiting.isEmpty {
            Text("""
            All of it is there already, so no hours go. Move links your time here to these tasks and switches own \
            tasks off.
            """)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// That `first`, and the others like it, are in another project than the chosen one.
    private func staying(_ first: OwnTaskMove.TaskElsewhere) -> LocalizedStringKey {
        let name = name(of: first.scope)
        if plan.staying.count == 1 {
            return """
            “\(first.title)” is in “\(name)” there already. It stays in that project, and its hours go there too, \
            unless you move it in the Tasks app.
            """
        }
        return """
        \(plan.staying.count) of them are in other projects there already, such as “\(first.title)” in “\(name)”. They \
        stay there, and their hours go there too, unless you move them in the Tasks app.
        """
    }

    /// The name of the project `scope` there.
    private func name(of scope: String) -> String {
        move.scopes.first { $0.id == scope }?.name ?? scope
    }

    private var tasks: LocalizedStringKey {
        if plan.known == 0 {
            "\(plan.new) new"
        } else if plan.new == 0 {
            "\(plan.known) there already"
        } else {
            "\(plan.new) new, \(plan.known) there already"
        }
    }

    /// A line of the box: its name, muted, with an optional note under it, and its value at the end.
    private func line(
        _ name: LocalizedStringKey, note: LocalizedStringKey? = nil, isLast: Bool = false,
        @ViewBuilder _ value: () -> some View,
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if let note {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
            }
            Spacer(minLength: 0)
            value()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
        .padding(.vertical, note == nil ? 0 : 6)
        .overlay(alignment: .bottom) {
            if !isLast {
                Color.line.frame(height: 1)
            }
        }
    }
}

/// The days on which the Tasks app holds time on a task already, by task, so
/// only what goes beyond it goes there. It scrolls from about six lines on.
private struct DaysThere: View {
    let there: [OwnTaskMove.DaysThere]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("These days have time there already, so only what is missing goes:")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(there) { task in
                        Text(verbatim: "\(task.title): \(task.days.map(name).formatted(.list(type: .and)))")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func name(_ day: Date) -> String {
        day.formatted(.dateTime.day().month(.abbreviated))
    }
}

private extension Error {
    /// What he reads when a move could not count or stopped.
    var moveMessage: String {
        switch self as any Error {
        case is CancellationError: String(localized: "Stopped.")
        case WorklogSenderError.busy: String(localized: "Time is being written now. Try again in a moment.")
        case let failure as WorklogFailure: failure.message
        default: trackerMessage(for: .tasksApp)
        }
    }
}

/// A move of the sample's Data platform into the sample Tasks app, or `nil` without the sample.
@MainActor
private func previewMove() throws -> OwnTaskMove? {
    guard let context = ModelContainer.sample?.mainContext,
          let project = try context.fetch(FetchDescriptor<Project>()).first(where: { $0.name == "Data platform" })
    else { return nil }
    let connections = TrackerConnections.sample
    let account = try connections.roster(context).connectTasksApp(at: SampleData.tasksAppAddress, scopes: [])
    return connections.move(ownTasksOf: project, into: account, in: context)
}

#Preview("Before") {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    if let move = try? previewMove() {
        MoveTasksSheet(move: move) {}
    }
}
