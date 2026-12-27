import AppKit
import DontBurnCore
import os
import SwiftData
import SwiftUI

// Choosing where a calendar's meetings are logged: in Settings, Calendars, and
// in the new-month prompt, a sheet in the window and the issue page in the
// panels. The rules are ``DontBurnCore/CalendarChoices``' and
// ``DontBurnCore/CalendarConnection``'s. A log names the error alone, never a
// meeting's title or an issue.

/// A meetings issue being chosen in the issue picker: a calendar's in
/// Settings, a month's in the new-month prompt, or one meeting's in the
/// form "Add as meeting".
struct MeetingsPicking: Identifiable {
    let id = UUID()
    /// The calendar's name, which the picker's title says.
    let title: String
    /// The sentence above the projects, or `nil`.
    let message: Text?
    /// The projects of the calendar's workspace.
    let projects: [Project]
    /// The project chosen when it opens.
    let project: Project?
    /// The issue it has, or `nil`.
    let current: Issue?
    /// Takes the issue picked, or `nil` to take it off, with the project
    /// chosen. An issue is picked only with a project chosen, so a key that
    /// a meeting would never be logged to is never kept.
    let take: (Issue?, Project?) -> Void
}

@MainActor
extension MeetingsPicking {
    /// Logs `meeting` in the workspace `workspaceID` through `log` at once
    /// and returns `nil`, or logs nothing and returns the new-month prompt
    /// to show first, see ``DontBurnCore/CalendarConnection/log(_:in:calendar:by:)``.
    /// Without calendars it logs at once with no issue. To log is to open
    /// the form "Add as meeting", or the panel's one click.
    static func logging(
        _ meeting: CalendarEvent, in workspaceID: UUID?, calendars: CalendarConnection?, context: ModelContext?,
        by log: @escaping (MeetingsIssue?) -> Void,
    ) -> Self? {
        guard let calendars else {
            log(nil)
            return nil
        }
        return calendars.log(meeting, in: workspaceID, calendar: .current, by: log).map { prompt in
            Self(prompt, calendars: calendars, context: context, log: log)
        }
    }

    /// The new-month prompt `prompt` of one of `calendars`, offering the
    /// projects of its workspace in the store of `context`, the nearest
    /// month's chosen first. A pick keeps the month's issue, then logs
    /// through `log`.
    init(
        _ prompt: MeetingsMonthPrompt, calendars: CalendarConnection, context: ModelContext?,
        log: @escaping (MeetingsIssue?) -> Void,
    ) {
        let calendar = Calendar.current
        let workspaceID = prompt.workspaceID
        // A workspace that cannot be read offers no project, so failing is
        // fine here: the prompt still takes a typed key.
        let workspace = try? context?.fetch(FetchDescriptor<Workspace>(predicate: #Predicate { $0.id == workspaceID }))
            .first
        let projects = workspace.map(ProjectRoster.offered(in:)) ?? []
        self.init(
            title: calendars.groups.lazy.flatMap(\.rows).first { $0.id == prompt.calendarID }?.calendar.title
                .shownName ?? "",
            message: IssuePickerIntro.newMonth(
                prompt.month.start(in: calendar),
                nearest: prompt.nearest.map { (key: $0.issue.key, month: $0.month.start(in: calendar)) },
            ),
            projects: projects,
            project: ProjectRoster.startingProject(among: projects, named: prompt.nearest?.issue.projectID),
            current: nil,
        ) { issue, project in
            guard let issue else { return }
            do {
                // As picked, so the form after it shows the title too. Only the key is kept for the month.
                try calendars.pick(MeetingsIssue(projectID: project?.id, picked: issue), on: prompt, then: log)
            } catch {
                Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "calendars")
                    .error("Could not keep a month's meetings issue: \(error.localizedDescription)")
            }
        }
    }
}

/// The meetings issue's picker in a sheet, as Time review's "Choose an
/// issue": the picker with its intro, whose project pop-up makes the picker
/// afresh for that project's tracker and recent issues. Return and Escape go
/// through the picker's keys.
struct MeetingsIssueSheet: View {
    let picking: MeetingsPicking
    let trackers: TrackerConnections?
    let context: ModelContext
    let close: () -> Void

    @State private var project: Project?
    @State private var picker: IssuePicker

    init(picking: MeetingsPicking, trackers: TrackerConnections?, context: ModelContext, close: @escaping () -> Void) {
        self.picking = picking
        self.trackers = trackers
        self.context = context
        self.close = close
        _project = State(initialValue: picking.project)
        _picker = State(initialValue: Self.picker(picking, project: picking.project, trackers: trackers, in: context))
    }

    var body: some View {
        IssuePickerView(
            picker: picker, close: closeSheet, take: take, isForSession: false,
            intro: IssuePickerIntro(message: picking.message, projects: picking.projects, project: projectChoice),
        )
        .issuePickerKeys(picker, close: closeSheet, take: take)
        // A new picker is a new page, so its keys and its loading start afresh.
        .id(ObjectIdentifier(picker))
        .padding(22)
        .frame(width: 440, height: 420)
    }

    private var projectChoice: Binding<Project?> {
        Binding { project } set: { project in
            self.project = project
            picker = Self.picker(picking, project: project, trackers: trackers, in: context)
        }
    }

    private func closeSheet() {
        close()
    }

    /// Does what `row` of the picker offers: opens the current issue's
    /// address, or takes the chosen issue or none, and closes.
    private func take(_ row: IssuePicker.Row) {
        switch row {
        case let .open(_, address):
            // Only an `https` address, and only because the owner asked.
            NSWorkspace.shared.open(address)
        case .takeOff:
            close()
            picking.take(nil, project)
        case let .use(issue), let .issue(issue):
            close()
            picking.take(issue, project)
        case .heading, .loading, .failed, .noMatch, .noIssues, .newTask, .step:
            break
        }
    }

    /// The picker of `picking` for `project`: its tracker, through
    /// `trackers` and the store of `context`, and its recent issues. With no
    /// project it offers no issue, only to take the current one off.
    private static func picker(
        _ picking: MeetingsPicking, project: Project?, trackers: TrackerConnections?, in context: ModelContext,
    ) -> IssuePicker {
        let tracker = project?.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project?.trackerScope, in: context)
        }
        return IssuePicker(
            title: picking.title, current: picking.current, earlier: project?.recentIssues() ?? [], tracker: tracker,
            clock: ContinuousClock(), offersIssues: project != nil,
        )
    }
}

extension SessionColumn {
    /// An issue picker for the meetings issue of `picking` in `project`,
    /// for the panels: with the project's tracker and its recent issues.
    /// With no project it offers no issue, as the sheet's.
    func meetingsIssuePicker(_ picking: MeetingsPicking, project: Project?) -> IssuePicker {
        let tracker = project?.trackerAccount.flatMap { account in
            trackers?.pickerTracker(for: account, scope: project?.trackerScope)
        }
        return IssuePicker(
            title: picking.title, current: picking.current, earlier: project?.recentIssues() ?? [], tracker: tracker,
            clock: ContinuousClock(), offersIssues: project != nil,
        )
    }
}

#Preview {
    if let container = ModelContainer.sample {
        let projects = ((try? container.mainContext.fetch(FetchDescriptor<Workspace>(
            sortBy: [SortDescriptor(\.sortOrder)],
        ))) ?? []).first.map(ProjectRoster.offered(in:)) ?? []
        let now = Date(timeIntervalSince1970: 1_768_466_490)
        MeetingsIssueSheet(
            picking: MeetingsPicking(
                title: "Acme team", message: IssuePickerIntro.newMonth(now, nearest: nil), projects: projects,
                project: projects.first, current: nil,
            ) { _, _ in },
            trackers: .sample, context: container.mainContext,
        ) {}
    }
}
