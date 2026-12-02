import DontBurnCore
import SwiftData
import SwiftUI

/// The Trackers tab, or why it can't be shown when the store could not be opened.
struct TrackersTab: View {
    let container: ModelContainer?
    let setup: TrackerSetup

    var body: some View {
        if let container {
            TrackersPane(setup: setup)
                .modelContainer(container)
        } else {
            ContentUnavailableView(
                "The data could not be opened",
                systemImage: "exclamationmark.triangle",
                description: Text("Trackers can't be shown or changed right now."),
            )
        }
    }
}

/// The Trackers tab: a section per connected account, with Test and Remove,
/// and "Add account…", which opens the sheet for a new one.
private struct TrackersPane: View {
    let setup: TrackerSetup

    @Environment(\.modelContext) private var context
    @Query(sort: \TrackerAccount.displayName) private var accounts: [TrackerAccount]
    @State private var isAdding = false
    @State private var removal: TrackerAccount?
    /// Why the last removal failed, or `nil`.
    @State private var removalError: Text?

    var body: some View {
        Form {
            if accounts.isEmpty {
                Section {
                    Text("No trackers connected.")
                    addButton
                }
            } else {
                ForEach(accounts) { account in
                    AccountSection(account: account, setup: setup) { removal = account }
                }
                Section {
                    addButton
                } footer: {
                    Text("""
                    After each update, macOS asks once for your login password so the app can read the token. \
                    Choose Always Allow.
                    """)
                    .foregroundStyle(.secondary)
                }
            }
            if let removalError {
                Section {
                    Label { removalError } icon: { Image(systemName: "exclamationmark.triangle") }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isAdding) {
            AddTrackerAccountSheet(setup: setup)
        }
        .confirmationDialog(
            "Remove “\(removal?.displayName ?? "")”?",
            isPresented: Binding { removal != nil } set: { _ in removal = nil },
            presenting: removal,
        ) { account in
            Button("Remove", role: .destructive) {
                // The button's action cannot wait, and the Keychain is reached off the main actor.
                Task { await remove(account) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("""
            Its token leaves the Keychain, and its projects lose their tracker. Linked issues stay in the history.
            """)
        }
    }

    private var addButton: some View {
        Button("Add account…") { isAdding = true }
    }

    private func remove(_ account: TrackerAccount) async {
        let kind = account.kind
        do {
            try await setup.remove(account, from: context)
            removalError = nil
        } catch {
            removalError = trackerMessage(error, kind: kind)
        }
    }
}

/// One account: its name, its kind, Test with its result in one line, and Remove.
private struct AccountSection: View {
    let account: TrackerAccount
    let setup: TrackerSetup
    let remove: () -> Void

    @State private var result: TestResult?

    var body: some View {
        Section {
            // A Sessions row: the result is a muted line under the kind, not a row of its own.
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: account.kind.name)
                    resultLine
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Button("Test") {
                    // The button's action cannot wait, and the test reaches the network.
                    Task { await test() }
                }
                .disabled(result == .testing)
                Button("Remove", action: remove)
            }
        } header: {
            Text(verbatim: account.displayName)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var resultLine: some View {
        switch result {
        case .testing: Text("Testing…")
        case let .passed(name):
            // Green, as the Sessions tab's positive chips are.
            Label {
                Text("Connected as \(name).")
            } icon: {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.green)
            }
        case let .failed(message): Label { message } icon: { Image(systemName: "exclamationmark.triangle") }
        case nil: EmptyView()
        }
    }

    private func test() async {
        result = .testing
        do {
            let tracker = try await setup.tracker(for: account)
            result = try await .passed(tracker.accountName())
        } catch {
            result = .failed(trackerMessage(error, kind: account.kind))
        }
    }
}

/// What the last Test of an account showed.
private enum TestResult: Equatable {
    case testing
    case passed(String)
    case failed(Text)
}

/// The sheet that adds a Trello account: its API key, a way to get a token,
/// and the token. Adding tests the two first.
///
/// Trello is the only tracker that can be added so far, so its fields are the
/// sheet's. This is the one view whose fields depend on the kind of tracker.
private struct AddTrackerAccountSheet: View {
    let setup: TrackerSetup

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var key = ""
    @State private var token = ""
    @State private var isAdding = false
    @State private var adding: Task<Void, Never>?
    /// Why the last attempt to add failed, or `nil`.
    @State private var failure: Text?

    var body: some View {
        Form {
            Section {
                // Prompts, so the two empty fields read as places to type.
                TextField("API key", text: $key, prompt: Text("Paste your API key"))
                HStack {
                    Text("Trello shows a token once you allow read-only access.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Get a token") {
                        if let page {
                            openURL(page)
                        }
                    }
                    .disabled(page == nil)
                }
                SecureField("Token", text: $token, prompt: Text("Paste the token"))
            } header: {
                Text("Add a Trello account")
            } footer: {
                Text("The key comes from the Power-Up you registered in Trello's admin portal.")
                    .foregroundStyle(.secondary)
            }
            if let failure {
                Section {
                    Label { failure } icon: { Image(systemName: "exclamationmark.triangle") }
                }
            }
        }
        .formStyle(.grouped)
        // An inset rather than a row under the form, so the form's background
        // runs on under the buttons, with no seam in dark.
        .safeAreaInset(edge: .bottom) {
            HStack {
                Spacer()
                if isAdding {
                    ProgressView()
                        .controlSize(.small)
                }
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    // The button's action cannot wait, and adding reaches the network.
                    // Kept, so closing the sheet stops it.
                    adding = Task { await add() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(credentials == nil || isAdding)
            }
            .padding([.horizontal, .bottom], 20)
        }
        // The Sessions tab's sheet width, which keeps the token hint on one line.
        .frame(width: 600)
        // However the sheet closes, Cancel or Escape, an Add under way stops
        // and saves nothing.
        .onDisappear { adding?.cancel() }
    }

    private var credentials: TrelloCredentials? {
        TrelloCredentials(key: key, token: token)
    }

    /// Trello's page for a read-only token that never expires, for the key typed.
    private var page: URL? {
        TrelloCredentials.authorizationPage(key: key, appName: Bundle.main.displayName)
    }

    private func add() async {
        guard let credentials else { return }
        isAdding = true
        defer { isAdding = false }
        do {
            try await setup.addTrello(credentials, to: context)
            dismiss()
        } catch {
            failure = trackerMessage(error, kind: .trello)
        }
    }
}

#Preview("Sample accounts") {
    TrackersTab(container: .sample, setup: .sample)
        .frame(width: 760, height: 470)
}

#Preview("No account") {
    // Without its store the preview shows the tab's own line for that, which is all a failure means here.
    TrackersTab(container: try? ModelStore.inMemory(), setup: .sample)
        .frame(width: 760, height: 470)
}
