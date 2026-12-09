import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The Workspaces tab: the list on the left, the chosen workspace on the right,
/// its settings or its projects.
struct WorkspacesPane: View {
    /// The open local store, or `nil` when it could not be opened.
    let localContainer: ModelContainer?

    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Workspace> { !$0.isArchived }, sort: \Workspace.sortOrder)
    private var active: [Workspace]
    @Query(filter: #Predicate<Workspace> { $0.isArchived }, sort: \Workspace.name)
    private var archived: [Workspace]

    @State private var selection: Workspace.ID?
    @State private var page = WorkspacePage.workspace
    @State private var showsArchived = true
    @State private var archiveCandidate: Workspace?
    /// The workspace whose name field takes the focus next, set on create.
    @State private var nameFocusRequest: Workspace.ID?

    private var roster: WorkspaceRoster {
        WorkspaceRoster(context: context)
    }

    private var selected: Workspace? {
        (active + archived).first { $0.id == selection }
    }

    private var archiveCandidateName: String {
        guard let archiveCandidate else { return "" }
        return archiveCandidate.name.shownName
    }

    var body: some View {
        Group {
            if active.isEmpty {
                NoWorkspacesView(archived: archived, create: create, restore: restore)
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
                selection = active.first?.id
            }
        }
        .confirmationDialog(
            "Archive “\(archiveCandidateName)”?",
            isPresented: Binding { archiveCandidate != nil } set: { _ in archiveCandidate = nil },
            presenting: archiveCandidate,
        ) { workspace in
            Button("Archive") { archive(workspace) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It leaves every menu, and its history stays. You can restore it from the Archived list.")
        }
    }

    private var list: some View {
        List(selection: $selection) {
            Section {
                ForEach(active) { workspace in
                    WorkspaceRow(workspace: workspace)
                }
                .onMove(perform: move)
            }
            if !archived.isEmpty {
                Section("Archived", isExpanded: $showsArchived) {
                    ForEach(archived) { workspace in
                        WorkspaceRow(workspace: workspace)
                            .opacity(0.5)
                    }
                }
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

    /// + and − under the list.
    private var bar: some View {
        HStack(spacing: 0) {
            Button(action: create) {
                Image(systemName: "plus")
                    .frame(width: 30, height: 26)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Add a workspace")
            Button {
                archiveCandidate = selected
            } label: {
                Image(systemName: "minus")
                    .frame(width: 30, height: 26)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Archive this workspace")
            .disabled(selected.map(\.isArchived) ?? true)
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var detail: some View {
        if let selected {
            WorkspaceDetail(page: $page) {
                WorkspaceForm(
                    workspace: selected,
                    quickStartKey: active.firstIndex { $0.id == selected.id }
                        .flatMap(WorkspaceRoster.quickStartKey(at:)),
                    nameFocusRequest: $nameFocusRequest,
                    save: save,
                    restore: { restore(selected) },
                )
            } projects: {
                ProjectsPane(workspace: selected, localContainer: localContainer)
            }
            .id(selected.id)
        } else {
            Text("Choose a workspace")
                .foregroundStyle(.secondary)
        }
    }

    private func create() {
        perform("create a workspace") {
            let workspace = try roster.create(baseName: String(localized: "New workspace"))
            selection = workspace.id
            // Its name field is on the Workspace page.
            page = .workspace
            nameFocusRequest = workspace.id
        }
    }

    private func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        perform("move a workspace") {
            try roster.move(fromOffsets: offsets, toOffset: destination)
        }
    }

    private func archive(_ workspace: Workspace) {
        let index = active.firstIndex { $0.id == workspace.id } ?? 0
        perform("archive a workspace") {
            try roster.archive(workspace)
            let rest = active.filter { $0.id != workspace.id }
            selection = rest.isEmpty ? nil : rest[min(index, rest.count - 1)].id
        }
    }

    private func restore(_ workspace: Workspace) {
        perform("restore a workspace") {
            try roster.restore(workspace)
            selection = workspace.id
        }
    }

    private func save() {
        perform("save a workspace") {
            try context.save()
        }
    }

    private func perform(_ action: String, _ body: () throws -> Void) {
        do {
            try body()
        } catch {
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "workspaces")
                .error("Could not \(action): \(error.localizedDescription)")
        }
    }
}

/// One workspace in the list: its color and its name.
private struct WorkspaceRow: View {
    let workspace: Workspace

    var body: some View {
        Label {
            Text(verbatim: workspace.name.shownName)
        } icon: {
            Circle()
                .fill(workspace.color.color)
                .frame(width: 10, height: 10)
        }
    }
}

/// The pane when no workspace is active: an offer to create the first one,
/// and the archived ones, if any, with a way to restore each.
private struct NoWorkspacesView: View {
    let archived: [Workspace]
    let create: () -> Void
    let restore: (Workspace) -> Void

    var body: some View {
        VStack {
            ContentUnavailableView {
                Label("No workspaces yet", systemImage: "square.grid.2x2")
            } description: {
                Text("A workspace is one area of work, such as one client.")
            } actions: {
                Button("Create a workspace", action: create)
                    .buttonStyle(.borderedProminent)
            }
            if !archived.isEmpty {
                Form {
                    Section("Archived") {
                        ForEach(archived) { workspace in
                            LabeledContent {
                                Button("Restore") { restore(workspace) }
                            } label: {
                                WorkspaceRow(workspace: workspace)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(maxHeight: 220)
            }
        }
    }
}

#Preview("Sample data") {
    if let container = ModelContainer.sample {
        WorkspacesPane(localContainer: .sampleFolders(for: container))
            .modelContainer(container)
            .environment(TrackerConnections.sample)
            .frame(width: 760, height: 470)
    }
}

#Preview("No workspaces") {
    // A preview without a store simply shows nothing.
    if let container = try? ModelStore.inMemory() {
        WorkspacesPane(localContainer: nil)
            .modelContainer(container)
            .frame(width: 760, height: 470)
    }
}
