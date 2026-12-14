import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The Calendars tab. Before the permission: why the app asks, and "Connect
/// calendars", the one control that asks. Refused: how to allow it in System
/// Settings. Allowed: the calendars grouped by account, each with whether it
/// counts and its workspace, and under a counted one with a workspace where
/// its meetings are logged.
struct CalendarsPane: View {
    let calendars: CalendarConnection

    @Query(sort: \Workspace.sortOrder) private var workspaces: [Workspace]
    @Environment(\.modelContext) private var context
    @Environment(TrackerConnections.self) private var trackers: TrackerConnections?
    /// The meetings issue being chosen in the sheet, or `nil`.
    @State private var picking: MeetingsPicking?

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
                        VStack(alignment: .leading, spacing: 4) {
                            Text("No calendars on this Mac.")
                            Text("Add an account in System Settings → Internet Accounts, with Calendars on.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    } footer: {
                        CalendarsFooter(hasCalendars: false)
                    }
                }
                ForEach(calendars.groups) { group in
                    Section {
                        ForEach(group.rows) { row in
                            CalendarRowView(
                                row: row, workspaces: workspaces, calendars: calendars, meetings: meetings(of: row),
                            )
                        }
                    } header: {
                        Text(verbatim: group.account.shownName)
                    } footer: {
                        // Below the last account only, as Sessions ends its profiles.
                        if group.id == calendars.groups.last?.id {
                            CalendarsFooter(hasCalendars: true)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $picking) { picking in
            MeetingsIssueSheet(picking: picking, trackers: trackers, context: context) { self.picking = nil }
        }
        // The app follows the changes while it runs. Each time the tab
        // appears, it reads afresh and asks the accounts for a fresh fetch.
        .task {
            do {
                try await calendars.reload()
                await calendars.refetch()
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

    /// The "Log meetings to" of `row`, a counted calendar whose workspace is
    /// in the store, or `nil`. A pick per month sets the month the clock is in.
    private func meetings(of row: CalendarRow) -> MeetingsIssueRow? {
        guard row.isCounted, let workspace = workspaces.first(where: { $0.id == row.workspaceID }) else { return nil }
        let now = DontBurnApp.fixedTime ?? .now
        let title = row.calendar.title.shownName
        let mode = calendars.choices.meetingsMode(ofCalendar: row.id)
        let issue = calendars.choices.meetingsIssue(ofCalendar: row.id, in: YearMonth(now, in: .current))
        return MeetingsIssueRow(calendar: title, mode: mode, issueKey: issue?.key, month: now) { mode in
            save { try calendars.setMeetingsMode(mode, calendarID: row.id) }
        } pick: {
            let projects = ProjectRoster.offered(in: workspace)
            let project = projects.first { $0.id == issue?.projectID }
            let current = issue.map {
                project?.titledIssue(key: $0.key) ?? Issue(trackerKind: nil, key: $0.key, title: "")
            }
            picking = MeetingsPicking(
                title: title, message: mode == .perMonth ? IssuePickerIntro.newMonth(now, nearest: nil) : nil,
                projects: projects, project: ProjectRoster.startingProject(among: projects, named: issue?.projectID),
                current: current,
            ) { picked, project in
                let issue = picked.map { MeetingsIssue(projectID: project?.id, key: $0.key) }
                save { try calendars.setMeetingsIssue(issue, calendarID: row.id, at: now, calendar: .current) }
            }
        }
    }

    /// Runs `change`, and logs when it could not be kept. The row then shows what is kept.
    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            Self.log.error("A calendar's meetings issue could not be saved: \(error.localizedDescription)")
        }
    }

    static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
}

/// Why the app asks for the calendars, and the button that asks.
private struct ConnectSection: View {
    let calendars: CalendarConnection

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("""
                Shows the meetings of the calendars you choose here, and how long you are free between them. \
                Nothing is ever written to a calendar.
                """)
                Text("macOS asks once. Nothing counts until you switch a calendar on.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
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
            // No warning sign: refusing is the user's choice, and nothing nags.
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Bundle.main.displayName) can't read your calendars.")
                Text("Allow Full Access in System Settings → Privacy & Security → Calendars.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Open System Settings") {
                // Only the pane. The app never changes the setting itself.
                NSWorkspace.shared.open(Self.calendarSettings)
            }
        }
    }
}

/// One calendar: its color, its name, whether it counts, and its workspace,
/// and under them where its meetings are logged.
private struct CalendarRowView: View {
    let row: CalendarRow
    /// Every workspace, archived ones too, to find the chosen one.
    let workspaces: [Workspace]
    let calendars: CalendarConnection
    /// Its "Log meetings to", or `nil` for a calendar that does not count or has no workspace.
    var meetings: MeetingsIssueRow?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            calendar
            meetings
        }
    }

    private var calendar: some View {
        let title = row.calendar.title.shownName
        return HStack {
            Circle()
                .fill(color)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(verbatim: title)
            Spacer()
            // The owner's sketch shows the bare switch, and the footer says what it
            // means. An empty title, not `labelsHidden()`, which leaves VoiceOver
            // a switch it cannot press.
            Toggle(String(), isOn: counts)
                .accessibilityLabel(Text("\(title) counts"))
            Picker(selection: workspace) {
                Text("None").tag(UUID?.none)
                ForEach(choices) { workspace in
                    let name = workspace.name.shownName
                    (workspace.isArchived ? Text("\(name) (archived)") : Text(verbatim: name))
                        .tag(Optional(workspace.id))
                }
            } label: {
                Text("Workspace of \(title)")
            }
            .labelsHidden()
            .fixedSize()
            // One column for the switches, whichever workspace each row names.
            .frame(minWidth: 120, alignment: .trailing)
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
    /// what is kept. Then reads today's meetings again, so Today and the
    /// panel follow the choice.
    private func save(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            CalendarsPane.log.error("A calendar choice could not be saved: \(error.localizedDescription)")
        }
        // A task, since a binding's setter cannot wait for the reading.
        Task {
            do {
                try await calendars.reload()
            } catch {
                CalendarsPane.log.error("The calendars could not be read: \(error.localizedDescription)")
            }
        }
    }
}

/// Under the calendars: what the switch means, while there are calendars,
/// and how old the list may be.
private struct CalendarsFooter: View {
    let hasCalendars: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if hasCalendars {
                Text("Only calendars switched on count.")
            }
            Text("""
            macOS fetches each account on its own schedule, which Calendar's settings set, \
            so a change made on another device can take a few minutes to show here.
            """)
        }
        .foregroundStyle(.secondary)
    }
}

/// The Calendars tab with the sample calendars, or with none when `isEmpty`,
/// the permission standing at `access`.
@MainActor
private func calendarsPreview(_ access: CalendarAccess, isEmpty: Bool = false) -> some View {
    let container = ModelContainer.sample
    let local = ModelContainer.sampleFolders(for: container)
    return Group {
        if let container, let local {
            CalendarsPane(calendars: isEmpty
                ? CalendarConnection(
                    permission: StandInCalendarPermission(access), reader: SampleCalendar(), context: local.mainContext,
                )
                : SampleData.calendarConnection(access: access, context: local.mainContext, calendar: .current))
                .modelContainer(container)
                .frame(width: 760, height: 470)
        }
    }
}

#Preview("Allowed") {
    calendarsPreview(.allowed)
}

#Preview("Allowed, no calendars") {
    calendarsPreview(.allowed, isEmpty: true)
}

#Preview("Not asked") {
    calendarsPreview(.notAsked)
}

#Preview("Refused") {
    calendarsPreview(.refused)
}
