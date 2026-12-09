import DontBurnCore
import SwiftData
import SwiftUI

/// A project's tracker account, and below it where in that tracker its
/// issues come from, in the project's form.
struct ProjectTrackerPicker: View {
    @Bindable var project: Project
    /// Every tracker account, to choose from.
    let accounts: [TrackerAccount]
    let connections: TrackerConnections

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Tracker", selection: account) {
                Text("None").tag(TrackerAccount.ID?.none)
                ForEach(accounts) { account in
                    Text(verbatim: account.displayName.shownName).tag(Optional(account.id))
                }
            }
            .labelsHidden()
            .buttonSizing(.fitted)
            if let chosen = project.trackerAccount {
                TrackerScopePicker(project: project, account: chosen, connections: connections)
                    .id(chosen.id)
            }
        }
    }

    private var account: Binding<TrackerAccount.ID?> {
        Binding {
            project.trackerAccount?.id
        } set: { id in
            project.useTracker(accounts.first { $0.id == id })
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
                loading = try await .loaded(tracker.scopes())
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
