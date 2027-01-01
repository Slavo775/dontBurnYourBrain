import DontBurnCore
import SwiftUI
import UniformTypeIdentifiers

/// The Sessions tab: the Claude Code profiles with their hook, the switch
/// for the agents' proposed time, the other agents, and the terminals Focus
/// brings forward.
struct SessionsPane: View {
    let setup: HookSetup
    let terminalFocus: TerminalFocus
    /// The notifications, which an install asks to allow, or `nil` for none.
    let alerts: AlertCenter?
    /// Whether the window proposes the agents' time, or `nil` for no switch.
    var proposals: ProposalSettings?

    @State private var isPicking = false
    @State private var sheet: SessionsSheet?

    var body: some View {
        Form {
            profilesSection
            if let error = setup.installerError {
                Section {
                    Label(error.message, systemImage: "exclamationmark.triangle")
                }
            }
            if let lines = setup.scratchLines {
                devSection(lines: lines)
            }
            if let instruction = setup.issueInstruction {
                IssueInstructionSection(instruction: instruction)
            }
            if let proposals {
                ProposalSection(settings: proposals)
            }
            Section("Other agents") {
                HStack {
                    AgentIcon()
                    Text(verbatim: "Codex")
                    Spacer()
                    StatusChip(text: "added later", isPositive: false)
                }
            }
            TerminalsSection(terminalFocus: terminalFocus)
        }
        .formStyle(.grouped)
        .onAppear { setup.refresh() }
        .fileImporter(
            isPresented: $isPicking,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: true,
        ) { result in
            // A cancelled or failed pick adds nothing.
            if let urls = try? result.get() {
                setup.add(urls)
            }
        }
        // Profile folders such as .claude are hidden.
        .fileDialogBrowserOptions(.includeHiddenFiles)
        .fileDialogDefaultDirectory(setup.pickerFolder)
        .sheet(item: $sheet) { sheet in
            SessionsSheetView(
                sheet: sheet,
                manualLines: setup.manualLines,
                close: { self.sheet = nil },
                install: install,
            )
        }
    }

    /// The profiles, each with its hook, and the way to add one.
    private var profilesSection: some View {
        Section {
            if setup.profiles.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No Claude Code profile found.")
                    Text("Add one by its folder, such as .claude in your home folder.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(setup.profiles) { profile in
                ProfileRow(
                    profile: profile,
                    status: setup.statuses[profile.id],
                    sharers: setup.sharers(of: profile),
                    install: { askToInstall(profile) },
                    uninstall: { uninstall(profile) },
                )
            }
            Button("Add a profile folder…") { isPicking = true }
        } header: {
            Text("Claude Code profiles")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sessions that are already running pick up the hook with their next prompt.")
                Text("After you move or rename the app, install the hook again.")
                if asksToNotify {
                    Text("Allow notifications to hear when an agent needs you.")
                }
            }
            .foregroundStyle(.secondary)
        }
    }

    /// What the Dev build says instead of installing into a real profile.
    private func devSection(lines: String) -> some View {
        Section("Dev build") {
            VStack(alignment: .leading, spacing: 4) {
                Text("The Dev build installs only into profiles in its stand-in folder.")
                Text("To try the hook in a scratch project, add these lines to its .claude/settings.json.")
            }
            .fixedSize(horizontal: false, vertical: true)
            LinesView(text: lines)
        }
    }

    private func askToInstall(_ profile: ClaudeProfile) {
        switch setup.plan(for: profile) {
        case let .success(plan):
            let affected = [profile] + setup.sharers(of: profile)
            sheet = SessionsSheet(.confirm(plan, affected: affected.map(\.name)))
        case let .failure(error):
            sheet = refusal(error, file: profile.settingsFile ?? profile.folder, isUninstall: false)
        }
    }

    /// Whether an install would ask to allow notifications, or asks now.
    private var asksToNotify: Bool {
        guard let alerts, alerts.canAskPermission else { return false }
        return alerts.isAskingPermission || setup.statuses.values.contains { $0 == .notInstalled || $0 == .stale }
    }

    private func install(_ plan: HookInstallPlan) {
        sheet = nil
        if let error = setup.install(plan) {
            sheet = refusal(error, file: plan.settingsFile, isUninstall: false)
        } else {
            // The hook brings the session alerts, so their permission is asked here, the footer saying why.
            alerts?.askPermissionIfUndetermined()
        }
    }

    private func uninstall(_ profile: ClaudeProfile) {
        let file = profile.settingsFile ?? profile.folder
        switch setup.uninstall(profile) {
        case let .success(result): sheet = SessionsSheet(.uninstalled(result, file: file))
        case let .failure(error): sheet = refusal(error, file: file, isUninstall: true)
        }
    }

    /// A refused install or uninstall, with the command whose groups are taken
    /// out by hand: a stale install's, which runs the old copy, or for an
    /// uninstall otherwise this copy's own.
    private func refusal(_ error: HookInstallError, file: String, isUninstall: Bool) -> SessionsSheet {
        let stale = setup.installer?.staleCommand(ofSettingsFile: file)
        let own = isUninstall ? setup.installer?.command.text : nil
        return SessionsSheet(.refused(error, file: file, isUninstall: isUninstall, commandToTakeOut: stale ?? own))
    }
}

/// One profile: its name, path and sharers, and its hook.
private struct ProfileRow: View {
    let profile: ClaudeProfile
    /// The hook, or `nil` when it cannot be told.
    let status: HookStatus?
    let sharers: [ClaudeProfile]
    let install: () -> Void
    let uninstall: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            AgentIcon()
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: profile.name)
                Text(verbatim: displayPath(profile.folder))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .truncationMode(.middle)
                    .help(displayPath(profile.folder))
                if !sharers.isEmpty {
                    Text("Shares its settings file with \(sharers.map(\.name).formatted(.list(type: .and)))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if status == .foundWithoutRecord {
                    Text("Added outside this app, so it is removed by hand.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if status == .outdated {
                    Text("Installed by an older version. Uninstall it, then install it again.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if status == .stale {
                    Text("Installed for a copy of the app at another place. Install again to use this copy.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            switch status {
            case .installed, .outdated:
                StatusChip(text: "hook installed", isPositive: true)
                Button("Uninstall", action: uninstall)
            case .foundWithoutRecord:
                StatusChip(text: "hook installed", isPositive: true)
            case .stale:
                Button("Install again", action: install)
                Button("Uninstall", action: uninstall)
            case .notInstalled:
                Button("Install hook", action: install)
            case .outOfReach:
                StatusChip(text: "scratch project only", isPositive: false)
            case nil:
                EmptyView()
            }
        }
    }
}

/// The text that tells a session's agent to report its issue, and the entries
/// that let it run the commands, each to copy. The app writes neither anywhere.
private struct IssueInstructionSection: View {
    let instruction: IssueInstruction

    var body: some View {
        Section {
            Text("""
            Paste this into your own instructions, such as CLAUDE.md in your profile folder, \
            so agents report their issue. It holds this Mac's path, so keep it out of shared files.
            """)
            .fixedSize(horizontal: false, vertical: true)
            // Uncapped, so no sentence the owner pastes is hidden below an overlay scroller.
            CopyableLines(text: instruction.text, copyLabel: "Copy the instruction", maxHeight: nil)
            Text("""
            These entries let the agent run the commands without asking each time. \
            Add them under permissions.allow in the profile's settings.json.
            """)
            .fixedSize(horizontal: false, vertical: true)
            CopyableLines(text: instruction.allowEntries, copyLabel: "Copy the permission entries")
        } header: {
            Text("Issue reports")
        } footer: {
            Text("After you move the app, copy this again.")
                .foregroundStyle(.secondary)
        }
    }
}

/// Lines in a selectable box, with a button that puts them on the general pasteboard.
struct CopyableLines: View {
    let text: String
    /// What the Copy button is called for VoiceOver, as two of them share a section.
    let copyLabel: LocalizedStringKey
    /// The height past which the lines scroll, or `nil` to show them all.
    var maxHeight: CGFloat? = 180

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            LinesView(text: text, maxHeight: maxHeight)
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            .accessibilityLabel(copyLabel)
        }
    }
}

/// The terminal tile in front of an agent's row.
struct AgentIcon: View {
    var body: some View {
        // Decoration: the row's text says what it is.
        Image(systemName: "terminal")
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}

/// A small status label, such as "hook installed".
struct StatusChip: View {
    let text: LocalizedStringKey
    let isPositive: Bool

    var body: some View {
        Text(text)
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .foregroundStyle(isPositive ? Color.green : Color.secondary)
            .background(Capsule().fill(Color.sunken))
    }
}

/// JSON lines in a monospaced, selectable block.
struct LinesView: View {
    let text: String
    /// The height past which the lines scroll, or `nil` to show them all.
    var maxHeight: CGFloat? = 180

    var body: some View {
        if let maxHeight {
            ScrollView { lines }
                .frame(maxHeight: maxHeight)
        } else {
            lines
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lines: some View {
        Text(verbatim: text)
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension HookInstallError {
    /// What the user reads about the error.
    var message: LocalizedStringKey {
        switch self {
        case .missing: "The profile has no settings.json."
        case .notAFile: "settings.json is not a file."
        case .unreadable: "settings.json could not be read."
        case .tooLarge: "settings.json is too large to edit safely."
        case .notJSONObject: "settings.json is not a JSON object."
        case .unusualFormatting: "settings.json is formatted in a way the app would change, so it is left as it is."
        case .hooksNotObjectOfLists: "The hooks in settings.json are not in the form Claude Code writes."
        case .hardLinked: "settings.json has another hard link, which a write would split from it."
        case .alreadyInstalled: "The hook is already in this file."
        case .notInstalled: "No install of the hook into this file is on record."
        case .outsideAllowedFolder: "The Dev build changes no settings file outside its stand-in folder."
        case .changedMeanwhile: "The file changed while it was being edited. Nothing was written. Try again."
        case .unsafeToolPath: "The app's path can't go into a hook command safely. Move the app to another folder."
        case .toolMissing: "The hook tool is missing from this copy of the app."
        case .translocated: """
            macOS runs this copy from a temporary place, so a hook would stop working. \
            Move the app to Applications, then open it again.
            """
        case .writeFailed: "A file could not be written. settings.json is unchanged."
        }
    }
}

/// `path` with the home folder written as `~`.
func displayPath(_ path: String) -> String {
    (path as NSString).abbreviatingWithTildeInPath
}

#if DEBUG
#Preview("Sample profiles") {
    SessionsPane(setup: .sample, terminalFocus: TerminalFocus(isSample: true), alerts: nil)
        .frame(width: 760, height: 470)
}

#Preview("No profile") {
    SessionsPane(
        setup: HookSetup(
            isDev: true, home: nil, allowedFolder: nil, installer: .failure(.toolMissing), defaults: .standard,
        ),
        terminalFocus: TerminalFocus(isSample: true),
        alerts: nil,
    )
    .frame(width: 760, height: 470)
}
#endif
