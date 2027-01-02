import DontBurnCore
import SwiftData
import SwiftUI

/// A project's tracker: none, a tracker account or own tasks, and below an
/// account where in that tracker its issues come from, in the project's form.
/// Changed from own tasks to a tracker that takes them, it offers to move
/// them there, see ``MoveTasksSheet``.
struct ProjectTrackerPicker: View {
    @Bindable var project: Project
    /// Every tracker account, to choose from.
    let accounts: [TrackerAccount]
    /// The trackers, or `nil` when they cannot be used, which leaves out
    /// where the chosen account's issues come from.
    let connections: TrackerConnections?
    /// Whether own tasks are among the choices, see
    /// ``DontBurnCore/SchemaV16/Project/isOfferedOwnTasks(hasProjectsThere:)``.
    let offersOwnTasks: Bool
    /// Whether the sheet that moves its own tasks shows.
    @Binding var isMovingTasks: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Tracker", selection: choice) {
                Text("None").tag(TrackerChoice.none)
                ForEach(accounts) { account in
                    Text(verbatim: account.displayName.shownName).tag(TrackerChoice.account(account.id))
                }
                if offersOwnTasks {
                    Text("Own tasks").tag(TrackerChoice.ownTasks)
                }
            }
            .labelsHidden()
            .buttonSizing(.fitted)
            if let chosen = project.trackerAccount, let connections {
                TrackerScopePicker(project: project, account: chosen, connections: connections)
                    .id(chosen.id)
            }
        }
    }

    private var choice: Binding<TrackerChoice> {
        Binding {
            project.trackerChoice
        } set: { choice in
            let hadOwnTasks = project.trackerChoice == .ownTasks
            project.choose(choice, among: accounts, at: DontBurnApp.fixedTime ?? .now)
            isMovingTasks = hadOwnTasks && project.canMoveOwnTasks && connections != nil
        }
    }
}

extension Project {
    /// Whether its own tasks can move into its tracker: it has some, they are
    /// on, and the tracker takes tasks with their past.
    var canMoveOwnTasks: Bool {
        usesOwnTasks && ownTasks?.isEmpty == false
            && trackerAccount?.kind.capabilities.contains(.takeTasks) == true
    }
}

/// Whether a project with a tracker account has own tasks beside it, in the
/// project's form, as its Track time switch shows, and, for a tracker that
/// takes them, the button that moves them there.
struct OwnTasksSwitch: View {
    @Bindable var project: Project
    /// Whether the sheet that moves them shows.
    @Binding var isMovingTasks: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Own tasks", isOn: $project.usesOwnTasks)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            Text("For work without a ticket. Its tasks stay when this is off.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if project.canMoveOwnTasks, let kind = project.trackerAccount?.kind {
                Button("Move them to the \(kind.name)…") { isMovingTasks = true }
            }
        }
    }
}

/// Where in the project's tracker its issues come from: anywhere, or one of
/// the scopes the tracker lists, loaded when the picker shows.
private struct TrackerScopePicker: View {
    @Bindable var project: Project
    let account: TrackerAccount
    let connections: TrackerConnections

    @Environment(\.modelContext) private var context
    /// A read-only form loads nothing: it needs no list.
    @Environment(\.isEnabled) private var isEnabled
    @State private var loading = ScopeLoading.loading
    /// Counts the presses of Try again.
    @State private var loadRequest = 0

    private enum ScopeLoading {
        case loading
        case loaded([TrackerScope])
        case failed(String)
    }

    /// The loaded scopes, and the kept one in front while it is not among
    /// them, so a list that fails or lacks it never changes the project.
    private var choices: [TrackerScope] {
        let loaded = if case let .loaded(scopes) = loading {
            scopes
        } else {
            [TrackerScope]()
        }
        guard let kept = project.trackerScope, !loaded.contains(where: { $0.id == kept }) else { return loaded }
        return [TrackerScope(id: kept, name: "")] + loaded
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("Issues from", selection: $project.trackerScope) {
                    Text("Anywhere in the tracker").tag(String?.none)
                    ForEach(choices, id: \.id) { scope in
                        Text(verbatim: title(of: scope))
                            .tag(Optional(scope.id))
                    }
                }
                .labelsHidden()
                .buttonSizing(.fitted)
                if case .loading = loading, isEnabled {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Loading")
                }
            }
            if case let .failed(message) = loading {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(Color.bad)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { loadRequest += 1 }
            }
        }
        .task(id: [loadRequest, isEnabled ? 1 : 0]) {
            guard isEnabled else { return }
            loading = .loading
            do {
                let tracker = try connections.tracker(for: account, in: context)
                // A tracker that lists no scopes offers only "anywhere" and the kept one.
                guard tracker.capabilities.contains(.listScopes) else {
                    loading = .loaded([])
                    return
                }
                let scopes = try await tracker.scopes()
                loading = .loaded(scopes)
                connections.follow(scopes, of: account, in: context)
            } catch is CancellationError {
                // The form went away, so nothing shows the list.
            } catch {
                loading = .failed(error.trackerMessage(for: account.kind))
            }
        }
    }

    /// What the pop-up shows for `scope`: its id and its name where people
    /// know scopes by their ids, as Jira projects by their keys, otherwise its
    /// name. A kept scope that is not in the list, as while it loads, when it
    /// failed or in a read-only form, has no name: its id shows where it is
    /// readable, and a neutral text where it is not, never a raw id.
    private func title(of scope: TrackerScope) -> String {
        if scope.name.isEmpty {
            account.kind.hasReadableScopeIDs ? scope.id : String(localized: "The chosen part of the tracker")
        } else if account.kind.hasReadableScopeIDs {
            "\(scope.id) · \(scope.name)"
        } else {
            scope.name
        }
    }
}
