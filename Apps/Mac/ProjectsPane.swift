import DontBurnCore
import SwiftData
import SwiftUI

/// Which page the Workspaces pane shows for the chosen workspace.
enum WorkspacePage: Hashable {
    case workspace
    case projects
}

/// The chosen workspace's side of the Workspaces pane: a Workspace | Projects
/// switch on top, and the page it picks below.
struct WorkspaceDetail<WorkspacePageView: View, ProjectsPageView: View>: View {
    @Binding var page: WorkspacePage
    let workspace: WorkspacePageView
    let projects: ProjectsPageView

    init(
        page: Binding<WorkspacePage>,
        @ViewBuilder workspace: () -> WorkspacePageView,
        @ViewBuilder projects: () -> ProjectsPageView,
    ) {
        _page = page
        self.workspace = workspace()
        self.projects = projects()
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Page", selection: $page) {
                Text("Workspace").tag(WorkspacePage.workspace)
                Text("Projects").tag(WorkspacePage.projects)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 12)
            switch page {
            case .workspace: workspace
            case .projects: projects
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The Projects page of a workspace: its project list on the left, the chosen
/// project on the right. Read-only while the workspace is archived.
struct ProjectsPane: View {
    let workspace: Workspace
    /// The open local store, or `nil` when it could not be opened.
    let localContainer: ModelContainer?

    @Environment(\.modelContext) private var context
    /// Every project of every workspace: a folder is checked against all of them.
    @Query(sort: \Project.sortOrder) private var projects: [Project]

    @State private var selection: Project.ID?
    @State private var showsArchived = true
    @State private var archiveCandidate: Project?
    /// The project whose name field takes the focus next, set on create.
    @State private var nameFocusRequest: Project.ID?
    @State private var changes = SettingsChanges("projects")

    private var roster: ProjectRoster {
        ProjectRoster(context: context)
    }

    private var active: [Project] {
        ProjectRoster.active(projects, in: workspace)
    }

    private var archived: [Project] {
        ProjectRoster.archived(projects, in: workspace)
    }

    private var selected: Project? {
        (active + archived).first { $0.id == selection }
    }

    private var archiveCandidateName: String {
        guard let archiveCandidate else { return "" }
        return archiveCandidate.name.shownName
    }

    var body: some View {
        Group {
            if active.isEmpty, archived.isEmpty {
                NoProjectsView(canCreate: !workspace.isArchived, create: create)
            } else {
                // The workspace list's pattern in a smaller, bordered box
                // under the switch: list, divider, form.
                let box = RoundedRectangle(cornerRadius: 10)
                SettingsList(width: 160) {
                    list
                } bar: {
                    ListBarButton(.add, "Add a project", action: create)
                        .disabled(workspace.isArchived)
                    ListBarButton(.remove, "Archive this project") { archiveCandidate = selected }
                        .disabled(workspace.isArchived || (selected.map(\.isArchived) ?? true))
                } detail: {
                    detail
                }
                .clipShape(box)
                .overlay { box.strokeBorder(.separator) }
                .padding(.top, 12)
                .padding([.horizontal, .bottom], 20)
            }
        }
        .saysWhatFailed(changes)
        .onAppear {
            if selection == nil {
                selection = active.first?.id ?? archived.first?.id
            }
        }
        .confirmationDialog(
            "Archive “\(archiveCandidateName)”?",
            isPresented: $archiveCandidate.isPresent,
            presenting: archiveCandidate,
        ) { project in
            Button("Archive") { archive(project) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its history and its folders stay. You can restore it from the Archived list.")
        }
    }

    private var list: some View {
        List(selection: $selection) {
            Section {
                ForEach(active) { project in
                    ProjectRow(project: project)
                        .moveDisabled(workspace.isArchived)
                }
                .onMove(perform: move)
            }
            if !archived.isEmpty {
                Section("Archived", isExpanded: $showsArchived) {
                    ForEach(archived) { project in
                        ProjectRow(project: project)
                            .opacity(0.5)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let selected {
            ProjectForm(
                project: selected,
                isWorkspaceArchived: workspace.isArchived,
                projects: projects,
                localContainer: localContainer,
                nameFocusRequest: $nameFocusRequest,
                save: save,
                restore: { restore(selected) },
            )
            .id(selected.id)
        } else {
            Text("Choose a project")
                .foregroundStyle(.secondary)
        }
    }

    private func create() {
        changes.perform("create a project") {
            let project = try roster.create(baseName: String(localized: "New project"), in: workspace)
            selection = project.id
            nameFocusRequest = project.id
        }
    }

    private func move(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        changes.perform("move a project") {
            try roster.move(in: workspace, fromOffsets: offsets, toOffset: destination)
        }
    }

    private func archive(_ project: Project) {
        let index = active.firstIndex { $0.id == project.id } ?? 0
        changes.perform("archive a project") {
            try roster.archive(project)
            let rest = active.filter { $0.id != project.id }
            selection = rest.isEmpty ? project.id : rest[min(index, rest.count - 1)].id
        }
    }

    private func restore(_ project: Project) {
        changes.perform("restore a project") {
            try roster.restore(project)
            selection = project.id
        }
    }

    private func save() {
        changes.perform("save a project") {
            try context.save()
        }
    }
}

/// One project in the list: its name.
private struct ProjectRow: View {
    let project: Project

    var body: some View {
        Text(verbatim: project.name.shownName)
    }
}

/// The Projects page of a workspace that has none: one line, and a way to
/// create the first unless the workspace is archived.
private struct NoProjectsView: View {
    let canCreate: Bool
    let create: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("This workspace has no projects.")
                .foregroundStyle(.secondary)
            if canCreate {
                Button("Create a project", action: create)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
/// The Projects page of the sample Acme, with the sample folders or without a local store.
@MainActor
private func projectsPreview(withLocalStore: Bool) -> some View {
    let container = ModelContainer.sample
    let acme = try? container?.mainContext.fetch(FetchDescriptor<Workspace>(
        predicate: #Predicate { $0.name == "Acme" },
    )).first
    return Group {
        if let container, let acme {
            ProjectsPane(workspace: acme, localContainer: withLocalStore ? .sampleFolders(for: container) : nil)
                .modelContainer(container)
                .environment(TrackerConnections.sample)
                .frame(width: 539, height: 420)
        }
    }
}

#Preview("Sample data") {
    projectsPreview(withLocalStore: true)
}

#Preview("No local store") {
    projectsPreview(withLocalStore: false)
}
#endif
