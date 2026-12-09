import DontBurnCore
import SwiftUI

/// What a sheet of the Sessions tab shows.
struct SessionsSheet: Identifiable {
    enum Content {
        /// An install to confirm, and the names of every profile it affects.
        case confirm(HookInstallPlan, affected: [String])
        /// An install or uninstall that was refused, for the settings file
        /// `file`, with the lines of a stale install on record there, which
        /// run the old copy's command.
        case refused(HookInstallError, file: String, isUninstall: Bool, staleLines: String? = nil)
        /// An uninstall that was done.
        case uninstalled(HookUninstallResult, file: String)
    }

    let id = UUID()
    let content: Content

    init(_ content: Content) {
        self.content = content
    }
}

/// The confirmation before an install, a refusal with the lines to change by
/// hand, or what an uninstall left.
struct SessionsSheetView: View {
    let sheet: SessionsSheet
    let manualLines: String?
    let close: () -> Void
    let install: (HookInstallPlan) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch sheet.content {
            case let .confirm(plan, affected): confirmation(plan, affected: affected)
            case let .refused(error, file, isUninstall, staleLines):
                refusal(error, file: file, isUninstall: isUninstall, staleLines: staleLines)
            case let .uninstalled(result, file): uninstalled(result, file: file)
            }
        }
        .padding(20)
        .frame(width: 600, alignment: .leading)
    }

    @ViewBuilder
    private func confirmation(_ plan: HookInstallPlan, affected: [String]) -> some View {
        Text("Install the hook?")
            .font(.headline)
        LabeledContent("File") { Text(verbatim: displayPath(plan.settingsFile)) }
        LabeledContent("Profiles") { Text(verbatim: affected.formatted(.list(type: .and))) }
        Text("These lines change. Nothing else in the file does.")
            .foregroundStyle(.secondary)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(plan.changedLines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: "\(line.kind == .added ? "+" : "−") \(line.number)  \(line.text)")
                        .foregroundStyle(line.kind == .added ? Color.green : Color.bad)
                }
            }
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 240)
        HStack {
            Spacer()
            Button("Cancel", role: .cancel, action: close)
                .keyboardShortcut(.cancelAction)
            Button("Install") { install(plan) }
                .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder
    private func refusal(_ error: HookInstallError, file: String, isUninstall: Bool, staleLines: String?) -> some View {
        Group {
            if isUninstall {
                Text("The hook was not removed")
            } else {
                Text("The hook was not installed")
            }
        }
        .font(.headline)
        Text(error.message)
        LabeledContent("File") { Text(verbatim: displayPath(file)) }
        // A stale install's groups run the old copy's command, so those are the ones to take out.
        if error.offersManualLines, let manualLines {
            if isUninstall {
                Text("Take each group with this command out of the file by hand:")
                LinesView(text: staleLines ?? manualLines)
            } else {
                if let staleLines {
                    Text("Take each group with this command out of the file by hand:")
                    LinesView(text: staleLines)
                }
                Text("Add these entries to the file by hand:")
                LinesView(text: manualLines)
            }
        }
        HStack {
            Spacer()
            Button("OK", action: close)
                .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder
    private func uninstalled(_ result: HookUninstallResult, file: String) -> some View {
        Text("The hook is removed")
            .font(.headline)
        LabeledContent("File") { Text(verbatim: displayPath(file)) }
        if result.isIdentical {
            Text("The file is byte for byte what it was before the install.")
        } else {
            Text("The file differs from before the install. The difference was kept.")
            if !result.differingKeys.isEmpty {
                Text("Keys that differ: \(result.differingKeys.formatted(.list(type: .and)))")
            }
            if result.wasReplaced {
                Text("Another file stands at this path since the install, so another app may have written it.")
            }
            if let backup = result.keptBackup {
                Text("The backup from before the install is kept at \(displayPath(backup)).")
                    .textSelection(.enabled)
            }
        }
        HStack {
            Spacer()
            Button("OK", action: close)
                .keyboardShortcut(.defaultAction)
        }
    }
}

#Preview("Refused") {
    SessionsSheetView(
        sheet: SessionsSheet(.refused(.changedMeanwhile, file: "~/.claude-acme/settings.json", isUninstall: false)),
        manualLines: nil,
        close: {},
        install: { _ in },
    )
}
