import DontBurnCore
import SwiftData
import SwiftUI

// A calendar's meetings issue: its "Log meetings to" line in Settings,
// Calendars, and what the issue picker shows above its field when it picks a
// meetings issue, the new-month prompt's sentence and the workspace's
// projects. Each takes plain values and closures. Which issue a meeting gets
// is a rule of DontBurnCore, never of these views.

/// How a calendar's meetings get their issue, as its pop-up offers it.
enum MeetingsIssueMode: Hashable {
    /// No issue of the calendar's own: each meeting is logged as before.
    case askEachTime
    /// One issue for good.
    case oneIssue
    /// An issue for each month.
    case perMonth
}

/// A calendar's "Log meetings to", under its name in Settings, Calendars:
/// the mode's pop-up, made like the workspace pop-up above it, and in "One
/// issue" and "An issue per month" a button with the issue, which opens the
/// picker. Per month it names the current month, "December: ACM-120".
/// VoiceOver reads the pop-up as "Meetings of Acme team log to" and the
/// button as "Meetings issue of Acme team".
struct MeetingsIssueRow: View {
    /// The calendar's name, which VoiceOver's names hold.
    let calendar: String
    let mode: MeetingsIssueMode
    /// The one issue's key, or the current month's, or `nil` while none is chosen.
    let issueKey: String?
    /// The current month, which "An issue per month" names.
    let month: Date
    /// Takes the mode chosen in the pop-up.
    let choose: (MeetingsIssueMode) -> Void
    /// Opens the issue picker.
    let pick: () -> Void

    var body: some View {
        HStack {
            // The pop-up's own name says it with the calendar's, for VoiceOver.
            Text("Log meetings to")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Spacer()
            Picker(selection: Binding { mode } set: { choose($0) }) {
                Text("Ask each time").tag(MeetingsIssueMode.askEachTime)
                Text("One issue").tag(MeetingsIssueMode.oneIssue)
                Text("An issue per month").tag(MeetingsIssueMode.perMonth)
            } label: {
                Text("Meetings of \(calendar) log to")
            }
            .labelsHidden()
            .fixedSize()
            if mode != .askEachTime {
                // A push button, since a borderless one reads as a muted label beside the pop-up.
                Button(action: pick) { issue }
                    .accessibilityLabel(Text("Meetings issue of \(calendar)"))
                    .accessibilityValue(issue)
            }
        }
        // Under the calendar's name, past its color dot.
        .padding(.leading, 18)
    }

    /// "ACM-100", "December: ACM-120", or what to do while none is chosen.
    private var issue: Text {
        let name = month.formatted(.dateTime.month(.wide))
        return switch (mode, issueKey) {
        case let (.perMonth, key?): Text("\(name): \(key)", comment: "A month's meetings issue: December: ACM-120")
        case (.perMonth, nil): Text("Choose the issue for \(name)")
        case let (_, key?): Text(verbatim: key)
        case (_, nil): Text("Choose an issue")
        }
    }
}

/// What the issue picker shows between its title and its field when it
/// picks a meetings issue: a muted sentence, such as the new-month prompt's,
/// see ``newMonth(_:earlier:)``, and the workspace's projects, since the pick
/// sets the project too, in a row like the custom block form's Project.
struct IssuePickerIntro: View {
    /// The sentence, or `nil` for none.
    var message: Text?
    /// The workspace's projects, in their order, or none for no pop-up.
    var projects: [Project] = []
    /// The project the issue is picked in.
    var project: Binding<Project?> = .constant(nil)

    var body: some View {
        if let message {
            message
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !projects.isEmpty {
            StartRow(key: nil) {
                Text("Project")
                    .foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                Picker("Project", selection: project) {
                    ForEach(projects) { project in
                        Text(verbatim: project.name.shownName).tag(Optional(project))
                    }
                }
                .labelsHidden()
                .buttonStyle(.borderless)
                .buttonSizing(.fitted)
            }
        }
    }

    /// The new-month prompt's sentence for `month`: "The meetings issue
    /// ACM-100 is set for November. Choose the issue for December.", with
    /// the nearest month `earlier` that has an issue, or "Choose the meetings
    /// issue for December." with none.
    static func newMonth(_ month: Date, earlier: (key: String, month: Date)?) -> Text {
        let name = month.formatted(.dateTime.month(.wide))
        guard let earlier else { return Text("Choose the meetings issue for \(name).") }
        let earlierName = earlier.month.formatted(.dateTime.month(.wide))
        return Text("The meetings issue \(earlier.key) is set for \(earlierName). Choose the issue for \(name).")
    }
}

/// The moment the previews show, in January, so the earlier month is December.
private let previewNow = Date(timeIntervalSince1970: 1_768_466_490)

#Preview("Log meetings to") {
    Form {
        Section {
            MeetingsIssueRow(
                calendar: "Acme team", mode: .askEachTime, issueKey: nil, month: previewNow, choose: { _ in }, pick: {},
            )
            MeetingsIssueRow(
                calendar: "Acme team", mode: .oneIssue, issueKey: "ACM-100", month: previewNow, choose: { _ in },
                pick: {},
            )
            MeetingsIssueRow(
                calendar: "Globex projects", mode: .perMonth, issueKey: "GLX-88", month: previewNow, choose: { _ in },
                pick: {},
            )
            MeetingsIssueRow(
                calendar: "Globex projects", mode: .perMonth, issueKey: nil, month: previewNow, choose: { _ in },
                pick: {},
            )
        }
    }
    .formStyle(.grouped)
    .frame(width: 760, height: 300)
}

#Preview("New-month prompt") {
    // A preview that cannot read the sample lists no project, so failing is fine here.
    let projects = (try? ModelContainer.sample?.mainContext.fetch(FetchDescriptor<Project>(
        sortBy: [SortDescriptor(\.sortOrder)],
    )))?.filter { $0.workspace?.name == "Acme" } ?? []
    let december = Calendar.current.date(byAdding: .month, value: -1, to: previewNow) ?? previewNow
    let tracker = IssuePicker.Tracker(name: "Acme Jira", kind: .jira, adapter: .success(SampleData.tracker(for: .jira)))
    return IssuePickerView(
        picker: IssuePicker(
            title: "Acme team", current: nil, earlier: SampleData.issues, tracker: tracker, clock: ContinuousClock(),
        ),
        close: {}, take: { _ in }, isForSession: false,
        intro: IssuePickerIntro(
            message: IssuePickerIntro.newMonth(previewNow, earlier: ("ACM-100", december)), projects: projects,
            project: .constant(projects.first),
        ),
    )
    .padding(22)
    .frame(width: 440, height: 420)
}
