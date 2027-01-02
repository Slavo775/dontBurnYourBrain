import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The sheet that makes a project while new ones come from the Tasks app:
/// its name, its tracker, and whether it is private there. Drawn as
/// ``TaskForm``, and the rules are ``DontBurnCore/NewProject``'s.
struct NewProjectSheet: View {
    @Bindable var project: NewProject
    /// Called with the project once it is made.
    let made: (Project) -> Void

    @FocusState private var isNameFocused: Bool

    var body: some View {
        Form {
            Group {
                TextField("Name", text: $project.name, prompt: Text("What it is called"))
                    .focused($isNameFocused)
                Picker("Tracker", selection: $project.tracker) {
                    Text("None").tag(TrackerChoice.none)
                    ForEach(project.accounts) { account in
                        Text(verbatim: account.displayName.shownName).tag(TrackerChoice.account(account.id))
                    }
                }
                if project.isMadeThere, !isThere {
                    Toggle(isOn: $project.isPrivate) {
                        Text("Private in Tasks")
                        Text("Agents in other projects don't see its tasks.")
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }
            .disabled(isMaking)
            outcome
        }
        .formSheet {
            SheetButtons(confirmTitle, isDisabled: !project.canConfirm, action: confirm)
                .disabled(isMaking)
        }
        .navigationTitle("New project")
        // One that is being made there can't be called back.
        .interactiveDismissDisabled(isMaking)
        // A turn later, as for a new workspace: the sheet is being put in place.
        .onAppear { Task { isNameFocused = true } }
    }

    /// What came of the last press, or nothing.
    @ViewBuilder private var outcome: some View {
        switch project.stage {
        case .ready:
            EmptyView()
        case .making:
            if project.isMadeThere {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Making it in the Tasks app…")
                        .foregroundStyle(Color.muted)
                }
            }
        case let .there(scope, isOpen):
            line(isOpen ? String(localized: """
            The Tasks app has a project “\(scope.name)” already, and agents in other projects see its tasks. \
            Add that one as it is, or type another name.
            """) : String(localized: """
            The Tasks app has a project “\(scope.name)” already. Add that one, or type another name.
            """), color: .warn)
        case let .taken(scope, holder):
            line(taken(scope, by: holder), color: .warn)
        case let .failed(error):
            VStack(alignment: .leading, spacing: 4) {
                line(message(for: error), color: .bad)
                if project.isMadeThere {
                    Text("To make it without the Tasks app, choose another tracker or None.")
                        .foregroundStyle(Color.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .notSaved:
            line(String(localized: "The project could not be saved."), color: .bad)
        }
    }

    private func line(_ message: String, color: Color) -> some View {
        Text(message)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .announced(message)
    }

    private func taken(_ scope: TrackerScope, by holder: Project) -> String {
        let (name, workspace) = (holder.name.shownName, holder.workspace?.name.shownName ?? "")
        return holder.isPutAway ? String(localized: """
        “\(scope.name)” in the Tasks app belongs to \(name) in \(workspace) already, which is archived. \
        Restore it, or type another name.
        """) : String(localized: """
        “\(scope.name)” in the Tasks app belongs to \(name) in \(workspace) already. Type another name.
        """)
    }

    private func message(for error: any Error) -> String {
        if case IssueTrackerError.refused = error {
            // The sentence for a refusal elsewhere talks about a link.
            return String(localized: "The Tasks app did not take this name. Type another one.")
        }
        return error.trackerMessage(for: .tasksApp)
    }

    private var isMaking: Bool {
        if case .making = project.stage {
            return true
        }
        return false
    }

    private var isThere: Bool {
        if case .there = project.stage {
            return true
        }
        return false
    }

    private var confirmTitle: LocalizedStringKey {
        switch project.stage {
        case .ready, .making, .taken: "Create"
        case .there: "Add that one"
        case .failed, .notSaved: "Try again"
        }
    }

    private func confirm() {
        // Not the view's task: once pressed, it is done.
        Task {
            if let new = await project.confirm() {
                made(new)
            } else if case let .notSaved(error) = project.stage {
                Logger.app("projects").error("Could not save a new project: \(error.localizedDescription)")
            }
        }
    }
}

#if DEBUG
#Preview("New project") {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    if let source = try? TrackerConnections.previewSource(), let context = source.0.modelContext {
        NewProjectSheet(project: TrackerConnections.sample.newProject(
            in: source.0, trackedBy: source.1, among: [source.1], context: context,
        )) { _ in }
    }
}
#endif
