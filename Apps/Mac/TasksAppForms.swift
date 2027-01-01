import DontBurnCore
import SwiftData
import SwiftUI

/// The form that connects the Tasks app on this Mac: what the connection
/// does, whether time goes there by itself, off at first, and Connect.
/// There is no address and no sign-in to give.
///
/// The app's program starts only once Connect is pressed. Leaving the form
/// while it answers stops it, and nothing is connected.
struct NewTasksAppForm: View {
    let connections: TrackerConnections
    let connected: (TrackerAccount) -> Void

    @Environment(\.modelContext) private var context
    @State private var state = CheckState.idle
    /// Whether time goes there by itself once it is connected.
    @State private var writesTime = false
    /// Counts the presses of Connect.
    @State private var request = 0

    var body: some View {
        TasksAppFormLayout {
            Text("""
            Connected, a project can take its tasks from the Tasks app on this Mac, \
            for blocks, entries, plans and sessions. Your time on them goes there from Time review.
            """)
        } time: {
            WritesTimeSwitch(isOn: $writesTime, since: nil)
        } actions: {
            Button("Connect") { request += 1 }
                .keyboardShortcut(.defaultAction)
                .disabled(state == .checking)
            CheckResult(state: state)
        }
        .task(id: request) {
            guard request > 0 else { return }
            state = .checking
            do {
                let account = try await connections.connectTasksApp(in: context)
                connections.writesTime.turn(on: writesTime, at: DontBurnApp.fixedTime ?? .now)
                connected(account)
            } catch is CancellationError {
                // Leaving the form stopped it, so nothing was connected.
            } catch {
                state = .failed(error.trackerMessage(for: .tasksApp))
            }
        }
    }
}

/// The connected Tasks app: that it is on this Mac, whether time goes there
/// by itself, and Test. When its tasks are not the ones this app was
/// connected to, Connect again.
struct TasksAppAccountForm: View {
    let account: TrackerAccount
    let connections: TrackerConnections
    /// Shows the account that took this one's place.
    let connected: (TrackerAccount) -> Void

    @Environment(\.modelContext) private var context
    @State private var check = CheckState.idle
    /// Whether the last Test found other tasks than those the account is for.
    @State private var hasOtherTasks = false
    @State private var request: Request?

    /// What was pressed last. Each press is another request, so a press stops the one before.
    private struct Request: Equatable {
        let connects: Bool
        let id = UUID()
    }

    var body: some View {
        TasksAppFormLayout {
            Text("On this Mac. It has no address and no sign-in.")
        } time: {
            let writesTime = connections.writesTime
            WritesTimeSwitch(
                isOn: Binding(get: { writesTime.since != nil }, set: { isOn in
                    writesTime.turn(on: isOn, at: DontBurnApp.fixedTime ?? .now)
                }),
                since: writesTime.since,
            )
        } actions: {
            HStack {
                Button("Test") { request = Request(connects: false) }
                if hasOtherTasks {
                    Button("Connect again") { request = Request(connects: true) }
                }
            }
            .disabled(check == .checking)
            CheckResult(state: check)
            if hasOtherTasks {
                Text("""
                Connecting again gives your projects the tasks that are here now. \
                Issues you linked before keep their number and title.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: request) {
            guard let request else { return }
            check = .checking
            do {
                if request.connects {
                    try await connected(connections.connectTasksApp(in: context))
                } else {
                    try await connections.tracker(for: account, in: context).checkSignIn()
                }
                hasOtherTasks = false
                check = .passed
            } catch is CancellationError {
                // Leaving the form stopped it, so its result means nothing.
            } catch {
                hasOtherTasks = error as? TasksAppError == .otherTasks
                check = .failed(error.trackerMessage(for: .tasksApp))
            }
        }
    }
}

/// The switch "Write time by itself" and what it does, from `since` on, the
/// day he switched it on, or from today on while it is off.
private struct WritesTimeSwitch: View {
    @Binding var isOn: Bool
    let since: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Toggle("Write time by itself", isOn: $isOn)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                // VoiceOver reads the switch's own label.
                Text("Write time by itself")
                    .accessibilityHidden(true)
            }
            Group {
                if let since {
                    Text("""
                    Your time from \(since.formatted(.dateTime.day().month(.wide))) on goes there a few seconds after \
                    you worked, and so does each change of it.
                    """)
                } else {
                    Text("""
                    From today on, your time goes there a few seconds after you worked, and so does each change of it.
                    """)
                }
                Text("""
                Earlier days wait in Time review. Don't run the clock of the Tasks app beside this one, \
                or the time is there twice.
                """)
                Text("""
                A project with another tracker, or none, can write its time there too: switch that on in its form.
                """)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What both forms of the Tasks app share: its name as the label, what is
/// said about it, how time gets there, and the actions under that.
private struct TasksAppFormLayout<Note: View, Time: View, Actions: View>: View {
    @ViewBuilder let note: Note
    @ViewBuilder let time: Time
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    accountLabel("Tasks app")
                    note
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        // Measured at its full width, so the row is no taller than its lines.
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                GridRow {
                    accountLabel("Time")
                    time
                }
                GridRow {
                    // An empty cell. Unsized, it would keep the text
                    // narrower than on the other tabs.
                    Color.clear
                        .frame(width: 0, height: 0)
                    VStack(alignment: .leading, spacing: 8) {
                        actions
                    }
                }
            }
            .controlSize(.large)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
    }
}

#if DEBUG
#Preview("Connect the Tasks app") {
    if let container = ModelContainer.sample {
        NewTasksAppForm(connections: .sample) { _ in }
            .modelContainer(container)
            .frame(width: 539, height: 470)
    }
}

#Preview("Tasks app") {
    let container = ModelContainer.sample
    let roster = container.map { TrackerConnections.sample.roster($0.mainContext) }
    // A preview without a store simply shows nothing.
    if let container, let account = try? roster?.connectTasksApp(at: SampleData.tasksAppAddress, scopes: []) {
        TasksAppAccountForm(account: account, connections: .sample) { _ in }
            .modelContainer(container)
            .frame(width: 539, height: 470)
    }
}
#endif
