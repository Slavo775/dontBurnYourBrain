import DontBurnCore
import SwiftData
import SwiftUI

/// The chosen project's settings. Read-only while it or its workspace is archived.
struct ProjectForm: View {
    @Bindable var project: Project
    let isWorkspaceArchived: Bool
    /// Every project of every workspace.
    let projects: [Project]
    let localContainer: ModelContainer?
    @Binding var nameFocusRequest: Project.ID?
    let save: () -> Void
    let restore: () -> Void

    @FocusState private var isNameFocused: Bool
    /// Whether the sheet that moves its own tasks into its tracker shows.
    @State private var isMovingTasks = false
    /// The trackers, or `nil` when they cannot be used, which leaves out an account's scope.
    @Environment(TrackerConnections.self) private var connections: TrackerConnections?
    @Query(sort: \TrackerAccount.displayName) private var accounts: [TrackerAccount]

    var body: some View {
        // Scrolls rather than grows: the window keeps its size, however many folders.
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if isWorkspaceArchived {
                    Label("Read-only while the workspace is archived.", systemImage: "archivebox")
                        .foregroundStyle(.secondary)
                } else if project.isArchived {
                    HStack {
                        Label("Archived", systemImage: "archivebox")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Restore", action: restore)
                    }
                }
                // The workspace form's family: muted, right-aligned labels,
                // 16 pt between columns and rows, large controls. The label
                // column is as wide as its widest label, as 130 pt does not
                // fit beside the project list.
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 16) {
                    GridRow {
                        label("Name")
                        TextField("Name", text: $project.name)
                            .labelsHidden()
                            .accessibilityLabel("Name")
                            .focused($isNameFocused)
                    }
                    GridRow {
                        label("Track time")
                        VStack(alignment: .leading, spacing: 6) {
                            // The prototype's switch is small, as in General; large is too heavy here.
                            Toggle("Track time", isOn: $project.isTimeTracked)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            Text("Its entries stay when this is off.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    GridRow {
                        label("Tracker")
                        ProjectTrackerPicker(
                            project: project, accounts: accounts, connections: connections,
                            isMovingTasks: $isMovingTasks,
                        )
                    }
                    if project.trackerAccount != nil {
                        GridRow {
                            label("Own tasks")
                            OwnTasksSwitch(project: project, isMovingTasks: $isMovingTasks)
                        }
                    }
                    if let connections, let account = TimeCopyRoster.account(for: project, among: accounts) {
                        GridRow {
                            label("Tasks app")
                            TimeCopySwitch(project: project, account: account, connections: connections)
                        }
                    }
                    GridRow {
                        label("Folders")
                        if let localContainer {
                            ProjectFolderList(project: project, projects: projects)
                                .modelContainer(localContainer)
                        } else {
                            Text("The folders could not be opened.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .controlSize(.large)
                .disabled(isWorkspaceArchived || project.isArchived)
            }
            .padding(16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: project.name) { save() }
        .onChange(of: project.isTimeTracked) { save() }
        .onChange(of: project.trackerAccount?.id) { save() }
        .onChange(of: project.trackerScope) { save() }
        .onChange(of: project.usesOwnTasks) { save() }
        .modifier(MovesTasks(project: project, connections: connections, isMoving: $isMovingTasks))
        .onChange(of: nameFocusRequest, initial: true) {
            guard nameFocusRequest == project.id else { return }
            nameFocusRequest = nil
            // A turn later, as in the workspace form: the form is being
            // swapped in, and focus set now ends on the list.
            Task { isNameFocused = true }
        }
    }

    private func label(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .foregroundStyle(.secondary)
            .gridColumnAlignment(.trailing)
    }
}
