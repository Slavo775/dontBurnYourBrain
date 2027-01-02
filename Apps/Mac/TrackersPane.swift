import DontBurnCore
import SwiftData
import SwiftUI

/// What the Trackers tab's list has chosen: an account, or the one of a kind being added.
private enum TrackerRow: Hashable {
    case account(TrackerAccount.ID)
    case new(TrackerKind)
}

/// An account as the removal dialog names it, because the dialog outlives the account it removes.
private struct AccountName {
    let id: TrackerAccount.ID
    let name: String
    /// Whether the Keychain holds a sign-in that goes with it.
    let hasSignIn: Bool
}

/// The Trackers tab: the connected accounts on the left with + and −, and the
/// chosen account's form, or the form of the one being added, on the right.
struct TrackersPane: View {
    let connections: TrackerConnections

    @Environment(\.modelContext) private var context
    @Query(sort: \TrackerAccount.displayName) private var accounts: [TrackerAccount]

    @State private var selection: TrackerRow?
    @State private var removalCandidate: AccountName?
    @State private var removalError: String?
    @State private var changes = SettingsChanges("trackers")

    /// The kind of the account being added, whose form shows, or `nil`.
    /// Choosing another row drops what was typed.
    private var newKind: TrackerKind? {
        guard case let .new(kind) = selection else { return nil }
        return kind
    }

    private var selected: TrackerAccount? {
        guard case let .account(id) = selection else { return nil }
        return accounts.first { $0.id == id }
    }

    var body: some View {
        Group {
            if accounts.isEmpty, newKind == nil {
                NoTrackersView(kinds: newKinds) { selection = .new($0) }
            } else {
                SettingsList {
                    list
                } bar: {
                    bar
                } detail: {
                    detail
                }
            }
        }
        .saysWhatFailed(changes)
        .onAppear {
            if selection == nil {
                selection = accounts.first.map { .account($0.id) }
            }
        }
        .confirmationDialog(
            "Remove “\(removalCandidate?.name ?? "")”?",
            isPresented: $removalCandidate.isPresent,
            presenting: removalCandidate,
        ) { candidate in
            Button("Remove", role: .destructive) { remove(candidate.id) }
            Button("Cancel", role: .cancel) {}
        } message: { candidate in
            if candidate.hasSignIn {
                Text("""
                Its sign-in is deleted from the Keychain. \
                Its projects lose their tracker, and linked issues keep their key and title.
                """)
            } else {
                Text("Its projects lose their tracker, and linked issues keep their key and title.")
            }
        }
        .alert(
            "The account could not be removed",
            isPresented: $removalError.isPresent,
        ) {
            Button("OK") {}
        } message: {
            Text(removalError ?? "")
        }
    }

    /// The kinds of account that can be added now.
    private var newKinds: [TrackerKind] {
        connections.newAccountKinds(beside: accounts)
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(accounts) { account in
                Text(verbatim: account.displayName.shownName)
                    .tag(TrackerRow.account(account.id))
            }
            if let newKind {
                NewAccountName(kind: newKind)
                    .tag(TrackerRow.new(newKind))
            }
        }
    }

    /// + and − under the list. + asks which kind of tracker. − on the new account drops it.
    @ViewBuilder
    private var bar: some View {
        Menu {
            NewAccountChoices(kinds: newKinds) { selection = .new($0) }
        } label: {
            // A label with the text, not a bare image: the menu takes its accessibility
            // title from the label, and from the image alone it may read "Add".
            Label("Add an account", systemImage: "plus")
                .labelStyle(.iconOnly)
                .listBarIcon()
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        ListBarButton(.remove, newKind != nil ? "Cancel the new account" : "Remove this account") {
            if let selected {
                removalCandidate = AccountName(
                    id: selected.id, name: selected.displayName.shownName, hasSignIn: selected.kind.hasSignIn,
                )
            } else {
                selection = accounts.first.map { .account($0.id) }
            }
        }
        .disabled(selection == nil)
    }

    @ViewBuilder
    private var detail: some View {
        if let newKind {
            // Here a view tells the kinds apart: each asks for its own sign-in, or for none.
            switch newKind {
            case .jira: NewJiraAccountForm(connections: connections) { selection = .account($0.id) }
            case .trello: NewTrelloAccountForm(connections: connections) { selection = .account($0.id) }
            case .tasksApp: NewTasksAppForm(connections: connections) { selection = .account($0.id) }
            // Never chosen: own tasks have no account, see NewAccountChoices.
            case .ownTasks: EmptyView()
            }
        } else if let selected {
            if selected.kind.hasSignIn {
                TrackerAccountForm(account: selected, connections: connections, save: save)
                    .id(selected.id)
            } else {
                TasksAppAccountForm(account: selected, connections: connections) { selection = .account($0.id) }
                    .id(selected.id)
            }
        } else {
            Text("Choose an account")
                .foregroundStyle(.secondary)
        }
    }

    private func remove(_ id: TrackerAccount.ID) {
        guard let account = accounts.first(where: { $0.id == id }) else { return }
        let rest = accounts.filter { $0.id != id }
        let isShared = account.kind.isShared
        do {
            try connections.roster(context).remove(account)
            if !isShared {
                // The switch goes with the page it is on. Connected again, it starts off.
                connections.writesTime.turn(on: false, at: .now)
                connections.timeForwarding.forget()
            }
            selection = rest.first.map { .account($0.id) }
        } catch {
            removalError = error.trackerMessage
        }
    }

    private func save() {
        changes.perform("save a tracker account") {
            try context.save()
        }
    }
}

/// The Trackers tab with no account: one line, and a way to add the first,
/// as the Workspaces and Rhythm tabs show theirs.
private struct NoTrackersView: View {
    let kinds: [TrackerKind]
    let add: (TrackerKind) -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No tracker connected", systemImage: "checklist")
        } actions: {
            Menu("Add an account") {
                NewAccountChoices(kinds: kinds, add: add)
            }
            .menuStyle(.button)
            .buttonStyle(.borderedProminent)
            .fixedSize()
        }
    }
}

/// One choice per kind of tracker that can be added, in a menu that adds one.
private struct NewAccountChoices: View {
    let kinds: [TrackerKind]
    let add: (TrackerKind) -> Void

    var body: some View {
        ForEach(kinds, id: \.self) { kind in
            Button { add(kind) } label: { NewAccountName(kind: kind) }
        }
    }
}

/// What an account that is being added is called: the Tasks app by its name,
/// since there is only one and nothing to sign in to.
private struct NewAccountName: View {
    let kind: TrackerKind

    var body: some View {
        if kind.hasSignIn {
            Text("New \(kind.name) account")
        } else {
            Text(verbatim: kind.name)
        }
    }
}

#if DEBUG
#Preview("Sample data") {
    if let container = ModelContainer.sample {
        TrackersPane(connections: .sample)
            .modelContainer(container)
            .frame(width: 760, height: 470)
    }
}

#Preview("No tracker") {
    // A preview without a store simply shows nothing.
    if let container = try? ModelStore.inMemory() {
        TrackersPane(connections: .sample)
            .modelContainer(container)
            .frame(width: 760, height: 470)
    }
}
#endif
