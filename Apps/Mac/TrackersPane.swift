import DontBurnCore
import os
import SwiftData
import SwiftUI

/// What the Trackers tab's list has chosen: an account, or the one being added.
private enum TrackerRow: Hashable {
    case account(TrackerAccount.ID)
    case new
}

/// An account as the removal dialog names it, because the dialog outlives the account it removes.
private struct AccountName {
    let id: TrackerAccount.ID
    let name: String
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

    /// Whether the new account's form shows. Choosing another row drops what was typed.
    private var isAdding: Bool {
        selection == .new
    }

    private var selected: TrackerAccount? {
        guard case let .account(id) = selection else { return nil }
        return accounts.first { $0.id == id }
    }

    var body: some View {
        Group {
            if accounts.isEmpty, !isAdding {
                NoTrackersView { selection = .new }
            } else {
                HStack(spacing: 0) {
                    list
                        .frame(width: 220)
                    Divider()
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear {
            if selection == nil {
                selection = accounts.first.map { .account($0.id) }
            }
        }
        .confirmationDialog(
            "Remove “\(removalCandidate?.name ?? "")”?",
            isPresented: Binding { removalCandidate != nil } set: { _ in removalCandidate = nil },
            presenting: removalCandidate,
        ) { candidate in
            Button("Remove", role: .destructive) { remove(candidate.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("""
            Its email and token are deleted from the Keychain. \
            Its projects lose their tracker, and linked issues keep their key and title.
            """)
        }
        .alert(
            "The account could not be removed",
            isPresented: Binding { removalError != nil } set: { _ in removalError = nil },
        ) {
            Button("OK") {}
        } message: {
            Text(removalError ?? "")
        }
    }

    private var list: some View {
        List(selection: $selection) {
            ForEach(accounts) { account in
                Text(verbatim: account.displayName.shownName)
                    .tag(TrackerRow.account(account.id))
            }
            if isAdding {
                Text("New Jira account")
                    .tag(TrackerRow.new)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                bar
            }
        }
        // The sidebar material would otherwise run up under the tab bar.
        .clipped()
    }

    /// + and − under the list. − on the new account drops it.
    private var bar: some View {
        HStack(spacing: 0) {
            Button {
                selection = .new
            } label: {
                Image(systemName: "plus")
                    .frame(width: 30, height: 26)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Add a Jira account")
            Button {
                if let selected {
                    removalCandidate = AccountName(id: selected.id, name: selected.displayName.shownName)
                } else {
                    selection = accounts.first.map { .account($0.id) }
                }
            } label: {
                Image(systemName: "minus")
                    .frame(width: 30, height: 26)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(isAdding ? "Cancel the new account" : "Remove this account")
            .disabled(selection == nil)
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var detail: some View {
        if isAdding {
            NewJiraAccountForm(connections: connections) { selection = .account($0.id) }
        } else if let selected {
            TrackerAccountForm(account: selected, connections: connections, save: save)
                .id(selected.id)
        } else {
            Text("Choose an account")
                .foregroundStyle(.secondary)
        }
    }

    private func remove(_ id: TrackerAccount.ID) {
        guard let account = accounts.first(where: { $0.id == id }) else { return }
        let rest = accounts.filter { $0.id != id }
        do {
            try connections.roster(context).remove(account)
            selection = rest.first.map { .account($0.id) }
        } catch {
            removalError = error.trackerMessage
        }
    }

    private func save() {
        do {
            try context.save()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "trackers")
                .error("Could not save a tracker account: \(error.localizedDescription)")
        }
    }
}

/// The Trackers tab with no account: one line, and a way to add the first,
/// as the Workspaces and Rhythm tabs show theirs.
private struct NoTrackersView: View {
    let add: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("No tracker connected", systemImage: "checklist")
        } actions: {
            Button("Add a Jira account", action: add)
                .buttonStyle(.borderedProminent)
        }
    }
}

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
