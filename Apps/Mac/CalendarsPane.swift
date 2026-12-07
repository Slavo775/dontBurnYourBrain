import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The Calendars tab. Before the permission: why the app asks, and "Connect
/// calendars", the one control that asks. Refused: how to allow it in System
/// Settings. Allowed: the calendars grouped by account, each with whether it
/// counts and its workspace.
struct CalendarsPane: View {
    let calendars: CalendarConnection

    @Query(sort: \Workspace.sortOrder) private var workspaces: [Workspace]

    var body: some View {
        Form {
            switch calendars.access {
            case .notAsked:
                ConnectSection(calendars: calendars)
            case .refused:
                RefusedSection()
            case .allowed:
                if calendars.groups.isEmpty {
                    Section {
                        Text("""
                        No calendars on this Mac. \
                        Add an account in System Settings → Internet Accounts, with Calendars on.
                        """)
                    }
                }
                ForEach(calendars.groups) { group in
                    Section {
                        ForEach(group.rows) { row in
                            CalendarRowView(row: row, workspaces: workspaces, calendars: calendars)
                        }
                    } header: {
                        Text(verbatim: group.account.shownName)
                    }
                }
                Section {
                    Text("""
                    macOS fetches each account on its own schedule, which Calendar's settings set, \
                    so a change made on another device can take a few minutes to show here.
                    """)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        // Ends when the tab goes away, and with it the stream of changes.
        .task {
            do {
                try await calendars.follow()
            } catch {
                Self.log.error("The calendars could not be read: \(error.localizedDescription)")
            }
        }
        // Back from System Settings, the tab follows the new answer. A task,
        // since the reading waits and `onReceive` cannot.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                do {
                    try await calendars.reload()
                } catch {
                    Self.log.error("The calendars could not be read: \(error.localizedDescription)")
                }
            }
        }
    }

    static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
}

/// Why the app asks for the calendars, and the button that asks.
private struct ConnectSection: View {
    let calendars: CalendarConnection

    var body: some View {
        Section {
            Text("""
            Shows the meetings of the calendars you choose here, and how long you are free between them. \
            Nothing is ever written to a calendar.
            """)
            Text("macOS asks once. Nothing counts until you switch a calendar on.")
                .foregroundStyle(.secondary)
            Button("Connect calendars") {
                // A task, since a button's action cannot wait for the answer.
                Task {
                    do {
                        try await calendars.connect()
                    } catch {
                        CalendarsPane.log.error("The calendars could not be read: \(error.localizedDescription)")
                    }
                }
            }
        }
    }
}

/// How to allow the calendars once the permission was refused. The app
/// never asks again: only System Settings can change it.
private struct RefusedSection: View {
    /// Privacy & Security → Calendars in System Settings.
    private static let calendarSettings = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars",
    ) ?? URL(fileURLWithPath: "/System/Applications/System Settings.app")

    var body: some View {
        Section {
            let app = Bundle.main.displayName
            Label(
                """
                \(app) can't read your calendars. \
                Allow Full Access in System Settings → Privacy & Security → Calendars.
                """,
                systemImage: "exclamationmark.triangle",
            )
            Button("Open System Settings") {
                // Only the pane. The app never changes the setting itself.
                NSWorkspace.shared.open(Self.calendarSettings)
            }
        }
    }
}

/// One calendar: its color, its name, whether it counts, and its workspace.
private struct CalendarRowView: View {
    let row: CalendarRow
    /// Every workspace, archived ones too, to find the chosen one.
    let workspaces: [Workspace]
    let calendars: CalendarConnection

    var body: some View {
        let title = row.calendar.title.shownName
        HStack {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(verbatim: title)
            Spacer()
            Toggle("Counts", isOn: counts)
                .accessibilityLabel(Text("\(title) counts"))
            Picker("Workspace", selection: workspace) {
                Text("None").tag(UUID?.none)
                ForEach(choices) { workspace in
                    let name = workspace.name.shownName
                    (workspace.isArchived ? Text("\(name) (archived)") : Text(verbatim: name))
                        .tag(Optional(workspace.id))
                }
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel(Text("Workspace of \(title)"))
        }
    }

    private var color: Color {
        row.calendar.color.map { Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue) } ?? .secondary
    }

    /// The active workspaces, and the chosen one when it is archived.
    private var choices: [Workspace] {
        EntryEditor.workspaceChoices(
            active: workspaces.filter { !$0.isArchived },
            keeping: workspaces.first { $0.id == row.workspaceID },
        )
    }

    private var counts: Binding<Bool> {
        Binding { row.isCounted } set: { isCounted in
            save { try calendars.setCounted(isCounted, calendarID: row.id) }
        }
    }

    /// The chosen workspace, or none when it is gone from the store.
    private var workspace: Binding<UUID?> {
        Binding {
            choices.contains { $0.id == row.workspaceID } ? row.workspaceID : nil
        } set: { workspaceID in
            save { try calendars.setWorkspace(workspaceID, calendarID: row.id) }
        }
    }

    /// Runs `change`, and logs when it could not be kept. The row then shows
    /// what is kept.
    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            CalendarsPane.log.error("A calendar choice could not be saved: \(error.localizedDescription)")
        }
    }
}

/// The Calendars tab with the sample calendars, the permission standing at `access`.
@MainActor
private func calendarsPreview(_ access: CalendarAccess) -> some View {
    let container = ModelContainer.sample
    let local = ModelContainer.sampleFolders(for: container)
    return Group {
        if let container, let local {
            CalendarsPane(calendars: SampleData.calendarConnection(
                access: access, context: local.mainContext, calendar: .current,
            ))
            .modelContainer(container)
            .frame(width: 760, height: 470)
        }
    }
}

#Preview("Allowed") {
    calendarsPreview(.allowed)
}

#Preview("Not asked") {
    calendarsPreview(.notAsked)
}

#Preview("Refused") {
    calendarsPreview(.refused)
}
