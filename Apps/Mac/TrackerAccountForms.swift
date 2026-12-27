import DontBurnCore
import SwiftData
import SwiftUI

/// The form of a Jira account being added: the site, the sign-in, why the
/// token is asked for, its name, Test and Add.
struct NewJiraAccountForm: View {
    let connections: TrackerConnections
    let added: (TrackerAccount) -> Void

    @Environment(\.modelContext) private var context
    @State private var site = ""
    @State private var email = ""
    @State private var token = ""
    @State private var name = ""
    @State private var check = CheckState.idle
    /// Counts the presses of Test. 0 after an edit, so an edit stops a Test that runs.
    @State private var checkRequest = 0
    @State private var addError: String?

    /// Where an Atlassian account makes its API tokens.
    private static let tokenPage = URL(string: "https://id.atlassian.com/manage/api-tokens")

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    accountLabel("Site")
                    TextField("Site", text: $site, prompt: Text(verbatim: "https://acme.atlassian.net"))
                        .labelsHidden()
                        .accessibilityLabel("Site address")
                }
                GridRow {
                    accountLabel("Email")
                    TextField("Email", text: $email)
                        .labelsHidden()
                        .accessibilityLabel("Email")
                }
                GridRow {
                    accountLabel("API token")
                    VStack(alignment: .leading, spacing: 6) {
                        SecureField("API token", text: $token)
                            .labelsHidden()
                            .accessibilityLabel("API token")
                        Text("""
                        Jira asks for an API token so the app can read your issues. \
                        The email and the token are kept in the Keychain on this Mac, never in the app's data.
                        """)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        if let page = Self.tokenPage {
                            Link("Create an API token", destination: page)
                                .font(.callout)
                        }
                    }
                }
                GridRow {
                    accountLabel("Name")
                    TextField("Name", text: $name, prompt: Text("The site's name if left empty"))
                        .labelsHidden()
                        .accessibilityLabel("Name")
                }
                GridRow {
                    // An empty cell. Unsized, it would keep the fields
                    // narrower than on the Rhythm tab.
                    Color.clear
                        .frame(width: 0, height: 0)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Button("Test") { checkRequest += 1 }
                                .disabled(check == .checking)
                            Button("Add account", action: add)
                                .keyboardShortcut(.defaultAction)
                        }
                        CheckResult(state: check)
                        if let addError {
                            Label(addError, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(Color.bad)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .controlSize(.large)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .onChange(of: [site, email, token]) {
            check = .idle
            checkRequest = 0
            addError = nil
        }
        .task(id: checkRequest) {
            guard checkRequest > 0 else { return }
            check = .checking
            do {
                let (root, signIn) = try TrackerAccountRoster.jiraSignIn(siteAddress: site, email: email, token: token)
                try await connections.jiraTracker(site: root, signIn: signIn).checkSignIn()
                check = .passed
            } catch is CancellationError {
                // An edit or leaving the form stopped it, so its result means nothing.
            } catch {
                check = .failed(error.trackerMessage)
            }
        }
    }

    private func add() {
        do {
            let account = try connections.roster(context).addJira(
                siteAddress: site, email: email, token: token, displayName: name,
            )
            added(account)
        } catch {
            // One message at a time: a Test's result, or a running Test's, would say the same again.
            check = .idle
            checkRequest = 0
            addError = error.trackerMessage
        }
    }
}

/// The form of a Trello account being added: the API key, a way to get a
/// token, the token, and Add, which asks Trello whose they are first and names
/// the account after that member.
///
/// Leaving the form, or an edit, while Add runs stops it, and nothing is added.
struct NewTrelloAccountForm: View {
    let connections: TrackerConnections
    let added: (TrackerAccount) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @State private var key = ""
    @State private var token = ""
    /// Counts the presses of Add. 0 after an edit, so an edit stops an Add that runs.
    @State private var addRequest = 0
    @State private var isAdding = false
    @State private var addError: String?

    /// Trello's page for a read-only token that never expires, for the key typed.
    private var tokenPage: URL? {
        TrelloTracker.authorizationPage(key: key, appName: Bundle.main.displayName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    accountLabel("API key")
                    VStack(alignment: .leading, spacing: 6) {
                        // Prompts, so the two empty fields read as places to type.
                        TextField("API key", text: $key, prompt: Text("Paste your API key"))
                            .labelsHidden()
                            .accessibilityLabel("API key")
                        Text("The key comes from the Power-Up you registered in Trello's admin portal.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                GridRow {
                    accountLabel("Token")
                    VStack(alignment: .leading, spacing: 6) {
                        SecureField("Token", text: $token, prompt: Text("Paste the token"))
                            .labelsHidden()
                            .accessibilityLabel("Token")
                        Text("""
                        Trello shows a token once you allow read-only access. \
                        The key and the token are kept in the Keychain on this Mac, never in the app's data.
                        """)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        Button("Get a token") {
                            if let tokenPage {
                                openURL(tokenPage)
                            }
                        }
                        .disabled(tokenPage == nil)
                    }
                }
                GridRow {
                    // An empty cell. Unsized, it would keep the fields
                    // narrower than on the Rhythm tab.
                    Color.clear
                        .frame(width: 0, height: 0)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Button("Add account") { addRequest += 1 }
                                .keyboardShortcut(.defaultAction)
                                .disabled(isAdding)
                            if isAdding {
                                ProgressView()
                                    .controlSize(.small)
                                    .accessibilityLabel("Adding")
                            }
                        }
                        if let addError {
                            Label(addError, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .foregroundStyle(Color.bad)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .controlSize(.large)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .onChange(of: [key, token]) {
            addRequest = 0
            isAdding = false
            addError = nil
        }
        // A task of the form's own, so leaving the form cancels it.
        .task(id: addRequest) {
            guard addRequest > 0 else { return }
            isAdding = true
            addError = nil
            do {
                let account = try await connections.addTrello(key: key, token: token, in: context)
                added(account)
            } catch is CancellationError {
                // An edit or leaving the form stopped it, and nothing was added.
            } catch {
                isAdding = false
                addError = error.trackerMessage(for: .trello)
            }
        }
    }
}

/// The form of a connected account: its name, its site, where its sign-in
/// is kept, and Test.
///
/// It reads no Keychain item until Test is pressed, so the email is not shown.
struct TrackerAccountForm: View {
    @Bindable var account: TrackerAccount
    let connections: TrackerConnections
    let save: () -> Void

    @Environment(\.modelContext) private var context
    @State private var check = CheckState.idle
    @State private var checkRequest = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    accountLabel("Name")
                    TextField("Name", text: $account.displayName)
                        .labelsHidden()
                        .accessibilityLabel("Name")
                }
                GridRow {
                    accountLabel("Site")
                    Text(verbatim: account.baseAddress)
                        .textSelection(.enabled)
                }
                GridRow {
                    accountLabel("Sign-in")
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Kept in the Keychain on this Mac.")
                            .foregroundStyle(.secondary)
                        if connections.asksForPassword {
                            Text("""
                            After each update, macOS asks once for your login password so the app can read the token. \
                            Choose Always Allow.
                            """)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    // Measured at its full width, so the row is no taller than its lines.
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                GridRow {
                    // An empty cell. Unsized, it would keep the fields
                    // narrower than on the Rhythm tab.
                    Color.clear
                        .frame(width: 0, height: 0)
                    VStack(alignment: .leading, spacing: 8) {
                        Button("Test") { checkRequest += 1 }
                            .disabled(check == .checking)
                        CheckResult(state: check)
                    }
                }
            }
            .controlSize(.large)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 26)
        .onChange(of: account.displayName) { save() }
        .task(id: checkRequest) {
            guard checkRequest > 0 else { return }
            check = .checking
            do {
                try await connections.tracker(for: account, in: context).checkSignIn()
                check = .passed
            } catch is CancellationError {
                // Leaving the form stopped it, so its result means nothing.
            } catch {
                check = .failed(error.trackerMessage(for: account.kind))
            }
        }
    }
}

/// Where a Test of an account's sign-in stands.
enum CheckState: Equatable {
    case idle
    case checking
    case passed
    case failed(String)
}

/// The result of a Test, under its button, in the design's ok and bad colours.
struct CheckResult: View {
    let state: CheckState

    var body: some View {
        switch state {
        case .idle:
            EmptyView()
        case .checking:
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("Testing")
        case .passed:
            Label("Connected", systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Color.good)
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(Color.bad)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A form's label: muted and right-aligned in a 130 pt column, as in the workspace form.
func accountLabel(_ title: LocalizedStringKey) -> some View {
    Text(title)
        .foregroundStyle(.secondary)
        .frame(width: 130, alignment: .trailing)
}

#Preview("New Jira account") {
    if let container = ModelContainer.sample {
        NewJiraAccountForm(connections: .sample) { _ in }
            .modelContainer(container)
            .frame(width: 539, height: 470)
    }
}

#Preview("New Trello account") {
    if let container = ModelContainer.sample {
        NewTrelloAccountForm(connections: .sample) { _ in }
            .modelContainer(container)
            .frame(width: 539, height: 470)
    }
}

#Preview("Acme Jira") {
    let container = ModelContainer.sample
    if let container, let account = try? container.mainContext.fetch(FetchDescriptor<TrackerAccount>()).first {
        TrackerAccountForm(account: account, connections: .sample) {}
            .modelContainer(container)
            .frame(width: 539, height: 470)
    }
}
