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
    @Query(sort: \TrackerAccount.displayName) private var accounts: [TrackerAccount]
    /// The trackers, or `nil` when they cannot be used.
    @Environment(TrackerConnections.self) private var connections: TrackerConnections?

    @State private var selection: Project.ID?
    @State private var showsArchived = true
    @State private var archiveCandidate: Project?
    /// The project whose name field takes the focus next, set on create.
    @State private var nameFocusRequest: Project.ID?
    @State private var changes = SettingsChanges("projects")
    /// The sheet that adds projects from the Tasks app, while it shows.
    @State private var choice: ProjectsToAdd?
    /// The sheet that makes a project there too, while it shows.
    @State private var newProject: NewProject?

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
                NoProjectsView(canCreate: !workspace.isArchived, create: create, addFromSource: addFromSource)
            } else {
                // The workspace list's pattern in a smaller, bordered box
                // under the switch: list, divider, form.
                let box = RoundedRectangle(cornerRadius: 10)
                SettingsList(width: 160) {
                    list
                } bar: {
                    addButton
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
        // What was renamed in the Tasks app reads so here.
        .task { await connections?.followNames(in: context) }
        .sheet(item: $choice) { choice in
            AddProjectsSheet(choice: choice, close: finishAdding)
        }
        .sheet(item: $newProject) { new in
            NewProjectSheet(project: new) { project in
                newProject = nil
                selection = project.id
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

    /// What adds projects from the Tasks app, or `nil` while that is not
    /// connected or not on this Mac, and then the page is as without it.
    private var addFromSource: (() -> Void)? {
        guard let connections, let source = connections.projectSource(among: accounts) else { return nil }
        return { choice = connections.projectsToAdd(from: source, startingIn: workspace, in: context) }
    }

    @ViewBuilder private var addButton: some View {
        if let addFromSource {
            Menu {
                Button("New project…", action: create)
                Button("Add from Tasks…", action: addFromSource)
            } label: {
                // A label with the text, as in the list of trackers: the menu takes its accessibility title from it.
                Label("Add a project", systemImage: "plus")
                    .labelStyle(.iconOnly)
                    .listBarIcon()
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
        } else {
            ListBarButton(.add, "Add a project", action: create)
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

    /// Asks for the new project in a sheet while it can be made in the Tasks
    /// app too, and makes it at once otherwise.
    private func create() {
        if let connections, let source = connections.projectSource(among: accounts) {
            newProject = connections.newProject(in: workspace, trackedBy: source, among: accounts, context: context)
            return
        }
        changes.perform("create a project") {
            let project = try roster.create(baseName: String(localized: "New project"), in: workspace)
            selection = project.id
            nameFocusRequest = project.id
        }
    }

    /// Closes the sheet, and shows the first of the projects it `added` that is on this page.
    private func finishAdding(_ added: [Project]) {
        choice = nil
        guard !added.isEmpty else { return }
        if let first = added.first(where: { $0.workspace?.id == workspace.id }) {
            selection = first.id
        }
        AccessibilityNotification.Announcement(String(localized: "\(added.count) projects added.")).post()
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
/// create the first unless the workspace is archived. With a tracker that
/// holds the owner's projects, they can come from there too.
private struct NoProjectsView: View {
    let canCreate: Bool
    let create: () -> Void
    /// Adds projects from the Tasks app, or `nil` without it.
    let addFromSource: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Text("This workspace has no projects.")
                .foregroundStyle(.secondary)
            if canCreate {
                if let addFromSource {
                    Button("New project…", action: create)
                    Button("Add from Tasks…", action: addFromSource)
                } else {
                    Button("Create a project", action: create)
                }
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
