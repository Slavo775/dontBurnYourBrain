import DontBurnCore
import os
import SwiftData
import SwiftUI

/// The short form "Add as meeting" opens on a meeting that is over, a sheet
/// in the window drawn as the entry sheet: "Add as meeting" over one group of
/// the meeting's workspace, its day when it is not today, and its time, its
/// issue with "Another issue…", which
/// opens the block's issue picker, and its note, the meeting's title from the
/// calendar, which goes to the tracker as the worklog's comment. Add, the
/// default button, adds it, so an ordinary meeting is one key, Return, and
/// Escape cancels. While the note cannot be added, Add is disabled and a
/// muted line says why. With no tracker that keeps time there is no Issue row.
///
/// Plain values and closures, so the rules stay in DontBurnCore. The note
/// is bound, so it outlasts the picker shown in the form's place, see
/// ``MeetingFormSheet``.
struct MeetingForm: View {
    let meeting: CalendarEvent
    /// The day named before the meeting's time, or `nil` on today, see
    /// ``DontBurnCore/CalendarEvent/shownDay(at:in:)``.
    var day: Date?
    /// The workspace it is added in, or `nil` for none.
    let workspace: Workspace?
    /// The note, which a meeting needs, see ``DontBurnCore/Swift/String/isMeetingNote``.
    @Binding var note: String
    /// The issue it opens with, or `nil` for none.
    let issue: Issue?
    /// Whether the Issue row shows: the meeting is logged to a tracker that keeps time.
    var showsIssue = true
    /// Opens the block's issue picker.
    var anotherIssue: () -> Void = {}
    /// Adds the meeting with the note.
    let add: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    /// Whether the note has the focus, which it takes each time the form
    /// shows, with its text selected, also after the new-month prompt and
    /// after the issue picker.
    @FocusState private var isNoteFocused: Bool

    var body: some View {
        let canAdd = note.isMeetingNote
        Form {
            Section {
                meetingRow
                if showsIssue {
                    issueRow
                }
                // A prompt, as the entry sheet's, so the field shows while empty.
                TextField("Note", text: $note, prompt: Text("Add a note"))
                    .focused($isNoteFocused)
                    // When the field itself appears, a turn later, as the issue picker's
                    // field: the form's rows come after the form, and back from the
                    // picker a focus asked for before the field exists is lost.
                    .onAppear { Task { isNoteFocused = true } }
                if !canAdd {
                    Text("A meeting needs a note.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.muted)
                }
            } header: {
                Text("Add as meeting")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .formStyle(.grouped)
        // An inset rather than a row under the form, as the entry sheet's, so
        // the form's background runs on under the buttons, with no seam in dark.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Add") {
                    add(note)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canAdd)
            }
            .padding()
        }
        .frame(width: 440)
    }

    /// The workspace, the meeting's day when it is not today, and its time,
    /// on one line. A row of its own, as the Issue row, since `LabeledContent`
    /// gives its content only about half the row and cut the day and time.
    /// Only the workspace's name gives way, cut at its end.
    private var meetingRow: some View {
        HStack(spacing: 10) {
            Text("Meeting")
                .fixedSize()
            Spacer(minLength: 0)
            if let workspace {
                WorkspaceName(workspace: workspace)
            }
            if let day {
                Text(verbatim: day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .fixedSize()
            }
            Text(verbatim: timeRange(meeting.start, meeting.end))
                .monospacedDigit()
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Meeting")
        .accessibilityValue(spokenMeeting)
    }

    /// "Acme on Sunday 11 January from 9:30 to 10:00", without the day on
    /// today and without the workspace when there is none.
    private var spokenMeeting: Text {
        let from = timeOfDay(meeting.start), until = timeOfDay(meeting.end)
        let name = workspace?.name.shownName
        guard let day = day?.formatted(.dateTime.weekday(.wide).day().month(.wide)) else {
            return name.map { Text("\($0) from \(from) to \(until)") } ?? Text("From \(from) to \(until)")
        }
        return name.map { Text("\($0) on \(day) from \(from) to \(until)") }
            ?? Text("On \(day) from \(from) to \(until)")
    }

    /// The issue, cut at the end, and a push button that opens the picker:
    /// "Another issue…", or "Choose an issue…" while it has none. A row of
    /// its own, since `LabeledContent` puts "Issue" on a line above a title
    /// too long to fit beside it.
    private var issueRow: some View {
        HStack(spacing: 8) {
            // The issue's text says "Issue" to VoiceOver, so the label does only without one.
            Text("Issue")
                .accessibilityHidden(issue != nil)
            Spacer(minLength: 0)
            if let issue {
                Text(verbatim: issue.title.isEmpty ? issue.key : "\(issue.key)  \(issue.title)")
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityLabel("Issue")
                    .accessibilityValue(Text(verbatim: issue.key))
            }
            // A push button, since a borderless one reads as the issue's text beside it.
            Button(action: anotherIssue) {
                issue == nil ? Text("Choose an issue…") : Text("Another issue…")
            }
        }
    }
}

/// The moment the previews show: 15 January 2026, 10:01:30 UTC.
private let previewNow = Date(timeIntervalSince1970: 1_768_471_290)

/// The form of the sample "Acme weekly", from 9:30 to 10:00 on `day`, the
/// day of ``previewNow`` unless given, for the previews.
@MainActor
private func sampleForm(
    note: String = "Acme weekly", issue: Issue?, showsIssue: Bool = true, day: Date = previewNow,
) -> MeetingForm? {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    guard let container = ModelContainer.sample,
          let acme = try? container.mainContext.fetch(FetchDescriptor<Workspace>(
              sortBy: [SortDescriptor(\.sortOrder)],
          )).first,
          let meeting = SampleData.meetings(on: day, in: .current).first
    else { return nil }
    return MeetingForm(
        meeting: meeting, day: meeting.shownDay(at: previewNow, in: .current), workspace: acme,
        note: .constant(note), issue: issue, showsIssue: showsIssue,
    ) { _ in }
}

/// The issue a calendar of Acme logs its meetings to, for the previews.
private let meetingsIssue = Issue(trackerKind: .jira, key: "ACM-100", title: "Meetings")

#Preview("With an issue") {
    sampleForm(issue: meetingsIssue)
}

#Preview("No issue") {
    sampleForm(issue: nil)
}

#Preview("Long issue") {
    sampleForm(issue: Issue(
        trackerKind: .jira, key: "ACM-447", title: "Refunds show the payment date, not the refund date",
    ))
}

#Preview("Blank note") {
    sampleForm(note: "", issue: meetingsIssue)
}

#Preview("No tracker") {
    sampleForm(issue: nil, showsIssue: false)
}

#Preview("Another day") {
    sampleForm(issue: meetingsIssue, day: previewNow.addingTimeInterval(-24 * 60 * 60))
}

/// What "Add as meeting" asks about in its form: the meeting, the workspace
/// it is added in, and the issue the form opens with, as the day view and
/// Accept in Proposed ask it.
struct MeetingAdding: Identifiable {
    let id = UUID()
    let meeting: CalendarEvent
    /// The day the form names before its time, or `nil` on today.
    let day: Date?
    /// The workspace its entries go to.
    let workspaceID: UUID
    /// The same workspace, or `nil` when it is gone.
    let workspace: Workspace?
    /// The issue the form opens with, or `nil` for none.
    let issue: MeetingsLink?
    /// Whether the form shows its Issue row: a project of the workspace has
    /// a tracker that keeps time, as Time review decides.
    let showsIssue: Bool
}

@MainActor
extension MeetingAdding {
    /// `meeting`, added in the workspace `workspaceID` of the store of
    /// `context` at `now`, with the issue its calendar names for its month,
    /// `calendarIssue`, or none, and whether an account keeps time as
    /// `keepsTime` says. The issue it opens with is
    /// ``DontBurnCore/TimerEngine/preselectedIssue(for:in:calendarIssue:isShown:at:)``'s,
    /// and the day it names ``DontBurnCore/CalendarEvent/shownDay(at:in:)``'s.
    init(
        _ meeting: CalendarEvent, in workspaceID: UUID, calendarIssue: MeetingsIssue?, context: ModelContext,
        keepsTime: (TrackerAccount) -> Bool, now: Date,
    ) {
        var workspace: Workspace?
        var showsIssue = false
        var issue: MeetingsLink?
        do {
            workspace = try context.fetch(FetchDescriptor<Workspace>(predicate: #Predicate { $0.id == workspaceID }))
                .first
            showsIssue = workspace.map { TimeReview.isOffered(for: $0, keepsTime: keepsTime) } ?? false
            issue = try TimerEngine(context: context).preselectedIssue(
                for: meeting, in: workspaceID, calendarIssue: calendarIssue, isShown: showsIssue, at: now,
            )
        } catch {
            // The form then opens with no issue, and Add still takes the meeting.
            Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "entries")
                .error("Could not read a meeting's issue: \(error.localizedDescription)")
        }
        self.init(
            meeting: meeting, day: meeting.shownDay(at: now, in: .current), workspaceID: workspaceID,
            workspace: workspace, issue: issue, showsIssue: showsIssue,
        )
    }
}

/// "Add as meeting" in a sheet: ``MeetingForm`` over `adding`, or in its
/// place the issue picker that "Another issue…" and "Choose an issue…" open,
/// with a pop-up of the projects of the meeting's workspace, as the entry
/// sheet shows its picker. A pick sets the issue and its project for this
/// meeting alone, never the calendar's. Escape there goes back to the form.
struct MeetingFormSheet: View {
    let adding: MeetingAdding
    let context: ModelContext
    /// Adds the meeting with the note and the issue the form holds, or none.
    let add: (String, MeetingsIssue?) -> Void

    @Environment(\.trackers) private var trackers
    @State private var note: String
    @State private var issue: Issue?
    @State private var project: Project?
    /// The picker shown in place of the form, or `nil`.
    @State private var picking: MeetingsPicking?

    init(adding: MeetingAdding, context: ModelContext, add: @escaping (String, MeetingsIssue?) -> Void) {
        self.adding = adding
        self.context = context
        self.add = add
        _note = State(initialValue: adding.meeting.title)
        _issue = State(initialValue: adding.issue?.issue)
        _project = State(initialValue: adding.issue?.project)
    }

    var body: some View {
        if let picking {
            MeetingsIssueSheet(picking: picking, trackers: trackers, context: context) { self.picking = nil }
        } else {
            MeetingForm(
                meeting: adding.meeting, day: adding.day, workspace: adding.workspace, note: $note, issue: issue,
                showsIssue: adding.showsIssue, anotherIssue: openPicker,
            ) { note in
                // The issue as picked, so one the project never logged keeps its title.
                add(note, issue.map { MeetingsIssue(projectID: project?.id, picked: $0) })
            }
        }
    }

    /// Opens the picker on the project of the issue shown, else the first.
    private func openPicker() {
        let projects = adding.workspace.map(ProjectRoster.offered(in:)) ?? []
        picking = MeetingsPicking(
            title: adding.meeting.title.shownName, message: nil, projects: projects,
            project: ProjectRoster.startingProject(among: projects, named: project?.id), current: issue,
        ) { picked, project in
            issue = picked
            self.project = picked == nil ? nil : project
        }
    }
}
