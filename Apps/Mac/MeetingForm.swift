import DontBurnCore
import SwiftData
import SwiftUI

/// The short form "Add as meeting" opens on a meeting that is over, a sheet
/// in the window drawn as the entry sheet: "Add as meeting" over one group of
/// the meeting's workspace and time, its issue with "Another issue…", which
/// opens the block's issue picker, and its note, the meeting's title from the
/// calendar, which goes to the tracker as the worklog's comment. Add, the
/// default button, adds it, so an ordinary meeting is one key, Return, and
/// Escape cancels. While the note cannot be added, Add is disabled and a
/// muted line says why. With no tracker that keeps time there is no Issue row.
///
/// Plain values and closures, so the rules stay in DontBurnCore.
struct MeetingForm: View {
    let meeting: CalendarEvent
    /// The workspace it is added in, or `nil` for none.
    let workspace: Workspace?
    /// The issue it opens with, or `nil` for none.
    let issue: Issue?
    /// Whether the Issue row shows: the meeting is logged to a tracker that keeps time.
    let showsIssue: Bool
    /// Whether a note may be added.
    let isAddable: (String) -> Bool
    /// Opens the block's issue picker.
    let anotherIssue: () -> Void
    /// Adds the meeting with the note.
    let add: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var note: String

    init(
        meeting: CalendarEvent, workspace: Workspace?, note: String, issue: Issue?, showsIssue: Bool = true,
        isAddable: @escaping (String) -> Bool = { _ in true }, anotherIssue: @escaping () -> Void = {},
        add: @escaping (String) -> Void,
    ) {
        self.meeting = meeting
        self.workspace = workspace
        self.issue = issue
        self.showsIssue = showsIssue
        self.isAddable = isAddable
        self.anotherIssue = anotherIssue
        self.add = add
        _note = State(initialValue: note)
    }

    var body: some View {
        let canAdd = isAddable(note)
        Form {
            Section {
                meetingRow
                if showsIssue {
                    issueRow
                }
                // A prompt, as the entry sheet's, so the field shows while empty.
                TextField("Note", text: $note, prompt: Text("Add a note"))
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

    /// The workspace and the meeting's time, as the split sheet's Entry row.
    private var meetingRow: some View {
        LabeledContent("Meeting") {
            HStack(spacing: 10) {
                if let workspace {
                    WorkspaceName(workspace: workspace)
                }
                Text(verbatim: timeRange(meeting.start, meeting.end))
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Meeting")
        .accessibilityValue(workspace.map {
            Text("\($0.name.shownName) from \(timeOfDay(meeting.start)) to \(timeOfDay(meeting.end))")
        } ?? Text("From \(timeOfDay(meeting.start)) to \(timeOfDay(meeting.end))"))
    }

    /// The issue, cut at the end, and a push button that opens the picker:
    /// "Another issue…", or "Choose an issue…" while it has none.
    private var issueRow: some View {
        LabeledContent("Issue") {
            HStack(spacing: 8) {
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
}

/// The moment the previews show: 15 January 2026, 10:01:30 UTC.
private let previewNow = Date(timeIntervalSince1970: 1_768_471_290)

/// The form of the sample "Acme weekly", from 9:30 to 10:00 on the day of
/// ``previewNow``, for the previews.
@MainActor
private func sampleForm(note: String = "Acme weekly", issue: Issue?, showsIssue: Bool = true) -> MeetingForm? {
    // A preview that cannot read the sample shows nothing, so failing is fine here.
    guard let container = ModelContainer.sample,
          let acme = try? container.mainContext.fetch(FetchDescriptor<Workspace>(
              sortBy: [SortDescriptor(\.sortOrder)],
          )).first,
          let meeting = SampleData.meetings(on: previewNow, in: .current).first
    else { return nil }
    return MeetingForm(
        meeting: meeting, workspace: acme, note: note, issue: issue, showsIssue: showsIssue,
        isAddable: { !$0.isBlank }, add: { _ in },
    )
}

/// The issue a calendar of Acme logs its meetings to, for the previews.
private let meetingsIssue = Issue(trackerKind: .jira, key: "ACM-100", title: "Meetings")

#Preview("With an issue") {
    sampleForm(issue: meetingsIssue)
}

#Preview("No issue") {
    sampleForm(issue: nil)
}

#Preview("Blank note") {
    sampleForm(note: "", issue: meetingsIssue)
}

#Preview("No tracker") {
    sampleForm(issue: nil, showsIssue: false)
}

/// The Dev build's way to see ``MeetingForm`` before it is wired. With the
/// sample data, `-DontBurnMeetingForm <variant>` makes "Add as meeting"
/// open the form on the meeting, in the workspace chosen, and its Add and
/// "Another issue…" do nothing: `issue` opens with ACM-100, `no-issue` with
/// none, `blank` with ACM-100 and a blank note, and `no-tracker` with no
/// Issue row. `refusal` also opens the entry sheet over today's first
/// meeting entry when the day shows, with the sentence that refuses a
/// meeting's blank note. Without the argument, or in a Release build, it
/// changes nothing.
struct MeetingFormStandIn: ViewModifier {
    enum Variant: String {
        case issue
        case noIssue = "no-issue"
        case blank
        case noTracker = "no-tracker"
        case refusal
    }

    let context: ModelContext
    let fixedTime: Date?

    @Environment(\.meetingActions) private var actions
    @State private var adding: Adding?
    @State private var refused: TimeEntry?

    private struct Adding: Identifiable {
        let id = UUID()
        let meeting: CalendarEvent
        let workspace: Workspace?
    }

    /// The variant asked for, only with the sample data.
    private static let variant = SampleData.isRequested(by: DontBurnApp.launchArgument("DontBurnSampleData"))
        ? DontBurnApp.launchArgument("DontBurnMeetingForm").flatMap(Variant.init(rawValue:)) : nil

    func body(content: Content) -> some View {
        if let variant = Self.variant, let actions {
            content
                .environment(\.meetingActions, MeetingActions(
                    add: { meeting, workspaceID in
                        adding = Adding(meeting: meeting, workspace: workspace(workspaceID))
                    },
                    count: actions.count, remove: actions.remove, ask: actions.ask, mark: actions.mark,
                ))
                .sheet(item: $adding) { adding in
                    MeetingForm(
                        meeting: adding.meeting, workspace: adding.workspace,
                        note: variant == .blank ? "" : adding.meeting.title,
                        issue: [.noIssue, .noTracker].contains(variant) ? nil : meetingsIssue,
                        showsIssue: variant != .noTracker, isAddable: { !$0.isBlank }, add: { _ in },
                    )
                }
                .sheet(item: $refused) { entry in
                    EntryForm(
                        mode: .edit(entry), context: context, fixedTime: fixedTime,
                        refusal: String(localized: "A meeting needs a note."),
                    ) {}
                }
                .onAppear {
                    if variant == .refusal {
                        refused = todaysMeetingEntry
                    }
                }
        } else {
            content
        }
    }

    /// The workspace with the identifier `id`, or `nil`.
    private func workspace(_ id: UUID) -> Workspace? {
        // A stand-in that cannot read the workspace shows the form without one, so failing is fine here.
        try? context.fetch(FetchDescriptor<Workspace>(predicate: #Predicate { $0.id == id })).first
    }

    /// Today's first meeting entry, or `nil` for none.
    private var todaysMeetingEntry: TimeEntry? {
        let now = fixedTime ?? .now
        // A stand-in that cannot read the entries opens no sheet, so failing is fine here.
        let entries = (try? context.fetch(FetchDescriptor<TimeEntry>(sortBy: [SortDescriptor(\.start)]))) ?? []
        return entries.first { $0.kind == .meeting && Calendar.current.isDate($0.start, inSameDayAs: now) }
    }
}
