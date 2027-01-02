import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The sheet that brings projects of the Tasks app here, each into the
/// workspace he chooses. It follows ``TimeCopySheet``, and the rules are
/// ``DontBurnCore/ProjectsToAdd``'s.
struct AddProjectsSheet: View {
    let choice: ProjectsToAdd
    /// Closes the sheet, with the projects it made, or none.
    let close: ([Project]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add projects from the Tasks app")
                .font(.headline)
            switch choice.stage {
            case .loading:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading…")
                        .foregroundStyle(Color.muted)
                }
                buttons("Cancel") { EmptyView() }
            case .ready where choice.rows.isEmpty:
                Text(choice.hasNoneThere
                    ? "The Tasks app has no projects yet." : "Every project of the Tasks app is here already.")
                    .fixedSize(horizontal: false, vertical: true)
                ArchivedHere(projects: choice.archived)
                buttons("Close") { EmptyView() }
            case .ready:
                ready
            case let .failed(error):
                let message = error.trackerMessage(for: .tasksApp)
                Text(message)
                    .foregroundStyle(Color.bad)
                    .fixedSize(horizontal: false, vertical: true)
                    .announced(message)
                buttons("Cancel") {
                    Button("Try again", action: press)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 460, alignment: .leading)
        .task { await choice.load() }
    }

    @ViewBuilder private var ready: some View {
        Text("Tick those to use here and choose the workspace of each. Nothing changes in the Tasks app.")
            .foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
        ScrollView {
            VStack(spacing: 0) {
                @Bindable var choice = choice
                ForEach($choice.rows) { $row in
                    ProjectToAddRow(
                        row: $row, workspaces: choice.workspaces, sameName: choice.workspaceWithSameName(as: row),
                        isLast: row.id == choice.rows.last?.id,
                    )
                }
            }
        }
        // Seven rows. More of them scroll.
        .frame(maxHeight: 252)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.sunken, in: .rect(cornerRadius: 8))
        ArchivedHere(projects: choice.archived)
        if choice.saveError != nil {
            let message = String(localized: "The projects could not be added.")
            ErrorLine(message)
                .announced(message)
        }
        buttons("Cancel") {
            Button(choice.chosenCount == 0 ? "Add" : "Add \(choice.chosenCount) projects", action: press)
                .keyboardShortcut(.defaultAction)
                .disabled(choice.chosenCount == 0)
        }
    }

    /// The default button: reads what it does when it is pressed, as Return may keep an older action.
    private func press() {
        if case .failed = choice.stage {
            // Of a button, which has no task of its own.
            Task { await choice.load() }
        } else if let added = choice.add() {
            close(added)
        } else if let error = choice.saveError {
            Logger.app("projects").error("Could not add projects: \(error.localizedDescription)")
        }
    }

    /// `cancel`, which closes the sheet, and what `action` holds after it.
    private func buttons(_ cancel: LocalizedStringKey, @ViewBuilder _ action: () -> some View) -> some View {
        HStack {
            Spacer()
            Button(cancel, role: .cancel) { close([]) }
                .keyboardShortcut(.cancelAction)
            action()
        }
        .padding(.top, 4)
    }
}

/// A project of the Tasks app to tick, with the workspace it goes to, and a
/// note when that has another project of the same name.
private struct ProjectToAddRow: View {
    @Binding var row: ProjectsToAdd.Row
    let workspaces: [Workspace]
    /// The chosen workspace, when it has a project of that name.
    let sameName: Workspace?
    let isLast: Bool

    var body: some View {
        HStack(spacing: 12) {
            Toggle(isOn: $row.isChosen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.name)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(row.name)
                    if let sameName {
                        Text("\(sameName.name.shownName) already has a project of this name.")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.warn)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: 0)
            Picker(selection: $row.workspaceID) {
                ForEach(workspaces) { workspace in
                    Text(verbatim: workspace.name.shownName).tag(workspace.id)
                }
            } label: {
                Text("Workspace of \(row.name)")
            }
            .labelsHidden()
            .buttonSizing(.fitted)
            .frame(width: 150, alignment: .trailing)
            .disabled(!row.isChosen)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, sameName == nil ? 0 : 6)
        .frame(minHeight: 36)
        .overlay(alignment: .bottom) {
            if !isLast {
                Color.line.frame(height: 1)
            }
        }
    }
}

/// Where the projects are that he may look for in vain, as they are here and
/// archived, or nothing without any.
private struct ArchivedHere: View {
    let projects: [Project]

    var body: some View {
        Group {
            if projects.count > 1 {
                Text("\(projects.count) more are here already, archived. Restore them in their workspaces.")
            } else if let project = projects.first {
                Text("""
                “\(project.name.shownName)” is here already, archived in \(project.workspace?.name.shownName ?? "").
                """)
            }
        }
        .foregroundStyle(Color.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Has VoiceOver say `message`, which the view shows, when it appears and when it changes.
    func announced(_ message: String) -> some View {
        onChange(of: message, initial: true) {
            AccessibilityNotification.Announcement(message).post()
        }
    }
}

#if DEBUG
#Preview("Add from Tasks") {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    if let source = try? TrackerConnections.previewSource(), let context = source.0.modelContext {
        AddProjectsSheet(
            choice: TrackerConnections.sample.projectsToAdd(from: source.1, startingIn: source.0, in: context),
        ) { _ in }
    }
}

extension TrackerConnections {
    /// The sample's first workspace, and the sample Tasks app connected beside it.
    static func previewSource() throws -> (Workspace, TrackerAccount)? {
        guard let context = ModelContainer.sample?.mainContext,
              let workspace = try WorkspaceRoster(context: context).activeWorkspaces().first
        else { return nil }
        return try (workspace, sample.roster(context).connectTasksApp(at: SampleData.tasksAppAddress, scopes: []))
    }
}
#endif
